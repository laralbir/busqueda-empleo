import Foundation

public enum LLMProviderType: String, Codable, Sendable, CaseIterable, Identifiable {
    case ollama
    case claude
    case antigravityGemini
    case openAICompatible

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ollama: return "Ollama (Local)"
        case .claude: return "Claude (Anthropic)"
        case .antigravityGemini: return "Antigravity / Gemini"
        case .openAICompatible: return "OpenAI Compatible"
        }
    }

    public var isLocalByDefault: Bool {
        self == .ollama
    }
}

public enum AITaskType: String, Codable, Sendable, CaseIterable, Hashable {
    case triage
    case deepAnalysis
    case cvGeneration
    case coverLetter
    case orchestrator

    public var displayName: String {
        switch self {
        case .triage: return "Triaje rápido"
        case .deepAnalysis: return "Análisis de viabilidad"
        case .cvGeneration: return "Generación de CV"
        case .coverLetter: return "Carta de presentación"
        case .orchestrator: return "Orquestador"
        }
    }
}

public struct LLMModelConfig: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var provider: LLMProviderType
    public var modelIdentifier: String
    public var endpointURL: String
    public var isLocal: Bool
    public var isEnabled: Bool
    public var priority: Int
    public var capabilities: Set<AITaskType>
    public var inputCostPerMillionUSD: Double
    public var outputCostPerMillionUSD: Double
    public var maxContextTokens: Int
    public var apiKeySecretRef: String?

    public init(
        id: UUID = UUID(),
        name: String,
        provider: LLMProviderType,
        modelIdentifier: String,
        endpointURL: String,
        isLocal: Bool,
        isEnabled: Bool = true,
        priority: Int = 100,
        capabilities: Set<AITaskType> = [.triage, .deepAnalysis, .cvGeneration, .coverLetter],
        inputCostPerMillionUSD: Double = 0,
        outputCostPerMillionUSD: Double = 0,
        maxContextTokens: Int = 32768,
        apiKeySecretRef: String? = nil
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.modelIdentifier = modelIdentifier
        self.endpointURL = endpointURL
        self.isLocal = isLocal
        self.isEnabled = isEnabled
        self.priority = priority
        self.capabilities = capabilities
        self.inputCostPerMillionUSD = inputCostPerMillionUSD
        self.outputCostPerMillionUSD = outputCostPerMillionUSD
        self.maxContextTokens = maxContextTokens
        self.apiKeySecretRef = apiKeySecretRef
    }
}

public enum OrchestratorStrategy: String, Codable, Sendable, CaseIterable {
    case costAwareAuto
    case llmDelegated
}

public struct OrchestratorConfig: Codable, Sendable, Equatable {
    public var strategy: OrchestratorStrategy
    public var orchestratorModelId: UUID?
    public var preferLocalForTriage: Bool
    public var localOnlyMode: Bool
    public var dailyCloudTokenLimit: Int
    public var monthlyCloudTokenLimit: Int
    public var dailyCloudBudgetUSD: Double
    public var monthlyCloudBudgetUSD: Double

    public init(
        strategy: OrchestratorStrategy = .costAwareAuto,
        orchestratorModelId: UUID? = nil,
        preferLocalForTriage: Bool = true,
        localOnlyMode: Bool = false,
        dailyCloudTokenLimit: Int = 150_000,
        monthlyCloudTokenLimit: Int = 2_000_000,
        dailyCloudBudgetUSD: Double = 2.0,
        monthlyCloudBudgetUSD: Double = 25.0
    ) {
        self.strategy = strategy
        self.orchestratorModelId = orchestratorModelId
        self.preferLocalForTriage = preferLocalForTriage
        self.localOnlyMode = localOnlyMode
        self.dailyCloudTokenLimit = dailyCloudTokenLimit
        self.monthlyCloudTokenLimit = monthlyCloudTokenLimit
        self.dailyCloudBudgetUSD = dailyCloudBudgetUSD
        self.monthlyCloudBudgetUSD = monthlyCloudBudgetUSD
    }
}

public struct TokenUsageRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var modelId: UUID
    public var modelName: String
    public var provider: LLMProviderType
    public var taskType: AITaskType
    public var inputTokens: Int
    public var outputTokens: Int
    public var estimatedCostUSD: Double
    public var isLocal: Bool
    public var timestamp: Date

    public var totalTokens: Int { inputTokens + outputTokens }

    public init(
        id: UUID = UUID(),
        modelId: UUID,
        modelName: String,
        provider: LLMProviderType,
        taskType: AITaskType,
        inputTokens: Int,
        outputTokens: Int,
        estimatedCostUSD: Double,
        isLocal: Bool,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.modelId = modelId
        self.modelName = modelName
        self.provider = provider
        self.taskType = taskType
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.estimatedCostUSD = estimatedCostUSD
        self.isLocal = isLocal
        self.timestamp = timestamp
    }
}

public struct TokenUsageSummary: Codable, Sendable, Equatable {
    public var dailyCloudTokens: Int
    public var monthlyCloudTokens: Int
    public var dailyCloudCostUSD: Double
    public var monthlyCloudCostUSD: Double
    public var totalLocalTokens: Int

    public init(
        dailyCloudTokens: Int = 0,
        monthlyCloudTokens: Int = 0,
        dailyCloudCostUSD: Double = 0,
        monthlyCloudCostUSD: Double = 0,
        totalLocalTokens: Int = 0
    ) {
        self.dailyCloudTokens = dailyCloudTokens
        self.monthlyCloudTokens = monthlyCloudTokens
        self.dailyCloudCostUSD = dailyCloudCostUSD
        self.monthlyCloudCostUSD = monthlyCloudCostUSD
        self.totalLocalTokens = totalLocalTokens
    }
}
