import EmpleoAI
import EmpleoCore
import EmpleoPortals
import EmpleoStorage
import Foundation

public struct DaemonLogEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let timestamp: Date
    public let level: String
    public let message: String

    public init(id: UUID = UUID(), timestamp: Date = Date(), level: String = "INFO", message: String) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.message = message
    }
}

public actor DaemonEngine {
    private let repository: EmpleoRepository
    private let aggregator: PortalAggregator
    private let orchestrator: AIOrchestrator
    private let logFileURL: URL
    private let notificationDeliverer: (any NotificationDelivering)?

    private var state: DaemonLifecycleState = .stopped
    private var lastRunAt: Date?
    private var nextRunAt: Date?
    private var lastPassNewOffers = 0
    private var lastPassRejectedOffers = 0
    private var lastPassAnalyzedOffers = 0
    private var lastError: String?
    private var logs: [DaemonLogEntry] = []
    private var schedulerTask: Task<Void, Never>?

    public init(
        repository: EmpleoRepository,
        aggregator: PortalAggregator,
        orchestrator: AIOrchestrator,
        logFileURL: URL = AppPaths.daemonLogURL,
        notificationDeliverer: (any NotificationDelivering)? = nil
    ) {
        self.repository = repository
        self.aggregator = aggregator
        self.orchestrator = orchestrator
        self.logFileURL = logFileURL
        self.notificationDeliverer = notificationDeliverer
    }

    public func currentStatus() -> DaemonStatusSnapshot {
        DaemonStatusSnapshot(
            state: state,
            pid: ProcessInfo.processInfo.processIdentifier,
            lastRunAt: lastRunAt,
            nextRunAt: nextRunAt,
            lastPassNewOffers: lastPassNewOffers,
            lastPassRejectedOffers: lastPassRejectedOffers,
            lastPassAnalyzedOffers: lastPassAnalyzedOffers,
            lastError: lastError
        )
    }

    public func recentLogs(limit: Int = 200) -> [DaemonLogEntry] {
        Array(logs.suffix(limit))
    }

    public func startScheduler(runImmediately: Bool = true) async {
        schedulerTask?.cancel()
        state = .running
        lastError = nil
        await recordLog("Daemon iniciado (PID \(ProcessInfo.processInfo.processIdentifier)).", action: "Inicio del daemon")

        if runImmediately {
            _ = await executePass()
        } else {
            await refreshNextRunDate()
        }

        schedulerTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                if Task.isCancelled { break }
                await self.tickScheduler()
            }
        }
    }

    public func pause() {
        guard state != .stopped else { return }
        state = .paused
        appendLog("Daemon pausado por el usuario.", action: "Pausa del daemon")
    }

    public func resume() async {
        guard state == .paused || state == .error else { return }
        state = .running
        await refreshNextRunDate()
        await recordLog("Daemon reanudado.", action: "Reanudación del daemon")
    }

    public func stop() {
        schedulerTask?.cancel()
        schedulerTask = nil
        state = .stopped
        nextRunAt = nil
        appendLog("Daemon detenido.", action: "Detención del daemon")
    }

    @discardableResult
    public func triggerPassNow() async -> DaemonStatusSnapshot {
        await executePass()
    }

    private func tickScheduler() async {
        guard state == .running else { return }
        await refreshNextRunDate()
        if let nextRunAt, Date() >= nextRunAt {
            _ = await executePass()
        }
    }

    private func refreshNextRunDate() async {
        let config = (try? await repository.loadDaemonConfig()) ?? DaemonConfig()
        nextRunAt = ScheduleCalculator.nextRunDate(config: config, lastRunAt: lastRunAt)
    }

    @discardableResult
    private func executePass() async -> DaemonStatusSnapshot {
        let previousState = state
        state = .runningPass
        lastError = nil
        await recordLog("Iniciando pasada de búsqueda en portales de España...", category: .portals, action: "Inicio de pasada")

        var newAcceptedCount = 0
        var rejectedCount = 0
        var analyzedCount = 0

        do {
            let criteria = try await repository.loadSearchCriteria()
            let banned = try await repository.listBannedCompanies()
            let portalSettings = try await repository.loadPortalSettings()
            let enabledPortals = Set(portalSettings.filter(\.isEnabled).map(\.portal))
            let profile = try await repository.loadCandidateProfile()
            let daemonConfig = try await repository.loadDaemonConfig()

            let report = await aggregator.fetchAll(criteria: criteria, enabledPortals: enabledPortals)
            for err in report.errors {
                await recordLog("Aviso portal \(err.portal.displayName): \(err.message)", level: "WARN", category: .portals, action: "Error de portal \(err.portal.displayName)")
            }
            await recordLog("Ofertas recolectadas tras deduplicación: \(report.offers.count).", category: .portals, action: "Búsqueda completada")

            let evaluator = OfferEvaluator(orchestrator: orchestrator)
            let cvGenerator = ATSCVGenerator(orchestrator: orchestrator)
            let embeddingService = EmbeddingService(orchestrator: orchestrator)

            for var offer in report.offers {
                let existing = try await repository.findOffer(portal: offer.portal, externalId: offer.externalId)
                if let existing {
                    offer.id = existing.id
                    offer.isViewed = existing.isViewed
                    offer.isApplied = existing.isApplied
                    offer.appliedAt = existing.appliedAt
                    offer.status = existing.status
                    offer.semanticScore = existing.semanticScore
                    offer.viabilityScore = existing.viabilityScore
                }

                let eval = OfferFilterEngine.evaluate(offer: offer, criteria: criteria, bannedCompanies: banned)
                if eval.isRejected {
                    // Rejected offers NEVER invoke any LLM or embedding model (0 tokens spent)
                    offer.status = .rejected
                    offer.rejectionReasons = eval.rejectionReasons
                    offer.matchScore = 0
                    try await repository.upsertOffers([offer])
                    rejectedCount += 1
                    continue
                }

                offer.matchScore = eval.score
                try await repository.upsertOffers([offer])
                if existing == nil {
                    newAcceptedCount += 1
                }

                if daemonConfig.autoAnalyzeWithAI && offer.semanticScore == nil && offer.status != .rejected {
                    do {
                        let semScore = try await embeddingService.computeSemanticMatch(profile: profile, offer: offer)
                        offer.semanticScore = semScore
                        try await repository.updateOfferSemanticScore(offerId: offer.id, semanticScore: semScore)
                    } catch AIError.noEligibleModel {
                        // Embedding model optional — silently skip if not configured
                    } catch {
                        await recordLog("Aviso embeddings para '\(offer.title)': \(error.localizedDescription)", level: "WARN", category: .ai, action: "Error embeddings")
                    }
                }

                let shouldRunAI = daemonConfig.autoAnalyzeWithAI
                    && eval.score >= daemonConfig.minimumMatchScoreForAI
                    && offer.viabilityScore == nil
                    && offer.status != .rejected

                if shouldRunAI {
                    do {
                        let analysis = try await evaluator.evaluate(
                            offer: offer,
                            profile: profile,
                            minimumViableScore: daemonConfig.minimumViabilityScoreForCV
                        )
                        try await repository.updateOfferAIAnalysis(
                            offerId: offer.id,
                            viabilityScore: analysis.viabilityScore,
                            summary: analysis.summary,
                            matchScore: eval.score
                        )
                        analyzedCount += 1

                        if daemonConfig.autoGenerateMaterials && analysis.isViable {
                            let material = try await cvGenerator.generate(
                                offer: offer,
                                profile: profile,
                                analysis: analysis,
                                autoApplyPolicy: daemonConfig.autoApplyPolicy
                            )
                            try await repository.saveGeneratedMaterial(material)
                            await recordLog("CV y carta generados para '\(offer.title)' (\(offer.company)). Riesgo auto-apply: \(material.autoApplyAssessment.riskLevel.displayName).", category: .materials, action: "Generación automática de CV")
                        }

                        if daemonConfig.notifyOnHighViability,
                           analysis.viabilityScore >= daemonConfig.highViabilityNotificationThreshold,
                           let notificationDeliverer {
                            await notificationDeliverer.deliver(
                                title: "Oferta compatible (\(Int(analysis.viabilityScore))%)",
                                subtitle: offer.company,
                                body: "\(offer.title) · \(offer.displayLocation)"
                            )
                        }
                    } catch {
                        await recordLog("Error IA analizando '\(offer.title)': \(error.localizedDescription)", level: "WARN", category: .ai, action: "Error análisis IA")
                    }
                }
            }

            lastRunAt = Date()
            lastPassNewOffers = newAcceptedCount
            lastPassRejectedOffers = rejectedCount
            lastPassAnalyzedOffers = analyzedCount
            nextRunAt = ScheduleCalculator.nextRunDate(config: daemonConfig, lastRunAt: lastRunAt)
            state = previousState == .paused ? .paused : .running
            await recordLog("Pasada completada: \(newAcceptedCount) nuevas, \(rejectedCount) rechazadas, \(analyzedCount) analizadas con IA.", category: .daemon, action: "Fin de pasada")
        } catch {
            lastError = error.localizedDescription
            state = .error
            await recordLog("Error en pasada del daemon: \(error.localizedDescription)", level: "ERROR", category: .daemon, action: "Error crítico de pasada")
        }

        return currentStatus()
    }

    private func recordLog(
        _ message: String,
        level: String = "INFO",
        category: ActivityLogCategory = .daemon,
        action: String = "Daemon"
    ) async {
        let entry = writeLocalLog(message, level: level)
        let mappedLevel: ActivityLogLevel
        switch level.uppercased() {
        case "ERROR": mappedLevel = .error
        case "WARN", "WARNING": mappedLevel = .warning
        default: mappedLevel = .info
        }
        let activityEntry = ActivityLogEntry(
            id: entry.id,
            timestamp: entry.timestamp,
            level: mappedLevel,
            category: category,
            action: action,
            message: message,
            source: "Daemon"
        )
        try? await repository.appendActivityLog(activityEntry)
    }

    private func appendLog(_ message: String, level: String = "INFO", action: String = "Daemon") {
        let entry = writeLocalLog(message, level: level)
        let activityEntry = ActivityLogEntry(
            id: entry.id,
            timestamp: entry.timestamp,
            level: level.uppercased() == "ERROR" ? .error : (level.uppercased() == "WARN" ? .warning : .info),
            category: .daemon,
            action: action,
            message: message,
            source: "Daemon"
        )
        let repo = repository
        Task {
            try? await repo.appendActivityLog(activityEntry)
        }
    }

    @discardableResult
    private func writeLocalLog(_ message: String, level: String) -> DaemonLogEntry {
        let entry = DaemonLogEntry(level: level, message: message)
        logs.append(entry)
        if logs.count > 500 {
            logs.removeFirst(logs.count - 500)
        }
        let formatter = ISO8601DateFormatter()
        let line = "[\(formatter.string(from: entry.timestamp))] [\(level)] \(message)\n"
        if let data = line.data(using: .utf8) {
            try? FileManager.default.createDirectory(at: logFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: logFileURL.path) {
                if let handle = try? FileHandle(forWritingTo: logFileURL) {
                    _ = try? handle.seekToEnd()
                    try? handle.write(contentsOf: data)
                    try? handle.close()
                }
            } else {
                try? data.write(to: logFileURL)
            }
        }
        return entry
    }
}
