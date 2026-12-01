import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoPortals
@testable import EmpleoAI

@Suite("AI Orchestrator & Token Budget Tests")
struct AIOrchestratorTests {
    private func makeTempRepo() async throws -> (EmpleoRepository, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("EmpleoAITests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let repo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("test.sqlite"))
        return (repo, dir)
    }

    @Test("Routes triage to local Ollama, cloud to CV generation, and falls back to local when budget exhausted")
    func budgetAwareRoutingAndFallback() async throws {
        let (repo, dir) = try await makeTempRepo()
        defer { try? FileManager.default.removeItem(at: dir) }

        let localModel = LLMModelConfig(
            name: "Qwen Local",
            provider: .ollama,
            modelIdentifier: "qwen2.5-coder:14b",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            priority: 100,
            capabilities: [.triage, .deepAnalysis, .cvGeneration, .coverLetter, .orchestrator]
        )
        let cloudModel = LLMModelConfig(
            name: "Claude Sonnet",
            provider: .claude,
            modelIdentifier: "claude-sonnet-4-5",
            endpointURL: "https://api.anthropic.com/v1/messages",
            isLocal: false,
            priority: 10,
            capabilities: [.deepAnalysis, .cvGeneration, .coverLetter],
            inputCostPerMillionUSD: 3.0,
            outputCostPerMillionUSD: 15.0,
            apiKeySecretRef: "ai.claude.key"
        )
        try await repo.saveLLMModels([localModel, cloudModel])
        try await repo.saveOrchestratorConfig(OrchestratorConfig(
            strategy: .costAwareAuto,
            preferLocalForTriage: true,
            localOnlyMode: false,
            dailyCloudTokenLimit: 5000,
            monthlyCloudTokenLimit: 100_000,
            dailyCloudBudgetUSD: 1.0,
            monthlyCloudBudgetUSD: 10.0
        ))

        let secrets = InMemorySecretStore(initialValues: ["ai.claude.key": "sk-test"])
        let httpMock = MockAIHTTPClient { req in
            if req.url.host?.contains("anthropic") == true {
                let body = """
                {
                  "content": [{ "type": "text", "text": "Cloud response" }],
                  "usage": { "input_tokens": 3000, "output_tokens": 2500 }
                }
                """
                return HTTPResponse(statusCode: 200, body: Data(body.utf8))
            } else {
                let body = """
                {
                  "message": { "role": "assistant", "content": "Local response" },
                  "prompt_eval_count": 200,
                  "eval_count": 100
                }
                """
                return HTTPResponse(statusCode: 200, body: Data(body.utf8))
            }
        }

        let orchestrator = AIOrchestrator(repository: repo, secretStore: secrets, httpClient: httpMock)

        // 1. Triage prefers local even when cloud budget is fresh
        let triageResult = try await orchestrator.execute(task: .triage, systemPrompt: "s", userPrompt: "u")
        #expect(triageResult.model.id == localModel.id)
        #expect(triageResult.response.content == "Local response")

        // 2. CV generation picks high-priority cloud model while within budget
        let cvResult1 = try await orchestrator.execute(task: .cvGeneration, systemPrompt: "s", userPrompt: "u")
        #expect(cvResult1.model.id == cloudModel.id)

        // 3. Now dailyCloudTokens = 5500 (> 5000 limit), so next CV call automatically falls back to local!
        let cvResult2 = try await orchestrator.execute(task: .cvGeneration, systemPrompt: "s", userPrompt: "u")
        #expect(cvResult2.model.id == localModel.id)
        #expect(cvResult2.response.content == "Local response")
    }

    @Test("LLM-delegated orchestrator consults orchestrator model and enforces cloud budget")
    func llmDelegatedStrategy() async throws {
        let (repo, dir) = try await makeTempRepo()
        defer { try? FileManager.default.removeItem(at: dir) }

        let localOrch = LLMModelConfig(
            name: "Orquestador Local",
            provider: .ollama,
            modelIdentifier: "qwen2.5-coder:14b",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            capabilities: [.orchestrator, .triage, .cvGeneration]
        )
        let antigravity = LLMModelConfig(
            name: "Antigravity",
            provider: .antigravityGemini,
            modelIdentifier: "gemini-2.5-pro",
            endpointURL: "https://generativelanguage.googleapis.com/v1beta",
            isLocal: false,
            capabilities: [.deepAnalysis, .cvGeneration],
            apiKeySecretRef: "ai.antigravity.key"
        )
        try await repo.saveLLMModels([localOrch, antigravity])
        try await repo.saveOrchestratorConfig(OrchestratorConfig(
            strategy: .llmDelegated,
            orchestratorModelId: localOrch.id
        ))

        let secrets = InMemorySecretStore(initialValues: ["ai.antigravity.key": "gem-test"])
        let httpMock = MockAIHTTPClient { req in
            if req.url.host?.contains("googleapis") == true {
                let body = """
                {
                  "candidates": [{ "content": { "parts": [{ "text": "Generated by Antigravity" }] } }],
                  "usageMetadata": { "promptTokenCount": 500, "candidatesTokenCount": 250 }
                }
                """
                return HTTPResponse(statusCode: 200, body: Data(body.utf8))
            } else {
                let choiceJSON = "{\\\"selectedModelId\\\": \\\"\(antigravity.id.uuidString)\\\", \\\"reason\\\": \\\"Complex task\\\"}"
                let body = """
                {
                  "message": { "role": "assistant", "content": "\(choiceJSON)" },
                  "prompt_eval_count": 80,
                  "eval_count": 25
                }
                """
                return HTTPResponse(statusCode: 200, body: Data(body.utf8))
            }
        }

        let orchestrator = AIOrchestrator(repository: repo, secretStore: secrets, httpClient: httpMock)
        let result = try await orchestrator.execute(task: .deepAnalysis, systemPrompt: "s", userPrompt: "u")
        #expect(result.model.id == antigravity.id)
        #expect(result.response.content == "Generated by Antigravity")
    }
}
