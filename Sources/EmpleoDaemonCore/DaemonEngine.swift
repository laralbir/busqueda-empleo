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
        appendLog("Daemon iniciado (PID \(ProcessInfo.processInfo.processIdentifier)).")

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
        appendLog("Daemon pausado por el usuario.")
    }

    public func resume() async {
        guard state == .paused || state == .error else { return }
        state = .running
        await refreshNextRunDate()
        appendLog("Daemon reanudado.")
    }

    public func stop() {
        schedulerTask?.cancel()
        schedulerTask = nil
        state = .stopped
        nextRunAt = nil
        appendLog("Daemon detenido.")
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
        appendLog("Iniciando pasada de búsqueda en portales de España...")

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
                appendLog("Aviso portal \(err.portal.displayName): \(err.message)", level: "WARN")
            }
            appendLog("Ofertas recolectadas tras deduplicación: \(report.offers.count).")

            let evaluator = OfferEvaluator(orchestrator: orchestrator)
            let cvGenerator = ATSCVGenerator(orchestrator: orchestrator)

            for var offer in report.offers {
                let existing = try await repository.findOffer(portal: offer.portal, externalId: offer.externalId)
                if let existing {
                    offer.id = existing.id
                    offer.isViewed = existing.isViewed
                    offer.isApplied = existing.isApplied
                    offer.appliedAt = existing.appliedAt
                    offer.status = existing.status
                }

                let eval = OfferFilterEngine.evaluate(offer: offer, criteria: criteria, bannedCompanies: banned)
                if eval.isRejected {
                    // Rejected offers NEVER invoke any LLM (0 tokens spent)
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
                            appendLog("CV y carta generados para '\(offer.title)' (\(offer.company)). Riesgo auto-apply: \(material.autoApplyAssessment.riskLevel.displayName).")
                        }

                        if daemonConfig.notifyOnHighViability,
                           analysis.viabilityScore >= daemonConfig.highViabilityNotificationThreshold,
                           let notificationDeliverer {
                            await notificationDeliverer.deliver(
                                title: "Oferta compatible (\(Int(analysis.viabilityScore))%)",
                                subtitle: offer.company,
                                body: "\(offer.title) · \(offer.location)"
                            )
                        }
                    } catch {
                        appendLog("Error IA analizando '\(offer.title)': \(error.localizedDescription)", level: "WARN")
                    }
                }
            }

            lastRunAt = Date()
            lastPassNewOffers = newAcceptedCount
            lastPassRejectedOffers = rejectedCount
            lastPassAnalyzedOffers = analyzedCount
            nextRunAt = ScheduleCalculator.nextRunDate(config: daemonConfig, lastRunAt: lastRunAt)
            state = previousState == .paused ? .paused : .running
            appendLog("Pasada completada: \(newAcceptedCount) nuevas, \(rejectedCount) rechazadas, \(analyzedCount) analizadas con IA.")
        } catch {
            lastError = error.localizedDescription
            state = .error
            appendLog("Error en pasada del daemon: \(error.localizedDescription)", level: "ERROR")
        }

        return currentStatus()
    }

    private func appendLog(_ message: String, level: String = "INFO") {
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
    }
}
