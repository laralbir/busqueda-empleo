import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoPortals
@testable import EmpleoAI
@testable import EmpleoDaemonCore

private struct StaticPortalConnector: JobPortalConnector {
    let portal: PortalSource = .remotive
    let offers: [JobOffer]
    func search(criteria: SearchCriteria) async throws -> [JobOffer] { offers }
}

private actor CountingHTTPClient: HTTPClient {
    private(set) var aiCallCount = 0

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        aiCallCount += 1
        let bodyStr = request.body.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let contentJSON: String
        if bodyStr.contains("viabilityScore") {
            contentJSON = """
            {"viabilityScore":88,"isViable":true,"summary":"Buen encaje","strengths":["Swift"],"gaps":[],"atsKeywords":["Swift"]}
            """
        } else {
            contentJSON = """
            {"targetTitle":"Senior Swift","professionalSummary":"Experto Swift","highlightedSkills":["Swift"],"atsKeywordsIncluded":["Swift"],"coverLetter":"Hola equipo"}
            """
        }
        let escaped = contentJSON
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        let payload = """
        {"message":{"role":"assistant","content":"\(escaped)"},"prompt_eval_count":100,"eval_count":50}
        """
        return HTTPResponse(statusCode: 200, body: Data(payload.utf8))
    }
}

@Suite("DaemonEngine Lifecycle & Pass Tests")
struct DaemonEngineTests {
    @Test("Executes full pass, skips AI for rejected/banned offers (0 tokens), and generates materials for viable offers")
    func fullPassAndZeroTokensOnRejected() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DaemonEngineTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let repo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("test.sqlite"))
        try await repo.saveCandidateProfile(CandidateProfile(fullName: "Carlos", headline: "Swift Dev"))
        try await repo.saveSearchCriteria(SearchCriteria(
            targetRoles: ["Swift"],
            minSalaryEUR: 45000,
            allowedWorkModes: [.remote, .hybrid],
            rejection: RejectionCriteria(
                excludedRoles: ["Junior"],
                excludedLanguages: [LanguageExclusion(language: "Alemán", rejectAtOrAboveLevel: nil)]
            )
        ))
        try await repo.addBannedCompany(BannedCompany(name: "Spam Corp SL"))
        try await repo.savePortalSettings([PortalSettings(portal: .remotive, isEnabled: true)])
        try await repo.saveLLMModels([
            LLMModelConfig(name: "Qwen", provider: .ollama, modelIdentifier: "qwen2.5-coder:14b", endpointURL: "http://localhost:11434", isLocal: true)
        ])
        try await repo.saveDaemonConfig(DaemonConfig(autoAnalyzeWithAI: true, autoGenerateMaterials: true, minimumMatchScoreForAI: 20, minimumViabilityScoreForCV: 65))

        let viableOffer = JobOffer(
            portal: .remotive,
            externalId: "rem-1",
            url: URL(string: "https://remotive.com/1")!,
            title: "Senior Swift Developer",
            company: "Good Tech",
            location: "España",
            workMode: .remote,
            salaryMinEUR: 55000,
            salaryMaxEUR: 65000,
            description: "Swift 6 remote."
        )
        let rejectedByRole = JobOffer(
            portal: .remotive,
            externalId: "rem-2",
            url: URL(string: "https://remotive.com/2")!,
            title: "Junior Swift Developer",
            company: "Good Tech 2",
            location: "España",
            workMode: .remote,
            salaryMinEUR: 55000,
            salaryMaxEUR: 65000
        )
        let rejectedByBanned = JobOffer(
            portal: .remotive,
            externalId: "rem-3",
            url: URL(string: "https://remotive.com/3")!,
            title: "Senior Swift Developer",
            company: "Spam Corp",
            location: "España",
            workMode: .remote
        )

        let aiHTTP = CountingHTTPClient()
        let aggregator = PortalAggregator(connectors: [
            StaticPortalConnector(offers: [viableOffer, rejectedByRole, rejectedByBanned])
        ])
        let orchestrator = AIOrchestrator(repository: repo, secretStore: InMemorySecretStore(), httpClient: aiHTTP)
        let engine = DaemonEngine(
            repository: repo,
            aggregator: aggregator,
            orchestrator: orchestrator,
            logFileURL: dir.appendingPathComponent("daemon.log")
        )

        let snapshot = await engine.triggerPassNow()
        #expect(snapshot.lastPassNewOffers == 1)
        #expect(snapshot.lastPassRejectedOffers == 2)
        #expect(snapshot.lastPassAnalyzedOffers == 1)

        // Only the 1 non-rejected viable offer triggers AI (1 evaluation + 1 CV generation = 2 calls, 0 for rejected)
        let calls = await aiHTTP.aiCallCount
        #expect(calls == 2)

        let storedRejected = try await repo.listOffers(status: .rejected)
        #expect(storedRejected.count == 2)
        #expect(storedRejected.allSatisfy { !$0.rejectionReasons.isEmpty })

        let materials = try await repo.listGeneratedMaterials()
        #expect(materials.count == 1)
        #expect(materials[0].offerTitle == "Senior Swift Developer")
    }

    @Test("Supports pause and resume lifecycle transitions")
    func pauseAndResume() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DaemonPauseTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let repo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("test.sqlite"))
        let engine = DaemonEngine(
            repository: repo,
            aggregator: PortalAggregator(connectors: []),
            orchestrator: AIOrchestrator(repository: repo, secretStore: InMemorySecretStore()),
            logFileURL: dir.appendingPathComponent("daemon.log")
        )

        await engine.startScheduler(runImmediately: false)
        var status = await engine.currentStatus()
        #expect(status.state == .running)

        await engine.pause()
        status = await engine.currentStatus()
        #expect(status.state == .paused)

        await engine.resume()
        status = await engine.currentStatus()
        #expect(status.state == .running)

        await engine.stop()
        status = await engine.currentStatus()
        #expect(status.state == .stopped)
    }

    @Test("Computes semanticScore with bge-m3 on accepted offers only and writes daemon activity logs")
    func daemonComputesSemanticScoreAndLogsActivity() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DaemonSemanticTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let repo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("test.sqlite"))
        try await repo.saveCandidateProfile(CandidateProfile(
            fullName: "Carlos",
            headline: "Senior Swift macOS",
            skills: [SkillItem(name: "Swift")]
        ))
        try await repo.saveSearchCriteria(SearchCriteria(
            targetRoles: ["Swift"],
            allowedWorkModes: [.remote],
            rejection: RejectionCriteria(excludedRoles: ["PHP"])
        ))
        try await repo.savePortalSettings([PortalSettings(portal: .remotive, isEnabled: true)])

        let embedModel = LLMModelConfig(
            name: "Ollama bge-m3",
            provider: .ollama,
            modelIdentifier: "bge-m3",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            capabilities: [.embedding]
        )
        let genModel = LLMModelConfig(
            name: "Ollama qwen3:8b",
            provider: .ollama,
            modelIdentifier: "qwen3:8b",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            capabilities: [.triage, .extraction, .deepAnalysis]
        )
        try await repo.saveLLMModels([embedModel, genModel])
        try await repo.saveOrchestratorConfig(OrchestratorConfig(
            extractionModelId: genModel.id,
            embeddingModelId: embedModel.id
        ))
        try await repo.saveDaemonConfig(DaemonConfig(
            autoAnalyzeWithAI: true,
            autoGenerateMaterials: false,
            minimumMatchScoreForAI: 95 // Skip generative eval so only embeddings run
        ))

        let accepted = JobOffer(
            portal: .remotive,
            externalId: "acc-1",
            url: URL(string: "https://remotive.com/acc-1")!,
            title: "Senior Swift Developer",
            company: "Good Co",
            location: "Madrid",
            workMode: .remote
        )
        let rejected = JobOffer(
            portal: .remotive,
            externalId: "rej-1",
            url: URL(string: "https://remotive.com/rej-1")!,
            title: "PHP Legacy Developer",
            company: "Legacy Co",
            location: "Madrid",
            workMode: .remote
        )

        actor EmbedCounter: HTTPClient {
            var embedCalls = 0
            func send(_ request: HTTPRequest) async throws -> HTTPResponse {
                if request.url.path == "/api/embed" {
                    embedCalls += 1
                    return HTTPResponse(statusCode: 200, body: Data(#"{"embeddings":[[0.8,0.6]]}"#.utf8))
                }
                return HTTPResponse(statusCode: 500, body: Data())
            }
        }

        let http = EmbedCounter()
        let engine = DaemonEngine(
            repository: repo,
            aggregator: PortalAggregator(connectors: [StaticPortalConnector(offers: [accepted, rejected])]),
            orchestrator: AIOrchestrator(repository: repo, secretStore: InMemorySecretStore(), httpClient: http),
            logFileURL: dir.appendingPathComponent("daemon.log")
        )

        _ = await engine.triggerPassNow()

        // 2 embed calls for accepted offer (profile + offer), 0 for rejected offer
        #expect(await http.embedCalls == 2)

        let storedAccepted = try await repo.findOffer(id: accepted.id)
        #expect(storedAccepted?.semanticScore == 100.0)
        let storedRejected = try await repo.findOffer(id: rejected.id)
        #expect(storedRejected?.semanticScore == nil)

        let logs = try await repo.listActivityLogs()
        #expect(!logs.isEmpty)
        #expect(logs.allSatisfy { $0.source == "Daemon" })
    }
}
