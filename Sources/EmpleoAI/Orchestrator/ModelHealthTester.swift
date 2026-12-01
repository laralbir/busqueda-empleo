import EmpleoCore
import EmpleoPortals
import EmpleoStorage
import Foundation

public struct ModelHealthTester: Sendable {
    private let secretStore: SecretStore
    private let httpClient: HTTPClient

    public init(secretStore: SecretStore, httpClient: HTTPClient = URLSessionHTTPClient()) {
        self.secretStore = secretStore
        self.httpClient = httpClient
    }

    public func test(model: LLMModelConfig) async -> ModelTestResult {
        let start = Date()
        func elapsedMs() -> Int {
            max(1, Int((Date().timeIntervalSince(start) * 1000.0).rounded()))
        }

        do {
            let apiKey: String?
            if let ref = model.apiKeySecretRef, !ref.isEmpty {
                apiKey = try await secretStore.getSecret(forKey: ref)
            } else {
                apiKey = nil
            }

            if model.requiresAPIKey && (apiKey == nil || apiKey?.isEmpty == true) {
                throw AIError.missingAPIKey(modelName: model.name)
            }

            if isEmbeddingOnlyModel(model) {
                let vectorResponse = try await runEmbeddingTest(model: model, apiKey: apiKey)
                return ModelTestResult(
                    modelId: model.id,
                    modelName: model.name,
                    provider: model.provider,
                    isSuccess: true,
                    latencyMs: elapsedMs(),
                    summary: "OK · Embedding \(vectorResponse.vector.count) dimensiones (\(vectorResponse.inputTokens) tokens)"
                )
            } else {
                let response = try await runCompletionTest(model: model, apiKey: apiKey)
                let cleaned = response.content
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let preview = cleaned.count > 60 ? "\(cleaned.prefix(60))…" : cleaned
                return ModelTestResult(
                    modelId: model.id,
                    modelName: model.name,
                    provider: model.provider,
                    isSuccess: true,
                    latencyMs: elapsedMs(),
                    summary: "OK · \"\(preview)\" (\(response.outputTokens) tok)"
                )
            }
        } catch {
            return ModelTestResult(
                modelId: model.id,
                modelName: model.name,
                provider: model.provider,
                isSuccess: false,
                latencyMs: elapsedMs(),
                summary: "Error de conexión o ejecución",
                errorMessage: error.localizedDescription
            )
        }
    }

    public func testAll(models: [LLMModelConfig], onlyEnabled: Bool = false) async -> [ModelTestResult] {
        let targetModels = onlyEnabled ? models.filter(\.isEnabled) : models
        var results: [ModelTestResult] = []
        results.reserveCapacity(targetModels.count)
        // Run sequentially to avoid loading multiple large local Ollama models concurrently
        for model in targetModels {
            let res = await test(model: model)
            results.append(res)
        }
        return results
    }

    private func isEmbeddingOnlyModel(_ model: LLMModelConfig) -> Bool {
        if model.capabilities == [.embedding] {
            return true
        }
        return model.capabilities.contains(.embedding)
            && OllamaClient.isEmbeddingModelName(model.modelIdentifier)
    }

    private func runEmbeddingTest(model: LLMModelConfig, apiKey: String?) async throws -> EmbeddingResponse {
        let client: EmbeddingClient
        switch model.provider {
        case .ollama:
            client = OllamaClient(httpClient: httpClient)
        case .openAICompatible:
            client = OpenAICompatibleClient(httpClient: httpClient)
        case .claude, .antigravityGemini, .antigravityCLI, .claudeCLI:
            throw AIError.noEligibleModel(.embedding)
        }
        return try await client.embed(
            model: model,
            input: "Ingeniero de software Swift macOS backend",
            apiKey: apiKey
        )
    }

    private func runCompletionTest(model: LLMModelConfig, apiKey: String?) async throws -> LLMCompletionResponse {
        let client: LLMClient
        switch model.provider {
        case .ollama:
            client = OllamaClient(httpClient: httpClient)
        case .antigravityCLI, .claudeCLI:
            client = LocalCLIClient()
        case .claude:
            client = ClaudeClient(httpClient: httpClient)
        case .antigravityGemini:
            client = AntigravityGeminiClient(httpClient: httpClient)
        case .openAICompatible:
            client = OpenAICompatibleClient(httpClient: httpClient)
        }
        return try await client.complete(
            model: model,
            systemPrompt: "Responde únicamente con la palabra OK.",
            userPrompt: "Test de conexión. Responde OK.",
            apiKey: apiKey
        )
    }
}

private extension LLMModelConfig {
    var requiresAPIKey: Bool {
        !isLocal && provider.requiresAPIKey
    }
}
