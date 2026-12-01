import AppKit
import EmpleoAI
import EmpleoCore
import EmpleoDaemonCore
import EmpleoPortals
import EmpleoStorage
import Foundation
import Observation

@MainActor
@Observable
public final class AppState {
    public var offers: [JobOffer] = []
    public var bannedCompanies: [BannedCompany] = []
    public var profile: CandidateProfile = CandidateProfile()
    public var criteria: SearchCriteria = SearchCriteria()
    public var portalSettings: [PortalSettings] = PortalSettings.defaults
    public var mcpPortalServers: [MCPPortalServerConfig] = []
    public var llmModels: [LLMModelConfig] = []
    public var orchestratorConfig: OrchestratorConfig = OrchestratorConfig()
    public var daemonConfig: DaemonConfig = DaemonConfig()
    public var daemonStatus: DaemonStatusSnapshot = DaemonStatusSnapshot()
    public var daemonLogs: [DaemonLogEntry] = []
    public var materials: [GeneratedApplicationMaterial] = []
    public var applicationDrafts: [ApplicationDraft] = []
    public var tokenSummary: TokenUsageSummary = TokenUsageSummary()
    public var tokenRecords: [TokenUsageRecord] = []
    public var updateCheck: UpdateCheckResult?
    public var launchAgentInstalled: Bool = false

    public var isBusy: Bool = false
    public var statusBanner: String?
    public var errorBanner: String?

    private var repository: EmpleoRepository?
    private var pollingTask: Task<Void, Never>?
    public let secretStore: KeychainSecretStore = KeychainSecretStore()
    public let daemonController: DaemonProcessController = DaemonProcessController()
    public let updater: GitHubReleaseUpdater = GitHubReleaseUpdater()

    public init() {}

    public func bootstrap() async {
        do {
            try AppPaths.ensureDirectoriesExist()
            let repo = try await EmpleoRepository()
            self.repository = repo
            await reloadAll()
            self.launchAgentInstalled = LaunchAgentManager.isInstalled()
            startDaemonStatusPolling()
        } catch {
            self.errorBanner = "Error inicializando base de datos: \(error.localizedDescription)"
        }
    }

    public func reloadAll() async {
        guard let repo = repository else { return }
        do {
            offers = try await repo.listOffers()
            bannedCompanies = try await repo.listBannedCompanies()
            profile = try await repo.loadCandidateProfile()
            criteria = try await repo.loadSearchCriteria()
            portalSettings = try await repo.loadPortalSettings()
            mcpPortalServers = try await repo.listMCPPortalServers()
            llmModels = try await repo.listLLMModels()
            orchestratorConfig = try await repo.loadOrchestratorConfig()
            daemonConfig = try await repo.loadDaemonConfig()
            materials = try await repo.listGeneratedMaterials()
            applicationDrafts = try await repo.listApplicationDrafts()
            tokenSummary = try await repo.tokenUsageSummary()
            tokenRecords = try await repo.listTokenUsage(limit: 50)
            daemonStatus = await daemonController.fetchStatus()
            daemonLogs = await daemonController.fetchLogs()
            launchAgentInstalled = LaunchAgentManager.isInstalled()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    // MARK: - Offers Actions

    public func toggleViewed(_ offer: JobOffer) async {
        guard let repo = repository else { return }
        do {
            try await repo.markViewed(offerId: offer.id, viewed: !offer.isViewed)
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func toggleApplied(_ offer: JobOffer) async {
        guard let repo = repository else { return }
        do {
            try await repo.markApplied(offerId: offer.id, applied: !offer.isApplied)
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func rejectOffer(_ offer: JobOffer, reason: String = "Rechazada manualmente por el usuario") async {
        guard let repo = repository else { return }
        do {
            try await repo.markRejected(offerId: offer.id, reasons: [reason])
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func restoreOffer(_ offer: JobOffer) async {
        guard let repo = repository else { return }
        do {
            try await repo.restoreOffer(offerId: offer.id)
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func banCompany(named companyName: String, reason: String = "Baneada desde la interfaz") async {
        guard let repo = repository else { return }
        do {
            try await repo.addBannedCompany(BannedCompany(name: companyName, reason: reason))
            // Also mark existing offers from this company as rejected
            let normTarget = OfferFilterEngine.normalizeCompanyName(companyName)
            for offer in offers where OfferFilterEngine.normalizeCompanyName(offer.company) == normTarget {
                try await repo.markRejected(offerId: offer.id, reasons: ["Empresa baneada: \(companyName)"])
            }
            statusBanner = "Empresa '\(companyName)' baneada."
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func removeBannedCompany(id: UUID) async {
        guard let repo = repository else { return }
        do {
            try await repo.removeBannedCompany(id: id)
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func importManualOffer(text: String, urlString: String) async {
        guard let repo = repository else { return }
        do {
            let parsedURL = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines))
            var offer = try ManualOfferImporter.importFromText(text, url: parsedURL)
            let eval = OfferFilterEngine.evaluate(offer: offer, criteria: criteria, bannedCompanies: bannedCompanies)
            if eval.isRejected {
                offer.status = .rejected
                offer.rejectionReasons = eval.rejectionReasons
                offer.matchScore = 0
            } else {
                offer.matchScore = eval.score
            }
            try await repo.upsertOffers([offer])
            statusBanner = eval.isRejected
                ? "Oferta importada y marcada como rechazada según tus reglas."
                : "Oferta importada correctamente."
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func searchPortalsNow() async {
        guard let repo = repository else { return }
        isBusy = true
        defer { isBusy = false }

        let aggregator = PortalAggregator.makeDefault(
            secretStore: secretStore,
            portalSettings: portalSettings,
            mcpServers: mcpPortalServers
        )
        let enabled = Set(portalSettings.filter(\.isEnabled).map(\.portal))
        let report = await aggregator.fetchAll(criteria: criteria, enabledPortals: enabled)

        var accepted = 0
        var rejected = 0
        var evaluatedOffers: [JobOffer] = []

        for var offer in report.offers {
            let eval = OfferFilterEngine.evaluate(offer: offer, criteria: criteria, bannedCompanies: bannedCompanies)
            if eval.isRejected {
                offer.status = .rejected
                offer.rejectionReasons = eval.rejectionReasons
                offer.matchScore = 0
                rejected += 1
            } else {
                offer.matchScore = eval.score
                accepted += 1
            }
            evaluatedOffers.append(offer)
        }

        do {
            try await repo.upsertOffers(evaluatedOffers)
            let warnSuffix = report.errors.isEmpty ? "" : " (\(report.errors.count) portales con aviso)"
            statusBanner = "Búsqueda completada: \(accepted) compatibles, \(rejected) rechazadas automáticamente\(warnSuffix)."
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func reevaluateAllOffersWithRules() async {
        guard let repo = repository else { return }
        do {
            for var offer in offers where offer.status != .applied {
                let eval = OfferFilterEngine.evaluate(offer: offer, criteria: criteria, bannedCompanies: bannedCompanies)
                if eval.isRejected {
                    try await repo.markRejected(offerId: offer.id, reasons: eval.rejectionReasons)
                } else {
                    offer.matchScore = eval.score
                    if offer.status == .rejected {
                        try await repo.restoreOffer(offerId: offer.id)
                    }
                }
            }
            statusBanner = "Ofertas reevaluadas con los criterios y reglas de rechazo actuales."
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    // MARK: - AI Analysis & CV/Cover Letter Generation

    public func analyzeOfferWithAI(_ offer: JobOffer) async {
        guard let repo = repository else { return }
        guard offer.status != .rejected else {
            errorBanner = "Esta oferta está rechazada; restáurala primero si deseas analizarla con IA."
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            let orchestrator = AIOrchestrator(repository: repo, secretStore: secretStore)
            let evaluator = OfferEvaluator(orchestrator: orchestrator)
            let result = try await evaluator.evaluate(
                offer: offer,
                profile: profile,
                minimumViableScore: daemonConfig.minimumViabilityScoreForCV
            )
            try await repo.updateOfferAIAnalysis(
                offerId: offer.id,
                viabilityScore: result.viabilityScore,
                summary: result.summary,
                matchScore: offer.matchScore
            )
            statusBanner = "Análisis IA completado (\(result.modelUsed)): viabilidad \(Int(result.viabilityScore))%."
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func generateMaterialForOffer(_ offer: JobOffer) async {
        guard let repo = repository else { return }
        guard offer.status != .rejected else {
            errorBanner = "Esta oferta está rechazada; restáurala antes de generar CV/carta."
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            let orchestrator = AIOrchestrator(repository: repo, secretStore: secretStore)
            let evaluator = OfferEvaluator(orchestrator: orchestrator)
            let analysis = try await evaluator.evaluate(
                offer: offer,
                profile: profile,
                minimumViableScore: daemonConfig.minimumViabilityScoreForCV
            )
            try await repo.updateOfferAIAnalysis(
                offerId: offer.id,
                viabilityScore: analysis.viabilityScore,
                summary: analysis.summary
            )
            let generator = ATSCVGenerator(orchestrator: orchestrator)
            let material = try await generator.generate(
                offer: offer,
                profile: profile,
                analysis: analysis,
                autoApplyPolicy: daemonConfig.autoApplyPolicy
            )
            try await repo.saveGeneratedMaterial(material)
            statusBanner = "CV ATS y carta generados con \(material.modelUsed)."
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func exportMaterialPDF(_ material: GeneratedApplicationMaterial) {
        do {
            let data = try ATSPDFRenderer.render(profile: profile, cv: material.tailoredCV)
            let safeName = material.offerTitle.replacingOccurrences(of: "/", with: "-")
            let fileURL = AppPaths.exportsDirectory.appendingPathComponent("CV-\(safeName).pdf")
            try data.write(to: fileURL, options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([fileURL])
            statusBanner = "PDF ATS guardado en \(fileURL.lastPathComponent)."
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func exportMaterialText(_ material: GeneratedApplicationMaterial, asHTML: Bool) {
        do {
            let ext = asHTML ? "html" : "md"
            let content = asHTML ? material.htmlCV : material.markdownCV
            let safeName = material.offerTitle.replacingOccurrences(of: "/", with: "-")
            let fileURL = AppPaths.exportsDirectory.appendingPathComponent("CV-\(safeName).\(ext)")
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([fileURL])
            statusBanner = "Archivo .\(ext) exportado."
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    // MARK: - Assisted Application

    public func prepareAssistedDraft(for material: GeneratedApplicationMaterial) async {
        guard let repo = repository else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            guard let offer = try await repo.findOffer(id: material.offerId) else {
                errorBanner = "No se encontró la oferta asociada."
                return
            }
            let service = AssistedApplicationService(repository: repo, secretStore: secretStore)
            let draft = try await service.prepareDraft(offer: offer, profile: profile, material: material)
            statusBanner = "Borrador preparado con PDF ATS en \(URL(fileURLWithPath: draft.attachmentPDFPath).lastPathComponent)."
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func openEmailDraft(_ draft: ApplicationDraft) {
        let pdfURL = URL(fileURLWithPath: draft.attachmentPDFPath)
        if FileManager.default.fileExists(atPath: pdfURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([pdfURL])
        }
        if let mailURL = AssistedApplicationService.makeMailtoURL(for: draft) {
            NSWorkspace.shared.open(mailURL)
        }
    }

    public func submitInfoJobsDraft(_ draft: ApplicationDraft) async {
        guard let repo = repository else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let service = AssistedApplicationService(repository: repo, secretStore: secretStore)
            _ = try await service.submitOfficialInfoJobsApplication(draft: draft)
            statusBanner = "Candidatura enviada oficialmente vía API InfoJobs."
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    private func startDaemonStatusPolling() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                if Task.isCancelled { break }
                let status = await self.daemonController.fetchStatus()
                let logs = await self.daemonController.fetchLogs()
                await MainActor.run {
                    self.daemonStatus = status
                    self.daemonLogs = logs
                }
            }
        }
    }

    // MARK: - Persistence Helpers

    public func saveProfile() async {
        guard let repo = repository else { return }
        do {
            try await repo.saveCandidateProfile(profile)
            statusBanner = "Perfil profesional guardado."
        } catch { errorBanner = error.localizedDescription }
    }

    public func importProfileFromCV(url: URL) async {
        guard let repo = repository else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let orchestrator = AIOrchestrator(repository: repo, secretStore: secretStore)
            let imported = try await ProfileCVImporter.importProfile(from: url, orchestrator: orchestrator)
            self.profile = imported
            try await repo.saveCandidateProfile(imported)
            statusBanner = "Perfil importado desde '\(url.lastPathComponent)'."
        } catch {
            errorBanner = "Error importando CV: \(error.localizedDescription)"
        }
    }

    public func saveCriteriaAndPortals() async {
        guard let repo = repository else { return }
        do {
            try await repo.saveSearchCriteria(criteria)
            try await repo.savePortalSettings(portalSettings)
            try await repo.saveMCPPortalServers(mcpPortalServers)
            statusBanner = "Criterios, reglas de rechazo, portales y servidores MCP guardados."
        } catch { errorBanner = error.localizedDescription }
    }

    public func discoverMCPTools(for server: MCPPortalServerConfig, token: String?) async -> [MCPToolDescriptor] {
        do {
            let client = MCPClient()
            let tools = try await client.listTools(server: server, bearerToken: token)
            statusBanner = "MCP '\(server.name)' devolvió \(tools.count) herramienta(s)."
            return tools
        } catch {
            errorBanner = "Error consultando MCP '\(server.name)': \(error.localizedDescription)"
            return []
        }
    }

    public func saveAIModelsAndOrchestrator() async {
        guard let repo = repository else { return }
        do {
            try await repo.saveLLMModels(llmModels)
            try await repo.saveOrchestratorConfig(orchestratorConfig)
            statusBanner = "Modelos IA y orquestador guardados."
        } catch { errorBanner = error.localizedDescription }
    }

    public func discoverOllamaModels(endpoint: String = "http://localhost:11434") async {
        isBusy = true
        defer { isBusy = false }
        do {
            let client = OllamaClient()
            let names = try await client.discoverModels(baseURL: endpoint)
            var added = 0
            for name in names {
                if !llmModels.contains(where: { $0.provider == .ollama && $0.modelIdentifier == name }) {
                    llmModels.append(LLMModelConfig(
                        name: "Ollama \(name)",
                        provider: .ollama,
                        modelIdentifier: name,
                        endpointURL: endpoint,
                        isLocal: true,
                        priority: 80,
                        capabilities: [.triage, .deepAnalysis, .cvGeneration, .coverLetter, .orchestrator]
                    ))
                    added += 1
                }
            }
            await saveAIModelsAndOrchestrator()
            statusBanner = "Ollama detectó \(names.count) modelo(s) locales (\(added) nuevo(s))."
        } catch {
            errorBanner = "No se pudo conectar con Ollama en \(endpoint): \(error.localizedDescription)"
        }
    }

    public func saveDaemonConfig() async {
        guard let repo = repository else { return }
        do {
            try await repo.saveDaemonConfig(daemonConfig)
            statusBanner = "Configuración del daemon guardada."
        } catch { errorBanner = error.localizedDescription }
    }

    // MARK: - Daemon Controls

    public func startDaemon() async {
        guard let repo = repository else { return }
        do {
            try await daemonController.start(repository: repo, secretStore: secretStore)
            daemonStatus = await daemonController.fetchStatus()
            daemonLogs = await daemonController.fetchLogs()
        } catch { errorBanner = error.localizedDescription }
    }

    public func pauseDaemon() async {
        do {
            try await daemonController.pause()
            daemonStatus = await daemonController.fetchStatus()
            daemonLogs = await daemonController.fetchLogs()
        } catch { errorBanner = error.localizedDescription }
    }

    public func resumeDaemon() async {
        do {
            try await daemonController.resume()
            daemonStatus = await daemonController.fetchStatus()
            daemonLogs = await daemonController.fetchLogs()
        } catch { errorBanner = error.localizedDescription }
    }

    public func stopDaemon() async {
        await daemonController.stop()
        daemonStatus = await daemonController.fetchStatus()
        daemonLogs = await daemonController.fetchLogs()
    }

    public func restartDaemon() async {
        guard let repo = repository else { return }
        do {
            try await daemonController.restart(repository: repo, secretStore: secretStore)
            daemonStatus = await daemonController.fetchStatus()
            daemonLogs = await daemonController.fetchLogs()
        } catch { errorBanner = error.localizedDescription }
    }

    public func runDaemonPassNow() async {
        isBusy = true
        defer { isBusy = false }
        do {
            daemonStatus = try await daemonController.runPassNow()
            await reloadAll()
        } catch { errorBanner = error.localizedDescription }
    }

    public func toggleLaunchAgent(enabled: Bool) {
        do {
            if enabled {
                guard let exe = DaemonProcessController.resolveDaemonExecutableURL() else {
                    errorBanner = "No se encontró el binario empleo-daemon compilado."
                    return
                }
                try LaunchAgentManager.install(daemonExecutablePath: exe.path)
            } else {
                try LaunchAgentManager.uninstall()
            }
            launchAgentInstalled = LaunchAgentManager.isInstalled()
            daemonConfig.launchAtLogin = launchAgentInstalled
            Task { await saveDaemonConfig() }
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    // MARK: - Updates

    public func checkUpdates() async {
        isBusy = true
        defer { isBusy = false }
        do {
            updateCheck = try await updater.checkForUpdate()
        } catch {
            errorBanner = "Error comprobando actualizaciones: \(error.localizedDescription)"
        }
    }

    public func installLatestUpdate() async {
        guard let release = updateCheck?.release else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let downloadDir = FileManager.default.temporaryDirectory.appendingPathComponent("EmpleoRadarDownloads", isDirectory: true)
            let zipURL = try await updater.downloadAndVerify(release: release, into: downloadDir)
            try updater.installDownloadedZip(zipURL)
            statusBanner = "Actualización verificada (SHA-256) e instalándose..."
            NSApp.terminate(nil)
        } catch {
            errorBanner = error.localizedDescription
        }
    }
}
