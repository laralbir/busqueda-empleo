import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoPortals
@testable import EmpleoAI

@Suite("Multi-Role Routing, Ollama Preset, Embeddings & Interview Prep Tests")
struct MultiRoleAndEmbeddingsTests {
    private func makeTempRepo() async throws -> (EmpleoRepository, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("EmpleoMultiRole-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let repo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("test.sqlite"))
        return (repo, dir)
    }

    @Test("OllamaClient embeds using modern /api/embed and falls back to /api/embeddings on 404")
    func ollamaEmbedModernAndLegacy() async throws {
        let embedModel = LLMModelConfig(
            name: "Ollama bge-m3",
            provider: .ollama,
            modelIdentifier: "bge-m3",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            capabilities: [.embedding]
        )

        let modernClient = MockAIHTTPClient { req in
            #expect(req.url.path == "/api/embed")
            return HTTPResponse(
                statusCode: 200,
                body: Data(#"{"embeddings":[[0.6,0.8]],"prompt_eval_count":12}"#.utf8)
            )
        }
        let res1 = try await OllamaClient(httpClient: modernClient).embed(model: embedModel, input: "Swift macOS", apiKey: nil)
        #expect(res1.vector == [0.6, 0.8])
        #expect(res1.inputTokens == 12)
        #expect(res1.estimatedCostUSD == 0)

        let legacyClient = MockAIHTTPClient { req in
            if req.url.path == "/api/embed" {
                return HTTPResponse(statusCode: 404, body: Data())
            }
            #expect(req.url.path == "/api/embeddings")
            return HTTPResponse(
                statusCode: 200,
                body: Data(#"{"embedding":[0.1,0.2,0.3]}"#.utf8)
            )
        }
        let res2 = try await OllamaClient(httpClient: legacyClient).embed(model: embedModel, input: "Swift macOS", apiKey: nil)
        #expect(res2.vector == [0.1, 0.2, 0.3])
    }

    @Test("EmbeddingService computes cosine similarity accurately and normalizes 0..100")
    func embeddingServiceCosineSimilarity() async throws {
        #expect(EmbeddingService.cosineSimilarity([1, 0], [1, 0]) == 1.0)
        #expect(EmbeddingService.cosineSimilarity([1, 0], [0, 1]) == 0.0)
        #expect(EmbeddingService.cosineSimilarity([], []) == 0.0)
        #expect(EmbeddingService.normalizedScore(similarity: 0.864) == 86.0)

        let (repo, dir) = try await makeTempRepo()
        defer { try? FileManager.default.removeItem(at: dir) }

        let embedModel = LLMModelConfig(
            name: "Ollama bge-m3",
            provider: .ollama,
            modelIdentifier: "bge-m3",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            capabilities: [.embedding]
        )
        try await repo.saveLLMModels([embedModel])
        try await repo.saveOrchestratorConfig(OrchestratorConfig(embeddingModelId: embedModel.id))

        let http = MockAIHTTPClient { req in
            let body = req.body.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            // Return slightly different positive vectors -> high similarity
            if body.contains("Perfil profesional") {
                return HTTPResponse(statusCode: 200, body: Data(#"{"embeddings":[[1.0,0.0,1.0]]}"#.utf8))
            }
            return HTTPResponse(statusCode: 200, body: Data(#"{"embeddings":[[1.0,0.0,0.5]]}"#.utf8))
        }

        let orchestrator = AIOrchestrator(repository: repo, secretStore: InMemorySecretStore(), httpClient: http)
        let service = EmbeddingService(orchestrator: orchestrator)
        let profile = CandidateProfile(fullName: "Carlos", headline: "Senior Swift", skills: [SkillItem(name: "Swift")])
        let offer = JobOffer(portal: .remotive, externalId: "1", url: URL(string: "https://example.com")!, title: "Swift Dev", company: "Acme", location: "Madrid")

        let score = try await service.computeSemanticMatch(profile: profile, offer: offer)
        // cos([1,0,1], [1,0,0.5]) = 1.5 / (sqrt(2)*sqrt(1.25)) = 1.5 / 1.5811 = ~0.9487 -> 95
        #expect(score == 95.0)
    }

    @Test("OllamaPresetBuilder applies qwen3:8b + bge-m3 defaults and honors environment overrides")
    func ollamaPresetBuilderAndEnvVars() {
        let defaults = OllamaPresetBuilder.applyPreset(existingModels: [], existingConfig: OrchestratorConfig(), environment: [:])
        #expect(defaults.models.count == 2)
        #expect(defaults.roleSummary[.extraction] == "qwen3:8b")
        #expect(defaults.roleSummary[.writing] == "qwen3:8b")
        #expect(defaults.roleSummary[.interview] == "qwen3:8b")
        #expect(defaults.roleSummary[.embedding] == "bge-m3")
        #expect(defaults.orchestratorConfig.extractionModelId == defaults.orchestratorConfig.writingModelId)
        #expect(defaults.orchestratorConfig.embeddingModelId != defaults.orchestratorConfig.extractionModelId)

        let custom = OllamaPresetBuilder.applyPreset(
            existingModels: defaults.models,
            existingConfig: defaults.orchestratorConfig,
            environment: [
                "EXTRACTION_MODEL": "qwen3:4b",
                "WRITING_MODEL": "gemma3:12b",
                "INTERVIEW_MODEL": "qwen3:8b",
                "EMBEDDING_MODEL": "bge-m3"
            ]
        )
        #expect(custom.roleSummary[.extraction] == "qwen3:4b")
        #expect(custom.roleSummary[.writing] == "gemma3:12b")
        let writingModel = custom.models.first { $0.id == custom.orchestratorConfig.writingModelId }
        #expect(writingModel?.modelIdentifier == "gemma3:12b")

        // Existing bge-m3:latest with chat capabilities gets repaired to [.embedding] only
        let legacyEmbed = LLMModelConfig(
            name: "Ollama bge-m3:latest",
            provider: .ollama,
            modelIdentifier: "bge-m3:latest",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            capabilities: [.triage, .deepAnalysis]
        )
        let repaired = OllamaPresetBuilder.applyPreset(existingModels: [legacyEmbed], existingConfig: OrchestratorConfig(), environment: [:])
        #expect(repaired.orchestratorConfig.embeddingModelId == legacyEmbed.id)
        let updatedEmbed = repaired.models.first { $0.id == legacyEmbed.id }
        #expect(updatedEmbed?.capabilities == [.embedding])
    }

    @Test("AIOrchestrator routes by explicit role and falls back to local when cloud budget exceeded")
    func multiRoleRoutingAndBudgetFallback() async throws {
        let (repo, dir) = try await makeTempRepo()
        defer { try? FileManager.default.removeItem(at: dir) }

        let extractionLocal = LLMModelConfig(
            name: "Local Extract",
            provider: .ollama,
            modelIdentifier: "qwen3:8b",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            capabilities: [.triage, .extraction, .cvGeneration, .interviewPrep]
        )
        let writingCloud = LLMModelConfig(
            name: "Cloud Writer",
            provider: .claude,
            modelIdentifier: "claude-sonnet-4-5",
            endpointURL: "https://api.anthropic.com/v1/messages",
            isLocal: false,
            capabilities: [.cvGeneration, .coverLetter],
            inputCostPerMillionUSD: 3.0,
            outputCostPerMillionUSD: 15.0,
            apiKeySecretRef: "key.claude"
        )
        let interviewLocal = LLMModelConfig(
            name: "Local Interview",
            provider: .ollama,
            modelIdentifier: "qwen3:8b-interview",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            capabilities: [.interviewPrep]
        )

        try await repo.saveLLMModels([extractionLocal, writingCloud, interviewLocal])
        try await repo.saveOrchestratorConfig(OrchestratorConfig(
            extractionModelId: extractionLocal.id,
            writingModelId: writingCloud.id,
            interviewModelId: interviewLocal.id,
            dailyCloudTokenLimit: 100
        ))

        let http = MockAIHTTPClient { req in
            if req.url.host == "api.anthropic.com" {
                return HTTPResponse(statusCode: 200, body: Data(#"{"content":[{"text":"cloud-ok"}],"usage":{"input_tokens":80,"output_tokens":40}}"#.utf8))
            }
            return HTTPResponse(statusCode: 200, body: Data(#"{"message":{"role":"assistant","content":"local-ok"},"prompt_eval_count":10,"eval_count":5}"#.utf8))
        }

        let secrets = InMemorySecretStore(initialValues: ["key.claude": "sk-test"])
        let orchestrator = AIOrchestrator(repository: repo, secretStore: secrets, httpClient: http)

        let extractRes = try await orchestrator.execute(task: .extraction, systemPrompt: "s", userPrompt: "u")
        #expect(extractRes.model.id == extractionLocal.id)

        let interviewRes = try await orchestrator.execute(task: .interviewPrep, systemPrompt: "s", userPrompt: "u")
        #expect(interviewRes.model.id == interviewLocal.id)

        let writeRes1 = try await orchestrator.execute(task: .cvGeneration, systemPrompt: "s", userPrompt: "u")
        #expect(writeRes1.model.id == writingCloud.id)
        #expect(writeRes1.usedFallbackToLocal == false)

        // Cloud budget (100 tokens) now exceeded (80+40 = 120) -> writing role falls back to local
        let writeRes2 = try await orchestrator.execute(task: .cvGeneration, systemPrompt: "s", userPrompt: "u")
        #expect(writeRes2.model.isLocal == true)
        #expect(writeRes2.usedFallbackToLocal == true)
    }

    @Test("InterviewPrepGenerator produces structured guide and persists in SQLite alongside semanticScore")
    func interviewPrepAndPersistence() async throws {
        let (repo, dir) = try await makeTempRepo()
        defer { try? FileManager.default.removeItem(at: dir) }

        let interviewModel = LLMModelConfig(
            name: "Ollama Interview",
            provider: .ollama,
            modelIdentifier: "qwen3:8b",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            capabilities: [.interviewPrep]
        )
        try await repo.saveLLMModels([interviewModel])
        try await repo.saveOrchestratorConfig(OrchestratorConfig(interviewModelId: interviewModel.id))

        let offer = JobOffer(
            portal: .manfred,
            externalId: "mf-99",
            url: URL(string: "https://getmanfred.com/99")!,
            title: "Staff Swift Engineer",
            company: "Manfred Client",
            location: "Madrid",
            salaryMinEUR: 70000,
            salaryMaxEUR: 85000
        )
        try await repo.upsertOffers([offer])
        try await repo.updateOfferSemanticScore(offerId: offer.id, semanticScore: 91.0)

        let reloaded = try await repo.findOffer(id: offer.id)
        #expect(reloaded?.semanticScore == 91.0)

        let payloadJSON = """
        {"roleSummary":"Entrevista orientada a Swift 6 y arquitectura modular.","technicalQuestions":[{"category":"Concurrencia","question":"¿Cómo funcionan los Actors?","suggestedAnswer":"Aíslan estado mutable evitando data races."}],"behavioralQuestions":[{"category":"STAR","question":"Liderazgo técnico","suggestedAnswer":"Caso real con métricas."}],"questionsToAskCompany":["¿Cómo medís deuda técnica?"],"gapMitigationTips":["Reforzar Metal"],"salaryNegotiationTips":["Banda 75k-85k EUR"]}
        """
        let escaped = payloadJSON
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let http = MockAIHTTPClient { _ in
            HTTPResponse(statusCode: 200, body: Data("{\"message\":{\"role\":\"assistant\",\"content\":\"\(escaped)\"},\"prompt_eval_count\":40,\"eval_count\":60}".utf8))
        }

        let orchestrator = AIOrchestrator(repository: repo, secretStore: InMemorySecretStore(), httpClient: http)
        let guide = try await InterviewPrepGenerator(orchestrator: orchestrator).generate(
            offer: offer,
            profile: CandidateProfile(fullName: "Carlos", headline: "Swift Architect")
        )
        try await repo.saveInterviewPrep(guide)

        let loadedGuide = try await repo.interviewPrepForOffer(offerId: offer.id)
        #expect(loadedGuide?.technicalQuestions.count == 1)
        #expect(loadedGuide?.behavioralQuestions.count == 1)
        #expect(loadedGuide?.questionsToAskCompany.first == "¿Cómo medís deuda técnica?")
        #expect(loadedGuide?.modelUsed == "Ollama Interview")
    }

    @Test("OrchestratorConfig decodes v0.2.0 JSON without new multi-role keys")
    func orchestratorConfigBackwardsCompatibility() throws {
        let legacyJSON = """
        {
          "strategy": "costAwareAuto",
          "preferLocalForTriage": true,
          "localOnlyMode": false,
          "dailyCloudTokenLimit": 120000,
          "monthlyCloudTokenLimit": 1500000,
          "dailyCloudBudgetUSD": 1.5,
          "monthlyCloudBudgetUSD": 20.0
        }
        """
        let decoded = try JSONDecoder().decode(OrchestratorConfig.self, from: Data(legacyJSON.utf8))
        #expect(decoded.dailyCloudTokenLimit == 120000)
        #expect(decoded.extractionModelId == nil)
        #expect(decoded.embeddingModelId == nil)
    }
}
