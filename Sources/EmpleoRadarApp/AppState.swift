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
    public var interviewPreps: [InterviewPrepGuide] = []
    public var applicationDrafts: [ApplicationDraft] = []
    public var activityLogs: [ActivityLogEntry] = []
    public var modelTestResults: [UUID: ModelTestResult] = [:]
    public var testingModelIds: Set<UUID> = []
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
            await repairLegacyModelsIfNeeded()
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
            interviewPreps = try await repo.listInterviewPreps()
            applicationDrafts = try await repo.listApplicationDrafts()
            activityLogs = try await repo.listActivityLogs(limit: 500)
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
            await logActivity(level: .info, category: .offers, action: "Banear empresa", message: "Empresa '\(companyName)' baneada (\(reason)).")
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
            await logActivity(level: .error, category: .offers, action: "Error baneando empresa", message: error.localizedDescription)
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
            for err in report.errors {
                await logActivity(
                    level: .warning,
                    category: .portals,
                    action: "Aviso portal \(err.portal.displayName)",
                    message: err.message
                )
            }
            let warnSuffix = report.errors.isEmpty ? "" : " (\(report.errors.count) portales con aviso)"
            let summaryMsg = "Búsqueda completada: \(accepted) compatibles, \(rejected) rechazadas automáticamente\(warnSuffix)."
            statusBanner = summaryMsg
            await logActivity(level: .info, category: .portals, action: "Buscar portales", message: summaryMsg)
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
            await logActivity(level: .error, category: .portals, action: "Error buscando portales", message: error.localizedDescription)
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
            let okMsg = "Análisis IA completado (\(result.modelUsed)): \(offer.title) -> \(Int(result.viabilityScore))%."
            statusBanner = okMsg
            await logActivity(level: .info, category: .ai, action: "Analizar oferta con IA", message: okMsg)
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
            await logActivity(level: .error, category: .ai, action: "Error análisis IA", message: "\(offer.title): \(error.localizedDescription)")
        }
    }

    public func computeSemanticScore(for offer: JobOffer) async {
        guard let repo = repository else { return }
        guard offer.status != .rejected else {
            errorBanner = "Esta oferta está rechazada; restáurala primero."
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            let orchestrator = AIOrchestrator(repository: repo, secretStore: secretStore)
            let service = EmbeddingService(orchestrator: orchestrator)
            let score = try await service.computeSemanticMatch(profile: profile, offer: offer)
            try await repo.updateOfferSemanticScore(offerId: offer.id, semanticScore: score)
            let msg = "Similitud semántica calculada para '\(offer.title)': \(Int(score))%."
            statusBanner = msg
            await logActivity(level: .info, category: .ai, action: "Matching semántico", message: msg)
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
            await logActivity(level: .error, category: .ai, action: "Error matching semántico", message: "\(offer.title): \(error.localizedDescription)")
        }
    }

    public func generateInterviewPrep(for offer: JobOffer, gaps: [String] = []) async {
        guard let repo = repository else { return }
        guard offer.status != .rejected else {
            errorBanner = "Esta oferta está rechazada; restáurala antes de preparar la entrevista."
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            let orchestrator = AIOrchestrator(repository: repo, secretStore: secretStore)
            let generator = InterviewPrepGenerator(orchestrator: orchestrator)
            let guide = try await generator.generate(offer: offer, profile: profile, gaps: gaps)
            try await repo.saveInterviewPrep(guide)
            let msg = "Guía de entrevista generada para '\(offer.title)' con \(guide.modelUsed)."
            statusBanner = msg
            await logActivity(level: .info, category: .materials, action: "Preparar entrevista", message: msg)
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
            await logActivity(level: .error, category: .materials, action: "Error preparando entrevista", message: "\(offer.title): \(error.localizedDescription)")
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
            let msg = "CV ATS y carta generados para '\(offer.title)' con \(material.modelUsed)."
            statusBanner = msg
            await logActivity(level: .info, category: .materials, action: "Generar CV y carta", message: msg)
            await reloadAll()
        } catch {
            errorBanner = error.localizedDescription
            await logActivity(level: .error, category: .materials, action: "Error generando CV y carta", message: "\(offer.title): \(error.localizedDescription)")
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
            let msg = "Perfil importado desde '\(url.lastPathComponent)'."
            statusBanner = msg
            await logActivity(level: .info, category: .profile, action: "Importar CV", message: msg)
        } catch {
            errorBanner = "Error importando CV: \(error.localizedDescription)"
            await logActivity(level: .error, category: .profile, action: "Error importando CV", message: error.localizedDescription)
        }
    }

    public func saveCriteriaAndPortals() async {
        guard let repo = repository else { return }
        do {
            try await repo.saveSearchCriteria(criteria)
            try await repo.savePortalSettings(portalSettings)
            try await repo.saveMCPPortalServers(mcpPortalServers)
            statusBanner = "Criterios, reglas de rechazo, portales y servidores MCP guardados."
            await logActivity(level: .info, category: .portals, action: "Guardar criterios y portales", message: statusBanner ?? "")
        } catch {
            errorBanner = error.localizedDescription
            await logActivity(level: .error, category: .portals, action: "Error guardando portales", message: error.localizedDescription)
        }
    }

    public func discoverMCPTools(for server: MCPPortalServerConfig, token: String?) async -> [MCPToolDescriptor] {
        do {
            let client = MCPClient()
            let tools = try await client.listTools(server: server, bearerToken: token)
            statusBanner = "MCP '\(server.name)' devolvió \(tools.count) herramienta(s)."
            await logActivity(level: .info, category: .portals, action: "Descubrir herramientas MCP", message: statusBanner ?? "")
            return tools
        } catch {
            errorBanner = "Error consultando MCP '\(server.name)': \(error.localizedDescription)"
            await logActivity(level: .error, category: .portals, action: "Error MCP \(server.name)", message: error.localizedDescription)
            return []
        }
    }

    public func saveAIModelsAndOrchestrator() async {
        guard let repo = repository else { return }
        do {
            try await repo.saveLLMModels(llmModels)
            try await repo.saveOrchestratorConfig(orchestratorConfig)
            statusBanner = "Modelos IA y orquestador guardados."
        } catch {
            errorBanner = error.localizedDescription
            await logActivity(level: .error, category: .ai, action: "Error guardando modelos IA", message: error.localizedDescription)
        }
    }

    public func upsertLLMModel(_ model: LLMModelConfig, newAPIKey: String?, clearAPIKey: Bool = false) async {
        var normalized = model
        if normalized.provider.requiresAPIKey {
            normalized.apiKeySecretRef = normalized.apiKeySecretRef ?? "llm.key.\(normalized.id.uuidString)"
        } else {
            normalized.apiKeySecretRef = nil
        }

        let isEdit: Bool
        if let idx = llmModels.firstIndex(where: { $0.id == normalized.id }) {
            llmModels[idx] = normalized
            isEdit = true
        } else {
            llmModels.append(normalized)
            isEdit = false
        }

        if let keyRef = normalized.apiKeySecretRef {
            if clearAPIKey {
                try? await secretStore.deleteSecret(forKey: keyRef)
            } else if let key = newAPIKey?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
                do {
                    try await secretStore.setSecret(key, forKey: keyRef)
                } catch {
                    errorBanner = "Error guardando API Key en Keychain: \(error.localizedDescription)"
                    await logActivity(level: .error, category: .ai, action: "Error guardando API Key", message: error.localizedDescription)
                }
            }
        }

        await saveAIModelsAndOrchestrator()
        let actionTitle = isEdit ? "Editar modelo IA" : "Añadir modelo IA"
        let msg = "\(isEdit ? "Actualizado" : "Añadido") '\(normalized.name)' (\(normalized.provider.displayName) · \(normalized.modelIdentifier))."
        statusBanner = msg
        await logActivity(level: .info, category: .ai, action: actionTitle, message: msg)
    }

    public func deleteLLMModel(_ model: LLMModelConfig) async {
        llmModels.removeAll { $0.id == model.id }
        modelTestResults.removeValue(forKey: model.id)
        if orchestratorConfig.orchestratorModelId == model.id { orchestratorConfig.orchestratorModelId = nil }
        if orchestratorConfig.extractionModelId == model.id { orchestratorConfig.extractionModelId = nil }
        if orchestratorConfig.writingModelId == model.id { orchestratorConfig.writingModelId = nil }
        if orchestratorConfig.interviewModelId == model.id { orchestratorConfig.interviewModelId = nil }
        if orchestratorConfig.embeddingModelId == model.id { orchestratorConfig.embeddingModelId = nil }

        if let keyRef = model.apiKeySecretRef, !keyRef.isEmpty {
            try? await secretStore.deleteSecret(forKey: keyRef)
        }
        await saveAIModelsAndOrchestrator()
        await logActivity(level: .info, category: .ai, action: "Eliminar modelo IA", message: "Modelo '\(model.name)' eliminado.")
    }

    public func hasStoredAPIKey(for model: LLMModelConfig) async -> Bool {
        guard let ref = model.apiKeySecretRef, !ref.isEmpty else { return false }
        let value = try? await secretStore.getSecret(forKey: ref)
        return value != nil && !(value?.isEmpty ?? true)
    }

    public func fetchAvailableModels(
        provider: LLMProviderType,
        endpointURL: String,
        existingModel: LLMModelConfig?,
        typedAPIKey: String
    ) async -> (options: [AvailableModelOption], hint: String) {
        let curated = ModelCatalogService.curatedPresets(for: provider)
        let trimmedTyped = typedAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedKey: String?
        if !trimmedTyped.isEmpty {
            resolvedKey = trimmedTyped
        } else if let ref = existingModel?.apiKeySecretRef, !ref.isEmpty {
            resolvedKey = try? await secretStore.getSecret(forKey: ref)
        } else {
            resolvedKey = nil
        }

        do {
            let live = try await ModelCatalogService().fetchLiveModels(
                provider: provider,
                endpointURL: endpointURL,
                apiKey: resolvedKey
            )
            return (live, "\(live.count) modelo(s) cargados desde \(provider.displayName).")
        } catch {
            let reason = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return (curated, "Mostrando lista recomendada (\(reason)).")
        }
    }

    private func repairLegacyModelsIfNeeded() async {
        guard let repo = repository else { return }
        var repairedNotes: [String] = []

        for idx in llmModels.indices {
            if llmModels[idx].provider == .antigravityGemini {
                let lowId = llmModels[idx].modelIdentifier
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                if lowId == "gemini-2.5-pro" || lowId == "models/gemini-2.5-pro" {
                    llmModels[idx].modelIdentifier = "gemini-3.1-pro-preview"
                    repairedNotes.append("\(llmModels[idx].name): gemini-2.5-pro -> gemini-3.1-pro-preview")
                }
            } else if llmModels[idx].provider == .ollama,
                      OllamaClient.isEmbeddingModelName(llmModels[idx].modelIdentifier),
                      llmModels[idx].capabilities != [.embedding] {
                llmModels[idx].capabilities = [.embedding]
                llmModels[idx].priority = min(llmModels[idx].priority, 5)
                repairedNotes.append("\(llmModels[idx].name): marcado como solo Embeddings")
            }
        }

        guard !repairedNotes.isEmpty else { return }
        do {
            try await repo.saveLLMModels(llmModels)
            let summary = repairedNotes.joined(separator: "; ")
            await logActivity(
                level: .info,
                category: .ai,
                action: "Migración automática de modelos IA",
                message: summary
            )
            statusBanner = "Modelos actualizados automáticamente: \(summary)"
        } catch {
            await logActivity(
                level: .warning,
                category: .ai,
                action: "Aviso migración modelos",
                message: error.localizedDescription
            )
        }
    }

    public func discoverOllamaModels(endpoint: String = "http://localhost:11434") async {
        isBusy = true
        defer { isBusy = false }
        do {
            let client = OllamaClient()
            let names = try await client.discoverModels(baseURL: endpoint)
            var added = 0
            for name in names {
                let isEmbed = OllamaClient.isEmbeddingModelName(name)
                let caps: Set<AITaskType> = isEmbed
                    ? [.embedding]
                    : [.triage, .extraction, .deepAnalysis, .cvGeneration, .coverLetter, .interviewPrep, .orchestrator]
                if let existingIdx = llmModels.firstIndex(where: { $0.provider == .ollama && $0.modelIdentifier == name }) {
                    if isEmbed && llmModels[existingIdx].capabilities != [.embedding] {
                        llmModels[existingIdx].capabilities = [.embedding]
                        llmModels[existingIdx].priority = min(llmModels[existingIdx].priority, 5)
                    }
                } else {
                    llmModels.append(LLMModelConfig(
                        name: "Ollama \(name)",
                        provider: .ollama,
                        modelIdentifier: name,
                        endpointURL: endpoint,
                        isLocal: true,
                        priority: isEmbed ? 5 : 80,
                        capabilities: caps
                    ))
                    added += 1
                }
            }
            await saveAIModelsAndOrchestrator()
            let msg = "Ollama detectó \(names.count) modelo(s) locales (\(added) nuevo(s))."
            statusBanner = msg
            await logActivity(level: .info, category: .ai, action: "Detectar Ollama", message: msg)
        } catch {
            errorBanner = "No se pudo conectar con Ollama en \(endpoint): \(error.localizedDescription)"
            await logActivity(level: .error, category: .ai, action: "Error detectando Ollama", message: error.localizedDescription)
        }
    }

    public func applyOllamaMultiRolePreset(endpoint: String = "http://localhost:11434") async {
        let preset = OllamaPresetBuilder.applyPreset(
            existingModels: llmModels,
            existingConfig: orchestratorConfig,
            endpoint: endpoint
        )
        llmModels = preset.models
        orchestratorConfig = preset.orchestratorConfig
        await saveAIModelsAndOrchestrator()
        let msg = "Preset Ollama aplicado: extracción/redacción/entrevista=\(preset.roleSummary[.extraction] ?? "qwen3:8b"), embeddings=\(preset.roleSummary[.embedding] ?? "bge-m3")."
        statusBanner = msg
        await logActivity(level: .info, category: .ai, action: "Aplicar preset Ollama", message: msg)
    }

    public func detectLocalCLIProviders() async {
        isBusy = true
        defer { isBusy = false }
        let detected = LocalCLIClient.detectInstalledCLIs()
        guard !detected.isEmpty else {
            let msg = "No se detectaron los binarios 'agy' ni 'claude' en las rutas estándar."
            errorBanner = msg
            await logActivity(level: .warning, category: .ai, action: "Detectar CLIs locales", message: msg)
            return
        }

        var addedCount = 0
        for item in detected {
            switch item.provider {
            case .antigravityCLI:
                let discovered = (try? await LocalCLIClient.discoverAntigravityModels(binaryPath: item.binaryPath)) ?? []
                let preferred = discovered.isEmpty
                    ? [CLIDiscoveredModel(modelId: "default", displayName: "Antigravity (Por defecto)")]
                    : [CLIDiscoveredModel(modelId: "default", displayName: "Antigravity (Por defecto)")] + Array(discovered.prefix(4))
                for m in preferred {
                    if !llmModels.contains(where: { $0.provider == .antigravityCLI && $0.modelIdentifier == m.modelId }) {
                        llmModels.append(LLMModelConfig(
                            name: m.modelId == "default" ? "Antigravity CLI (default)" : "Antigravity CLI · \(m.displayName)",
                            provider: .antigravityCLI,
                            modelIdentifier: m.modelId,
                            endpointURL: item.binaryPath,
                            isLocal: false,
                            priority: 40,
                            capabilities: [.triage, .extraction, .deepAnalysis, .cvGeneration, .coverLetter, .interviewPrep, .orchestrator]
                        ))
                        addedCount += 1
                    }
                }
            case .claudeCLI:
                let candidates = [("sonnet", "Claude CLI · Sonnet"), ("opus", "Claude CLI · Opus")]
                for (id, label) in candidates {
                    if !llmModels.contains(where: { $0.provider == .claudeCLI && $0.modelIdentifier == id }) {
                        llmModels.append(LLMModelConfig(
                            name: label,
                            provider: .claudeCLI,
                            modelIdentifier: id,
                            endpointURL: item.binaryPath,
                            isLocal: false,
                            priority: 45,
                            capabilities: [.deepAnalysis, .cvGeneration, .coverLetter, .interviewPrep, .orchestrator]
                        ))
                        addedCount += 1
                    }
                }
            default:
                break
            }
        }

        await saveAIModelsAndOrchestrator()
        let tools = detected.map { "\($0.provider.displayName) (\($0.binaryPath))" }.joined(separator: ", ")
        let msg = "CLIs detectados: \(tools). Se añadieron \(addedCount) entrada(s) sin API key."
        statusBanner = msg
        await logActivity(level: .info, category: .ai, action: "Detectar CLIs locales", message: msg)
    }

    public func testLLMModel(_ model: LLMModelConfig) async {
        testingModelIds.insert(model.id)
        defer { testingModelIds.remove(model.id) }

        let tester = ModelHealthTester(secretStore: secretStore)
        let result = await tester.test(model: model)
        modelTestResults[model.id] = result

        if result.isSuccess {
            statusBanner = "Test OK '\(model.name)' en \(result.latencyMs) ms: \(result.summary)"
            await logActivity(level: .info, category: .ai, action: "Test modelo IA", message: "[\(model.name)] \(result.summary) (\(result.latencyMs) ms)")
        } else {
            let errDetail = result.errorMessage ?? result.summary
            errorBanner = "Test fallido '\(model.name)': \(errDetail)"
            await logActivity(level: .error, category: .ai, action: "Fallo test modelo IA", message: "[\(model.name)] \(errDetail) (\(result.latencyMs) ms)")
        }
    }

    public func testAllLLMModels() async {
        guard !llmModels.isEmpty else { return }
        isBusy = true
        defer { isBusy = false }

        let modelsSnapshot = llmModels
        for m in modelsSnapshot {
            testingModelIds.insert(m.id)
        }
        defer {
            for m in modelsSnapshot {
                testingModelIds.remove(m.id)
            }
        }

        var passed = 0
        var failed = 0
        let tester = ModelHealthTester(secretStore: secretStore)
        for model in modelsSnapshot {
            let res = await tester.test(model: model)
            modelTestResults[model.id] = res
            testingModelIds.remove(model.id)
            if res.isSuccess {
                passed += 1
                await logActivity(level: .info, category: .ai, action: "Test lote modelos", message: "OK '\(model.name)' (\(res.latencyMs) ms): \(res.summary)")
            } else {
                failed += 1
                await logActivity(level: .error, category: .ai, action: "Fallo lote modelos", message: "ERROR '\(model.name)' (\(res.latencyMs) ms): \(res.errorMessage ?? res.summary)")
            }
        }

        let summaryMsg = "Testeador completado: \(passed) OK, \(failed) con error."
        if failed == 0 {
            statusBanner = summaryMsg
        } else {
            errorBanner = summaryMsg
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
            if let check = updateCheck {
                await logActivity(level: .info, category: .system, action: "Comprobar actualizaciones", message: "Versión actual \(AppVersion.current), última \(check.latestVersion) (disponible: \(check.hasUpdate)).")
            }
        } catch {
            errorBanner = "Error comprobando actualizaciones: \(error.localizedDescription)"
            await logActivity(level: .error, category: .system, action: "Error comprobando actualizaciones", message: error.localizedDescription)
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
            await logActivity(level: .info, category: .system, action: "Instalar actualización", message: "Instalando \(release.tagName).")
            NSApp.terminate(nil)
        } catch {
            errorBanner = error.localizedDescription
            await logActivity(level: .error, category: .system, action: "Error instalando actualización", message: error.localizedDescription)
        }
    }

    // MARK: - Backup Export & Restore

    public func exportBackup(to url: URL, includeOffersAndMaterials: Bool = true) async {
        guard let repo = repository else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let archive = try await BackupService.writeBackupFile(
                from: repo,
                to: url,
                includeOffersAndMaterials: includeOffersAndMaterials
            )
            NSWorkspace.shared.activateFileViewerSelecting([url])
            let msg = "Backup guardado en '\(url.lastPathComponent)': \(archive.summaryText)"
            statusBanner = msg
            await logActivity(level: .info, category: .system, action: "Exportar backup", message: msg)
        } catch {
            errorBanner = "Error exportando backup: \(error.localizedDescription)"
            await logActivity(level: .error, category: .system, action: "Error exportando backup", message: error.localizedDescription)
        }
    }

    public func exportQuickBackup(includeOffersAndMaterials: Bool = true) async {
        do {
            try AppPaths.ensureDirectoriesExist()
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let stamp = formatter.string(from: Date())
            let url = AppPaths.exportsDirectory.appendingPathComponent("EmpleoRadar-Backup-\(stamp).json")
            await exportBackup(to: url, includeOffersAndMaterials: includeOffersAndMaterials)
        } catch {
            errorBanner = "No se pudo preparar directorio de exportación: \(error.localizedDescription)"
            await logActivity(level: .error, category: .system, action: "Error backup rápido", message: error.localizedDescription)
        }
    }

    public func restoreBackup(from url: URL, restoreOffersAndMaterials: Bool = true) async {
        guard let repo = repository else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let archive = try await BackupService.restoreBackup(
                from: url,
                into: repo,
                restoreOffersAndMaterials: restoreOffersAndMaterials
            )
            await reloadAll()
            let msg = "Backup restaurado desde '\(url.lastPathComponent)' (v\(archive.appVersion)): \(archive.summaryText)"
            statusBanner = msg
            await logActivity(level: .info, category: .system, action: "Restaurar backup", message: msg)
        } catch {
            errorBanner = "Error restaurando backup: \(error.localizedDescription)"
            await logActivity(level: .error, category: .system, action: "Error restaurando backup", message: error.localizedDescription)
        }
    }

    // MARK: - Unified Activity & Error Logs

    public func logActivity(
        level: ActivityLogLevel = .info,
        category: ActivityLogCategory,
        action: String,
        message: String
    ) async {
        let entry = ActivityLogEntry(
            level: level,
            category: category,
            action: action,
            message: message,
            source: "GUI"
        )
        activityLogs.insert(entry, at: 0)
        if activityLogs.count > 500 {
            activityLogs.removeLast(activityLogs.count - 500)
        }
        appendActivityLogFile(entry)
        if let repo = repository {
            try? await repo.appendActivityLog(entry)
        }
    }

    public func clearActivityLogs() async {
        guard let repo = repository else { return }
        do {
            try await repo.clearActivityLogs()
            try? FileManager.default.removeItem(at: AppPaths.activityLogURL)
            activityLogs = []
            statusBanner = "Registro de acciones y errores vaciado."
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    public func exportActivityLogs() {
        do {
            try AppPaths.ensureDirectoriesExist()
            let formatter = ISO8601DateFormatter()
            let lines = activityLogs.map { entry in
                "[\(formatter.string(from: entry.timestamp))] [\(entry.level.rawValue.uppercased())] [\(entry.source)/\(entry.category.displayName)] \(entry.action): \(entry.message)"
            }.joined(separator: "\n")
            let fileURL = AppPaths.exportsDirectory.appendingPathComponent("EmpleoRadar-Registro.log")
            try lines.write(to: fileURL, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([fileURL])
            statusBanner = "Registro exportado a \(fileURL.lastPathComponent)."
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    private func appendActivityLogFile(_ entry: ActivityLogEntry) {
        let formatter = ISO8601DateFormatter()
        let line = "[\(formatter.string(from: entry.timestamp))] [\(entry.level.rawValue.uppercased())] [\(entry.source)/\(entry.category.displayName)] \(entry.action): \(entry.message)\n"
        guard let data = line.data(using: .utf8) else { return }
        let url = AppPaths.activityLogURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            if let handle = try? FileHandle(forWritingTo: url) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            }
        } else {
            try? data.write(to: url)
        }
    }
}
