import EmpleoCore
import EmpleoStorage
import Foundation

public struct TokenBudgetTracker: Sendable {
    private let repository: EmpleoRepository

    public init(repository: EmpleoRepository) {
        self.repository = repository
    }

    public func currentSummary() async throws -> TokenUsageSummary {
        try await repository.tokenUsageSummary()
    }

    public func isCloudAllowed(config: OrchestratorConfig, summary: TokenUsageSummary) -> Bool {
        if config.localOnlyMode { return false }
        if summary.dailyCloudTokens >= config.dailyCloudTokenLimit { return false }
        if summary.monthlyCloudTokens >= config.monthlyCloudTokenLimit { return false }
        if summary.dailyCloudCostUSD >= config.dailyCloudBudgetUSD { return false }
        if summary.monthlyCloudCostUSD >= config.monthlyCloudBudgetUSD { return false }
        return true
    }

    public func record(
        model: LLMModelConfig,
        task: AITaskType,
        response: LLMCompletionResponse
    ) async throws {
        let record = TokenUsageRecord(
            modelId: model.id,
            modelName: model.name,
            provider: model.provider,
            taskType: task,
            inputTokens: response.inputTokens,
            outputTokens: response.outputTokens,
            estimatedCostUSD: response.estimatedCostUSD,
            isLocal: model.isLocal
        )
        try await repository.recordTokenUsage(record)
    }

    public func recordEmbedding(
        model: LLMModelConfig,
        response: EmbeddingResponse
    ) async throws {
        let record = TokenUsageRecord(
            modelId: model.id,
            modelName: model.name,
            provider: model.provider,
            taskType: .embedding,
            inputTokens: response.inputTokens,
            outputTokens: 0,
            estimatedCostUSD: response.estimatedCostUSD,
            isLocal: model.isLocal
        )
        try await repository.recordTokenUsage(record)
    }
}
