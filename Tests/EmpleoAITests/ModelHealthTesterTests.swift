import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoPortals
@testable import EmpleoAI

@Suite("ModelHealthTester Tests")
struct ModelHealthTesterTests {
    @Test("Tests Ollama generative, Ollama embedding, CLI stub, and missing cloud API key cleanly")
    func testsConfiguredModelsMixedResults() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("TesterCLI-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let cliScript = dir.appendingPathComponent("agy-ok.sh")
        try "#!/bin/sh\necho 'OK'\n".write(to: cliScript, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cliScript.path)

        let genModel = LLMModelConfig(
            name: "Qwen 3 8B",
            provider: .ollama,
            modelIdentifier: "qwen3:8b",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            capabilities: [.triage, .extraction]
        )
        let embedModel = LLMModelConfig(
            name: "BGE M3",
            provider: .ollama,
            modelIdentifier: "bge-m3",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            capabilities: [.embedding]
        )
        let cliModel = LLMModelConfig(
            name: "Antigravity CLI",
            provider: .antigravityCLI,
            modelIdentifier: "default",
            endpointURL: cliScript.path,
            isLocal: false,
            capabilities: [.cvGeneration]
        )
        let cloudMissingKey = LLMModelConfig(
            name: "Claude Sin Key",
            provider: .claude,
            modelIdentifier: "claude-sonnet-4-5",
            endpointURL: "https://api.anthropic.com/v1/messages",
            isLocal: false,
            apiKeySecretRef: "missing.claude.key"
        )

        let mockHTTP = MockAIHTTPClient { req in
            if req.url.path == "/api/embed" {
                return HTTPResponse(statusCode: 200, body: Data(#"{"embeddings":[[0.1,0.2,0.3,0.4]],"prompt_eval_count":5}"#.utf8))
            }
            return HTTPResponse(statusCode: 200, body: Data(#"{"message":{"role":"assistant","content":"OK"},"prompt_eval_count":10,"eval_count":1}"#.utf8))
        }

        let tester = ModelHealthTester(secretStore: InMemorySecretStore(), httpClient: mockHTTP)
        let results = await tester.testAll(models: [genModel, embedModel, cliModel, cloudMissingKey])

        #expect(results.count == 4)
        #expect(results[0].isSuccess == true)
        #expect(results[0].summary.contains("OK"))
        #expect(results[1].isSuccess == true)
        #expect(results[1].summary.contains("4 dimensiones"))
        #expect(results[2].isSuccess == true)
        #expect(results[2].summary.contains("OK"))
        #expect(results[3].isSuccess == false)
        #expect((results[3].errorMessage ?? "").contains("Falta la API Key"))
    }

    @Test("Tests legacy bge-m3:latest with chat capabilities via /api/embed instead of /api/chat")
    func testsLegacyBgeM3WithChatCapabilitiesViaEmbed() async throws {
        let legacyEmbed = LLMModelConfig(
            name: "Ollama bge-m3:latest",
            provider: .ollama,
            modelIdentifier: "bge-m3:latest",
            endpointURL: "http://localhost:11434",
            isLocal: true,
            capabilities: [.triage, .deepAnalysis, .cvGeneration, .coverLetter]
        )

        let mockHTTP = MockAIHTTPClient { req in
            if req.url.path == "/api/chat" {
                return HTTPResponse(statusCode: 400, body: Data(#"{"error":"\"bge-m3:latest\" does not support chat"}"#.utf8))
            }
            #expect(req.url.path == "/api/embed")
            return HTTPResponse(statusCode: 200, body: Data(#"{"embeddings":[[0.25,0.5,0.75]],"prompt_eval_count":4}"#.utf8))
        }

        let res = await ModelHealthTester(secretStore: InMemorySecretStore(), httpClient: mockHTTP).test(model: legacyEmbed)
        #expect(res.isSuccess == true)
        #expect(res.summary.contains("3 dimensiones"))
    }
}
