import EmpleoCore
import EmpleoPortals
import EmpleoStorage
import Foundation

public struct AIExecutionResult: Sendable {
    public let model: LLMModelConfig
    public let response: LLMCompletionResponse
    public let usedFallbackToLocal: Bool

    public init(model: LLMModelConfig, response: LLMCompletionResponse, usedFallbackToLocal: Bool) {
        self.model = model
        self.response = response
        self.usedFallbackToLocal = usedFallbackToLocal
    }
}

public struct AIOrchestrator: Sendable {
    private let repository: EmpleoRepository
    private let secretStore: SecretStore
    private let httpClient: HTTPClient
    private let budgetTracker: TokenBudgetTracker

    public init(
        repository: EmpleoRepository,
        secretStore: SecretStore,
        httpClient: HTTPClient = URLSessionHTTPClient()
    ) {
        self.repository = repository
        self.secretStore = secretStore
        self.httpClient = httpClient
        self.budgetTracker = TokenBudgetTracker(repository: repository)
    }

    public func execute(
        task: AITaskType,
        systemPrompt: String,
        userPrompt: String
    ) async throws -> AIExecutionResult {
        let models = try await repository.listLLMModels().filter(\.isEnabled)
        let config = try await repository.loadOrchestratorConfig()
        let summary = try await budgetTracker.currentSummary()
        let cloudAllowed = budgetTracker.isCloudAllowed(config: config, summary: summary)

        let (selectedModel, usedFallback) = try await selectModel(
            task: task,
            models: models,
            config: config,
            summary: summary,
            cloudAllowed: cloudAllowed
        )

        let response = try await invokeClient(
            model: selectedModel,
            systemPrompt: systemPrompt,
            userPrompt: userPrompt
        )
        try await budgetTracker.record(model: selectedModel, task: task, response: response)
        return AIExecutionResult(model: selectedModel, response: response, usedFallbackToLocal: usedFallback)
    }

    public func embed(text: String) async throws -> (model: LLMModelConfig, response: EmbeddingResponse) {
        let models = try await repository.listLLMModels().filter(\.isEnabled)
        let config = try await repository.loadOrchestratorConfig()
        let summary = try await budgetTracker.currentSummary()
        let cloudAllowed = budgetTracker.isCloudAllowed(config: config, summary: summary)

        let (selectedModel, _) = try await selectModel(
            task: .embedding,
            models: models,
            config: config,
            summary: summary,
            cloudAllowed: cloudAllowed
        )

        let apiKey: String?
        if let ref = selectedModel.apiKeySecretRef, !ref.isEmpty {
            apiKey = try await secretStore.getSecret(forKey: ref)
        } else {
            apiKey = nil
        }

        let client: EmbeddingClient
        switch selectedModel.provider {
        case .ollama:
            client = OllamaClient(httpClient: httpClient)
        case .openAICompatible:
            client = OpenAICompatibleClient(httpClient: httpClient)
        case .claude, .antigravityGemini, .antigravityCLI, .claudeCLI:
            throw AIError.noEligibleModel(.embedding)
        }

        let response = try await client.embed(model: selectedModel, input: text, apiKey: apiKey)
        try await budgetTracker.recordEmbedding(model: selectedModel, response: response)
        return (selectedModel, response)
    }

    private func selectModel(
        task: AITaskType,
        models: [LLMModelConfig],
        config: OrchestratorConfig,
        summary: TokenUsageSummary,
        cloudAllowed: Bool
    ) async throws -> (LLMModelConfig, Bool) {
        let capable: [LLMModelConfig]
        if task == .embedding {
            capable = models.filter {
                $0.capabilities.contains(.embedding)
                || ($0.provider == .ollama && OllamaClient.isEmbeddingModelName($0.modelIdentifier))
                || $0.id == config.embeddingModelId
            }.sorted { $0.priority < $1.priority }
        } else {
            capable = models.filter {
                $0.capabilities.contains(task)
                && !($0.provider == .ollama && OllamaClient.isEmbeddingModelName($0.modelIdentifier))
            }.sorted { $0.priority < $1.priority }
        }
        let pool: [LLMModelConfig]
        if capable.isEmpty {
            if task == .embedding {
                pool = []
            } else {
                pool = models.filter {
                    (!($0.capabilities == [.embedding]))
                    && !($0.provider == .ollama && OllamaClient.isEmbeddingModelName($0.modelIdentifier))
                }.sorted { $0.priority < $1.priority }
            }
        } else {
            pool = capable
        }

        guard !pool.isEmpty else {
            throw AIError.noEligibleModel(task)
        }

        let localPool = pool.filter(\.isLocal)
        let cloudPool = pool.filter { !$0.isLocal }

        // 1. Explicit role routing (EXTRACTION_MODEL / WRITING_MODEL / INTERVIEW_MODEL / EMBEDDING_MODEL)
        if let explicitId = config.modelId(for: task),
           let assigned = models.first(where: { $0.id == explicitId && $0.isEnabled }) {
            if assigned.isLocal || (!config.localOnlyMode && cloudAllowed) {
                return (assigned, false)
            }
            if let localFallback = localPool.first {
                return (localFallback, true)
            }
            throw AIError.noEligibleModel(task)
        }

        if config.strategy == .llmDelegated,
           let orchId = config.orchestratorModelId,
           let orchModel = models.first(where: { $0.id == orchId }) {
            if let delegated = try? await askOrchestratorModel(
                orchestrator: orchModel,
                task: task,
                candidates: pool,
                summary: summary,
                cloudAllowed: cloudAllowed
            ) {
                if delegated.isLocal || cloudAllowed {
                    return (delegated, false)
                }
            }
        }

        if config.localOnlyMode || ((task == .triage || task == .extraction) && config.preferLocalForTriage && !localPool.isEmpty) {
            if let local = localPool.first {
                return (local, false)
            }
        }

        if cloudAllowed {
            if let best = pool.first {
                return (best, false)
            }
        } else {
            if let localFallback = localPool.first {
                return (localFallback, !cloudPool.isEmpty)
            }
        }

        throw AIError.noEligibleModel(task)
    }

    private func askOrchestratorModel(
        orchestrator: LLMModelConfig,
        task: AITaskType,
        candidates: [LLMModelConfig],
        summary: TokenUsageSummary,
        cloudAllowed: Bool
    ) async throws -> LLMModelConfig? {
        guard orchestrator.isLocal || cloudAllowed else { return nil }
        let candidateList = candidates.map {
            "\($0.id.uuidString): \($0.name) (local=\($0.isLocal), priority=\($0.priority), inUSD=\($0.inputCostPerMillionUSD))"
        }.joined(separator: "\n")

        let sys = "Eres un modelo orquestador que elige el mejor modelo LLM respetando el presupuesto de tokens. Responde SOLO JSON: {\"selectedModelId\":\"UUID\",\"reason\":\"...\"}."
        let usr = """
        Tarea: \(task.rawValue)
        Presupuesto nube permitido: \(cloudAllowed)
        Tokens nube hoy: \(summary.dailyCloudTokens), coste hoy USD: \(summary.dailyCloudCostUSD)
        Modelos candidatos:
        \(candidateList)
        """
        let resp = try await invokeClient(model: orchestrator, systemPrompt: sys, userPrompt: usr)
        try await budgetTracker.record(model: orchestrator, task: .orchestrator, response: resp)

        let jsonStr = LLMCostCalculator.extractJSONObject(from: resp.content)
        guard let data = jsonStr.data(using: .utf8),
              let parsed = try? JSONDecoder().decode(OrchestratorDecisionPayload.self, from: data),
              let uuid = UUID(uuidString: parsed.selectedModelId) else {
            return nil
        }
        return candidates.first(where: { $0.id == uuid })
    }

    private func invokeClient(
        model: LLMModelConfig,
        systemPrompt: String,
        userPrompt: String
    ) async throws -> LLMCompletionResponse {
        let apiKey: String?
        if let ref = model.apiKeySecretRef, !ref.isEmpty {
            apiKey = try await secretStore.getSecret(forKey: ref)
        } else {
            apiKey = nil
        }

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
        return try await client.complete(model: model, systemPrompt: systemPrompt, userPrompt: userPrompt, apiKey: apiKey)
    }
}

private struct OrchestratorDecisionPayload: Decodable {
    let selectedModelId: String
    let reason: String?
}
