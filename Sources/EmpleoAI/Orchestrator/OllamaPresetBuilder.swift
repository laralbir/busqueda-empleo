import EmpleoCore
import Foundation

public struct OllamaMultiRolePresetResult: Sendable {
    public let models: [LLMModelConfig]
    public let orchestratorConfig: OrchestratorConfig
    public let roleSummary: [AIModelRole: String]

    public init(
        models: [LLMModelConfig],
        orchestratorConfig: OrchestratorConfig,
        roleSummary: [AIModelRole: String]
    ) {
        self.models = models
        self.orchestratorConfig = orchestratorConfig
        self.roleSummary = roleSummary
    }
}

public enum OllamaPresetBuilder {
    public static let defaultGenerativeModel = "qwen3:8b"
    public static let defaultEmbeddingModel = "bge-m3"

    public static func applyPreset(
        existingModels: [LLMModelConfig],
        existingConfig: OrchestratorConfig,
        endpoint: String = "http://localhost:11434",
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> OllamaMultiRolePresetResult {
        let resolvedExtraction = nonEmptyEnv(environment[AIModelRole.extraction.envVarName]) ?? defaultGenerativeModel
        let resolvedWriting = nonEmptyEnv(environment[AIModelRole.writing.envVarName]) ?? defaultGenerativeModel
        let resolvedInterview = nonEmptyEnv(environment[AIModelRole.interview.envVarName]) ?? defaultGenerativeModel
        let resolvedEmbedding = nonEmptyEnv(environment[AIModelRole.embedding.envVarName]) ?? defaultEmbeddingModel

        var updatedModels = existingModels

        func normalizeTag(_ raw: String) -> String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return trimmed.hasSuffix(":latest") ? String(trimmed.dropLast(":latest".count)) : trimmed
        }

        func ensureOllamaModel(
            identifier: String,
            capabilities: Set<AITaskType>,
            priority: Int,
            replaceCapabilities: Bool = false
        ) -> UUID {
            let targetNorm = normalizeTag(identifier)
            if let idx = updatedModels.firstIndex(where: {
                $0.provider == .ollama && normalizeTag($0.modelIdentifier) == targetNorm
            }) {
                updatedModels[idx].isEnabled = true
                if replaceCapabilities {
                    updatedModels[idx].capabilities = capabilities
                    updatedModels[idx].priority = min(updatedModels[idx].priority, priority)
                } else {
                    updatedModels[idx].capabilities.formUnion(capabilities)
                }
                return updatedModels[idx].id
            }
            let newModel = LLMModelConfig(
                name: "Ollama \(identifier)",
                provider: .ollama,
                modelIdentifier: identifier,
                endpointURL: endpoint,
                isLocal: true,
                isEnabled: true,
                priority: priority,
                capabilities: capabilities
            )
            updatedModels.append(newModel)
            return newModel.id
        }

        let extractionCaps: Set<AITaskType> = [.triage, .extraction, .deepAnalysis, .orchestrator]
        let writingCaps: Set<AITaskType> = [.cvGeneration, .coverLetter, .deepAnalysis]
        let interviewCaps: Set<AITaskType> = [.interviewPrep]

        var config = existingConfig
        config.extractionModelId = ensureOllamaModel(identifier: resolvedExtraction, capabilities: extractionCaps, priority: 10)
        config.writingModelId = ensureOllamaModel(identifier: resolvedWriting, capabilities: writingCaps, priority: 12)
        config.interviewModelId = ensureOllamaModel(identifier: resolvedInterview, capabilities: interviewCaps, priority: 14)
        config.embeddingModelId = ensureOllamaModel(identifier: resolvedEmbedding, capabilities: [.embedding], priority: 5, replaceCapabilities: true)
        config.orchestratorModelId = config.orchestratorModelId ?? config.extractionModelId

        let summary: [AIModelRole: String] = [
            .extraction: resolvedExtraction,
            .writing: resolvedWriting,
            .interview: resolvedInterview,
            .embedding: resolvedEmbedding
        ]

        return OllamaMultiRolePresetResult(
            models: updatedModels,
            orchestratorConfig: config,
            roleSummary: summary
        )
    }

    private static func nonEmptyEnv(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
