import Foundation

public enum LLMProviderType: String, Codable, Sendable, CaseIterable, Identifiable {
    case ollama
    case antigravityCLI
    case claudeCLI
    case claude
    case antigravityGemini
    case openAICompatible

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ollama: return "Ollama (Local)"
        case .antigravityCLI: return "Antigravity CLI (agy)"
        case .claudeCLI: return "Claude CLI (claude)"
        case .claude: return "Claude API (Anthropic)"
        case .antigravityGemini: return "Gemini API (AI Studio)"
        case .openAICompatible: return "OpenAI Compatible API"
        }
    }

    public var isLocalByDefault: Bool {
        self == .ollama
    }

    public var isCLIProvider: Bool {
        self == .antigravityCLI || self == .claudeCLI
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .ollama, .antigravityCLI, .claudeCLI:
            return false
        case .claude, .antigravityGemini, .openAICompatible:
            return true
        }
    }
}

public enum AITaskType: String, Codable, Sendable, CaseIterable, Hashable {
    case triage
    case extraction
    case deepAnalysis
    case cvGeneration
    case coverLetter
    case interviewPrep
    case embedding
    case orchestrator

    public var displayName: String {
        switch self {
        case .triage: return "Triaje rápido"
        case .extraction: return "Extracción estructurada"
        case .deepAnalysis: return "Análisis de viabilidad"
        case .cvGeneration: return "Generación de CV"
        case .coverLetter: return "Carta de presentación"
        case .interviewPrep: return "Preparación de entrevista"
        case .embedding: return "Embeddings semánticos"
        case .orchestrator: return "Orquestador"
        }
    }
}

public enum AIModelRole: String, Codable, Sendable, CaseIterable, Identifiable {
    case extraction
    case writing
    case interview
    case embedding

    public var id: String { rawValue }

    public var envVarName: String {
        switch self {
        case .extraction: return "EXTRACTION_MODEL"
        case .writing: return "WRITING_MODEL"
        case .interview: return "INTERVIEW_MODEL"
        case .embedding: return "EMBEDDING_MODEL"
        }
    }

    public var displayName: String {
        switch self {
        case .extraction: return "Extracción / Triaje"
        case .writing: return "Redacción CV / Carta"
        case .interview: return "Preparación Entrevistas"
        case .embedding: return "Embeddings Semánticos"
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
    public var extractionModelId: UUID?
    public var writingModelId: UUID?
    public var interviewModelId: UUID?
    public var embeddingModelId: UUID?
    public var preferLocalForTriage: Bool
    public var localOnlyMode: Bool
    public var dailyCloudTokenLimit: Int
    public var monthlyCloudTokenLimit: Int
    public var dailyCloudBudgetUSD: Double
    public var monthlyCloudBudgetUSD: Double

    public init(
        strategy: OrchestratorStrategy = .costAwareAuto,
        orchestratorModelId: UUID? = nil,
        extractionModelId: UUID? = nil,
        writingModelId: UUID? = nil,
        interviewModelId: UUID? = nil,
        embeddingModelId: UUID? = nil,
        preferLocalForTriage: Bool = true,
        localOnlyMode: Bool = false,
        dailyCloudTokenLimit: Int = 150_000,
        monthlyCloudTokenLimit: Int = 2_000_000,
        dailyCloudBudgetUSD: Double = 2.0,
        monthlyCloudBudgetUSD: Double = 25.0
    ) {
        self.strategy = strategy
        self.orchestratorModelId = orchestratorModelId
        self.extractionModelId = extractionModelId
        self.writingModelId = writingModelId
        self.interviewModelId = interviewModelId
        self.embeddingModelId = embeddingModelId
        self.preferLocalForTriage = preferLocalForTriage
        self.localOnlyMode = localOnlyMode
        self.dailyCloudTokenLimit = dailyCloudTokenLimit
        self.monthlyCloudTokenLimit = monthlyCloudTokenLimit
        self.dailyCloudBudgetUSD = dailyCloudBudgetUSD
        self.monthlyCloudBudgetUSD = monthlyCloudBudgetUSD
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.strategy = try c.decodeIfPresent(OrchestratorStrategy.self, forKey: .strategy) ?? .costAwareAuto
        self.orchestratorModelId = try c.decodeIfPresent(UUID.self, forKey: .orchestratorModelId)
        self.extractionModelId = try c.decodeIfPresent(UUID.self, forKey: .extractionModelId)
        self.writingModelId = try c.decodeIfPresent(UUID.self, forKey: .writingModelId)
        self.interviewModelId = try c.decodeIfPresent(UUID.self, forKey: .interviewModelId)
        self.embeddingModelId = try c.decodeIfPresent(UUID.self, forKey: .embeddingModelId)
        self.preferLocalForTriage = try c.decodeIfPresent(Bool.self, forKey: .preferLocalForTriage) ?? true
        self.localOnlyMode = try c.decodeIfPresent(Bool.self, forKey: .localOnlyMode) ?? false
        self.dailyCloudTokenLimit = try c.decodeIfPresent(Int.self, forKey: .dailyCloudTokenLimit) ?? 150_000
        self.monthlyCloudTokenLimit = try c.decodeIfPresent(Int.self, forKey: .monthlyCloudTokenLimit) ?? 2_000_000
        self.dailyCloudBudgetUSD = try c.decodeIfPresent(Double.self, forKey: .dailyCloudBudgetUSD) ?? 2.0
        self.monthlyCloudBudgetUSD = try c.decodeIfPresent(Double.self, forKey: .monthlyCloudBudgetUSD) ?? 25.0
    }

    public func modelId(for task: AITaskType) -> UUID? {
        switch task {
        case .triage, .extraction:
            return extractionModelId
        case .cvGeneration, .coverLetter:
            return writingModelId
        case .interviewPrep:
            return interviewModelId
        case .embedding:
            return embeddingModelId
        case .deepAnalysis:
            return extractionModelId ?? writingModelId
        case .orchestrator:
            return orchestratorModelId
        }
    }
}

public struct ModelTestResult: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID { modelId }
    public var modelId: UUID
    public var modelName: String
    public var provider: LLMProviderType
    public var isSuccess: Bool
    public var latencyMs: Int
    public var summary: String
    public var errorMessage: String?
    public var testedAt: Date

    public init(
        modelId: UUID,
        modelName: String,
        provider: LLMProviderType,
        isSuccess: Bool,
        latencyMs: Int,
        summary: String,
        errorMessage: String? = nil,
        testedAt: Date = Date()
    ) {
        self.modelId = modelId
        self.modelName = modelName
        self.provider = provider
        self.isSuccess = isSuccess
        self.latencyMs = latencyMs
        self.summary = summary
        self.errorMessage = errorMessage
        self.testedAt = testedAt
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
