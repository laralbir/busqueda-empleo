import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoAI

@Suite("Local CLI Providers (agy / claude) Tests")
struct LocalCLIClientTests {
    private func makeStubScript(body: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("CLIStubs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let scriptURL = dir.appendingPathComponent("mock-cli.sh")
        try body.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        return scriptURL
    }

    @Test("Parses tabular output of agy models cleanly")
    func parsesAgyModelsOutput() {
        let sample = """
        Fetching available models...
        gemini-4-neon-high\tGemini 4 Neon (High)
        gemini-4-carbon-medium\tGemini 4 Carbon (Medium)
        claude-sonnet-5-5-medium\tClaude Sonnet 5.5 (Medium)
        """
        let models = LocalCLIClient.parseAntigravityModelsOutput(sample)
        #expect(models.count == 3)
        #expect(models[0].modelId == "gemini-4-neon-high")
        #expect(models[0].displayName == "Gemini 4 Neon (High)")
        #expect(models[2].modelId == "claude-sonnet-5-5-medium")
    }

    @Test("Executes Antigravity CLI stub without API key using non-interactive flags")
    func executesAntigravityCLIStub() async throws {
        let argsLog = FileManager.default.temporaryDirectory.appendingPathComponent("agy-args-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: argsLog) }

        let script = try makeStubScript(body: """
        #!/bin/sh
        printf '%s\\n' "$@" > "\(argsLog.path)"
        echo "OK_FROM_AGY_CLI"
        """)
        defer { try? FileManager.default.removeItem(at: script.deletingLastPathComponent()) }

        let model = LLMModelConfig(
            name: "Antigravity CLI",
            provider: .antigravityCLI,
            modelIdentifier: "gemini-4-carbon-medium",
            endpointURL: script.path,
            isLocal: false,
            apiKeySecretRef: nil
        )
        #expect(model.provider.requiresAPIKey == false)

        let response = try await LocalCLIClient().complete(
            model: model,
            systemPrompt: "Responde OK",
            userPrompt: "Hola",
            apiKey: nil
        )
        #expect(response.content == "OK_FROM_AGY_CLI")
        #expect(response.estimatedCostUSD == 0)

        let captured = try String(contentsOf: argsLog, encoding: .utf8)
        #expect(captured.contains("-p"))
        #expect(captured.contains("--output-format"))
        #expect(captured.contains("--disable-slash-commands"))
        #expect(captured.contains("--sandbox"))
        #expect(captured.contains("gemini-4-carbon-medium"))
    }

    @Test("Executes Claude CLI stub via AIOrchestrator without API key and captures system prompt")
    func executesClaudeCLIViaOrchestrator() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("CLIOrch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let argsLog = dir.appendingPathComponent("claude-args.txt")
        let script = try makeStubScript(body: """
        #!/bin/sh
        printf '%s\\n' "$@" > "\(argsLog.path)"
        echo "Respuesta desde Claude CLI"
        """)
        defer { try? FileManager.default.removeItem(at: script.deletingLastPathComponent()) }

        let repo = try await EmpleoRepository(databaseURL: dir.appendingPathComponent("test.sqlite"))
        let cliModel = LLMModelConfig(
            name: "Claude CLI Sonnet",
            provider: .claudeCLI,
            modelIdentifier: "sonnet",
            endpointURL: script.path,
            isLocal: false,
            capabilities: [.coverLetter]
        )
        try await repo.saveLLMModels([cliModel])
        try await repo.saveOrchestratorConfig(OrchestratorConfig(writingModelId: cliModel.id))

        let orchestrator = AIOrchestrator(repository: repo, secretStore: InMemorySecretStore())
        let res = try await orchestrator.execute(task: .coverLetter, systemPrompt: "Sistema X", userPrompt: "Carta Y")
        #expect(res.model.id == cliModel.id)
        #expect(res.response.content == "Respuesta desde Claude CLI")

        let captured = try String(contentsOf: argsLog, encoding: .utf8)
        #expect(captured.contains("--no-session-persistence"))
        #expect(captured.contains("--system-prompt"))
        #expect(captured.contains("Sistema X"))
        #expect(captured.contains("sonnet"))
    }

    @Test("Reports cliExecutionFailed when stub exits non-zero")
    func cliFailureSurfacesError() async throws {
        let script = try makeStubScript(body: """
        #!/bin/sh
        echo "No auth session" >&2
        exit 2
        """)
        defer { try? FileManager.default.removeItem(at: script.deletingLastPathComponent()) }

        let model = LLMModelConfig(
            name: "Broken CLI",
            provider: .antigravityCLI,
            modelIdentifier: "default",
            endpointURL: script.path,
            isLocal: false
        )

        await #expect(throws: AIError.self) {
            _ = try await LocalCLIClient().complete(model: model, systemPrompt: "s", userPrompt: "u", apiKey: nil)
        }
    }
}
