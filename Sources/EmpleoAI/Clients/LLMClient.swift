import EmpleoCore
import Foundation

public struct LLMCompletionResponse: Sendable, Equatable {
    public let content: String
    public let inputTokens: Int
    public let outputTokens: Int
    public let estimatedCostUSD: Double

    public init(content: String, inputTokens: Int, outputTokens: Int, estimatedCostUSD: Double) {
        self.content = content
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.estimatedCostUSD = estimatedCostUSD
    }
}

public struct EmbeddingResponse: Sendable, Equatable {
    public let vector: [Double]
    public let inputTokens: Int
    public let estimatedCostUSD: Double

    public init(vector: [Double], inputTokens: Int, estimatedCostUSD: Double) {
        self.vector = vector
        self.inputTokens = inputTokens
        self.estimatedCostUSD = estimatedCostUSD
    }
}

public enum AIError: Error, LocalizedError, Sendable {
    case noEligibleModel(AITaskType)
    case missingAPIKey(modelName: String)
    case invalidEndpoint(String)
    case httpError(statusCode: Int, body: String)
    case invalidResponse(String)
    case cliBinaryNotFound(tool: String, searchedPaths: [String])
    case cliExecutionFailed(tool: String, exitCode: Int32, stderr: String)

    public var errorDescription: String? {
        switch self {
        case .noEligibleModel(let task):
            return "No hay ningún modelo IA disponible/habilitado para la tarea '\(task.displayName)'."
        case .missingAPIKey(let name):
            return "Falta la API Key en Keychain para el modelo '\(name)'."
        case .invalidEndpoint(let url):
            return "Endpoint inválido: \(url)"
        case .httpError(let code, let body):
            return "Error HTTP \(code) del proveedor IA: \(body.prefix(200))"
        case .invalidResponse(let msg):
            return "Respuesta inválida del modelo IA: \(msg)"
        case .cliBinaryNotFound(let tool, let searchedPaths):
            return "No se encontró el binario CLI '\(tool)' en: \(searchedPaths.joined(separator: ", "))"
        case .cliExecutionFailed(let tool, let exitCode, let stderr):
            return "El CLI '\(tool)' falló (código \(exitCode)): \(stderr.prefix(220))"
        }
    }
}

public protocol LLMClient: Sendable {
    func complete(
        model: LLMModelConfig,
        systemPrompt: String,
        userPrompt: String,
        apiKey: String?
    ) async throws -> LLMCompletionResponse
}

public protocol EmbeddingClient: Sendable {
    func embed(
        model: LLMModelConfig,
        input: String,
        apiKey: String?
    ) async throws -> EmbeddingResponse
}

public enum LLMCostCalculator {
    public static func estimatedCostUSD(
        model: LLMModelConfig,
        inputTokens: Int,
        outputTokens: Int
    ) -> Double {
        if model.isLocal { return 0 }
        let inputCost = (Double(inputTokens) / 1_000_000.0) * model.inputCostPerMillionUSD
        let outputCost = (Double(outputTokens) / 1_000_000.0) * model.outputCostPerMillionUSD
        return inputCost + outputCost
    }

    public static func extractJSONObject(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("```") {
            let lines = trimmed.components(separatedBy: .newlines)
            let inner = lines.dropFirst().drop(while: { _ in false }).filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
            let joined = inner.joined(separator: "\n")
            if let start = joined.firstIndex(of: "{"), let end = joined.lastIndex(of: "}") {
                return String(joined[start...end])
            }
        }
        if let start = trimmed.firstIndex(of: "{"), let end = trimmed.lastIndex(of: "}") {
            return String(trimmed[start...end])
        }
        return trimmed
    }
}
