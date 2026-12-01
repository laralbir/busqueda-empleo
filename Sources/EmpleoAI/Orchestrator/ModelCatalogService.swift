import EmpleoCore
import EmpleoPortals
import Foundation

public struct AvailableModelOption: Sendable, Equatable, Identifiable {
    public var id: String { modelId }
    public let modelId: String
    public let displayName: String
    public let isEmbedding: Bool

    public init(modelId: String, displayName: String? = nil, isEmbedding: Bool = false) {
        self.modelId = modelId
        self.displayName = displayName ?? modelId
        self.isEmbedding = isEmbedding
    }
}

public struct ModelCatalogService: Sendable {
    private let httpClient: HTTPClient

    public init(httpClient: HTTPClient = URLSessionHTTPClient()) {
        self.httpClient = httpClient
    }

    public static func curatedPresets(for provider: LLMProviderType) -> [AvailableModelOption] {
        switch provider {
        case .ollama:
            return [
                AvailableModelOption(modelId: "qwen3:8b", displayName: "Qwen 3 8B (Extracción / Redacción / Entrevistas)"),
                AvailableModelOption(modelId: "bge-m3", displayName: "BGE-M3 (Embeddings ES/EN)", isEmbedding: true),
                AvailableModelOption(modelId: "gemma3:12b", displayName: "Gemma 3 12B (Redacción Español)"),
                AvailableModelOption(modelId: "qwen2.5-coder:14b", displayName: "Qwen 2.5 Coder 14B (Análisis técnico)"),
                AvailableModelOption(modelId: "qwen3:4b", displayName: "Qwen 3 4B (Ultraligero)"),
                AvailableModelOption(modelId: "nomic-embed-text", displayName: "Nomic Embed Text (Embeddings)", isEmbedding: true)
            ]
        case .antigravityCLI:
            return [
                AvailableModelOption(modelId: "default", displayName: "Antigravity CLI (Modelo por defecto)"),
                AvailableModelOption(modelId: "gemini-4-neon-medium", displayName: "Gemini 4 Neon (Medium)"),
                AvailableModelOption(modelId: "gemini-4-carbon-medium", displayName: "Gemini 4 Carbon (Medium)"),
                AvailableModelOption(modelId: "claude-sonnet-5-5-medium", displayName: "Claude Sonnet 5.5 (Medium)"),
                AvailableModelOption(modelId: "claude-opus-5-5-medium", displayName: "Claude Opus 5.5 (Medium)")
            ]
        case .claudeCLI:
            return [
                AvailableModelOption(modelId: "sonnet", displayName: "Claude CLI · Sonnet (Recomendado)"),
                AvailableModelOption(modelId: "opus", displayName: "Claude CLI · Opus"),
                AvailableModelOption(modelId: "haiku", displayName: "Claude CLI · Haiku (Rápido)")
            ]
        case .antigravityGemini:
            return [
                AvailableModelOption(modelId: "gemini-3.1-pro-preview", displayName: "Gemini 3.1 Pro Preview"),
                AvailableModelOption(modelId: "gemini-2.5-flash", displayName: "Gemini 2.5 Flash"),
                AvailableModelOption(modelId: "gemini-2.5-flash-lite", displayName: "Gemini 2.5 Flash Lite"),
                AvailableModelOption(modelId: "gemini-3-flash-preview", displayName: "Gemini 3 Flash Preview")
            ]
        case .claude:
            return [
                AvailableModelOption(modelId: "claude-sonnet-4-5", displayName: "Claude Sonnet 4.5"),
                AvailableModelOption(modelId: "claude-opus-4-1", displayName: "Claude Opus 4.1"),
                AvailableModelOption(modelId: "claude-haiku-4-5", displayName: "Claude Haiku 4.5")
            ]
        case .openAICompatible:
            return [
                AvailableModelOption(modelId: "gpt-4o-mini", displayName: "GPT-4o mini"),
                AvailableModelOption(modelId: "gpt-4.1", displayName: "GPT-4.1"),
                AvailableModelOption(modelId: "gpt-4.1-mini", displayName: "GPT-4.1 mini"),
                AvailableModelOption(modelId: "text-embedding-3-small", displayName: "text-embedding-3-small (Embeddings)", isEmbedding: true)
            ]
        }
    }

    public func fetchLiveModels(
        provider: LLMProviderType,
        endpointURL: String,
        apiKey: String?
    ) async throws -> [AvailableModelOption] {
        switch provider {
        case .ollama:
            let base = endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let target = base.isEmpty ? "http://localhost:11434" : base
            let names = try await OllamaClient(httpClient: httpClient).discoverModels(baseURL: target)
            return names.map { name in
                AvailableModelOption(
                    modelId: name,
                    displayName: OllamaClient.isEmbeddingModelName(name) ? "\(name) (Embeddings)" : name,
                    isEmbedding: OllamaClient.isEmbeddingModelName(name)
                )
            }

        case .antigravityCLI:
            let binaryPath = LocalCLIClient.resolveExecutablePath(for: .antigravityCLI, configuredPath: endpointURL)
                ?? "\(NSHomeDirectory())/.gemini/bin/agy"
            let discovered = try await LocalCLIClient.discoverAntigravityModels(binaryPath: binaryPath)
            var options = [AvailableModelOption(modelId: "default", displayName: "Antigravity CLI (Por defecto)")]
            for item in discovered where !options.contains(where: { $0.modelId == item.modelId }) {
                options.append(AvailableModelOption(modelId: item.modelId, displayName: item.displayName))
            }
            return options

        case .claudeCLI:
            return Self.curatedPresets(for: .claudeCLI)

        case .antigravityGemini:
            guard let apiKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !apiKey.isEmpty else {
                throw AIError.missingAPIKey(modelName: "Gemini API")
            }
            let base = endpointURL.isEmpty ? "https://generativelanguage.googleapis.com/v1beta" : endpointURL
            var cleanBase = base.hasSuffix("/") ? String(base.dropLast()) : base
            if let range = cleanBase.range(of: "/models/") {
                cleanBase = String(cleanBase[..<range.lowerBound])
            }
            guard let url = URL(string: "\(cleanBase)/models?key=\(apiKey)") else {
                throw AIError.invalidEndpoint(cleanBase)
            }
            let response = try await httpClient.send(HTTPRequest(url: url, headers: ["Accept": "application/json"]))
            guard (200..<300).contains(response.statusCode) else {
                throw AIError.httpError(statusCode: response.statusCode, body: String(data: response.body, encoding: .utf8) ?? "")
            }
            let decoded = try JSONDecoder().decode(GeminiModelsListResponse.self, from: response.body)
            let filtered = decoded.models.compactMap { entry -> AvailableModelOption? in
                let methods = entry.supportedGenerationMethods ?? []
                guard methods.isEmpty || methods.contains("generateContent") else { return nil }
                let id = entry.name.hasPrefix("models/") ? String(entry.name.dropFirst("models/".count)) : entry.name
                let label = entry.displayName.flatMap { $0.isEmpty ? nil : "\($0) (\(id))" } ?? id
                return AvailableModelOption(modelId: id, displayName: label)
            }
            return filtered.isEmpty ? Self.curatedPresets(for: .antigravityGemini) : filtered

        case .claude:
            guard let apiKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !apiKey.isEmpty else {
                throw AIError.missingAPIKey(modelName: "Claude API")
            }
            guard let url = URL(string: "https://api.anthropic.com/v1/models") else {
                throw AIError.invalidEndpoint("https://api.anthropic.com/v1/models")
            }
            let response = try await httpClient.send(HTTPRequest(
                url: url,
                headers: [
                    "x-api-key": apiKey,
                    "anthropic-version": "2023-06-01",
                    "Accept": "application/json"
                ]
            ))
            guard (200..<300).contains(response.statusCode) else {
                throw AIError.httpError(statusCode: response.statusCode, body: String(data: response.body, encoding: .utf8) ?? "")
            }
            let decoded = try JSONDecoder().decode(OpenAIOrAnthropicModelsListResponse.self, from: response.body)
            let list = decoded.data.map { item in
                let label = item.displayName.flatMap { $0.isEmpty ? nil : "\($0) (\(item.id))" } ?? item.id
                return AvailableModelOption(modelId: item.id, displayName: label)
            }
            return list.isEmpty ? Self.curatedPresets(for: .claude) : list

        case .openAICompatible:
            let modelsEndpoint = resolveOpenAIModelsEndpoint(from: endpointURL)
            guard let url = URL(string: modelsEndpoint) else {
                throw AIError.invalidEndpoint(modelsEndpoint)
            }
            var headers = ["Accept": "application/json"]
            if let apiKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !apiKey.isEmpty {
                headers["Authorization"] = "Bearer \(apiKey)"
            }
            let response = try await httpClient.send(HTTPRequest(url: url, headers: headers))
            guard (200..<300).contains(response.statusCode) else {
                throw AIError.httpError(statusCode: response.statusCode, body: String(data: response.body, encoding: .utf8) ?? "")
            }
            let decoded = try JSONDecoder().decode(OpenAIOrAnthropicModelsListResponse.self, from: response.body)
            let list = decoded.data.map { item in
                let isEmbed = OllamaClient.isEmbeddingModelName(item.id)
                return AvailableModelOption(modelId: item.id, displayName: item.id, isEmbedding: isEmbed)
            }
            return list.isEmpty ? Self.curatedPresets(for: .openAICompatible) : list
        }
    }

    private func resolveOpenAIModelsEndpoint(from endpointURL: String) -> String {
        let base = endpointURL.isEmpty ? "https://api.openai.com/v1/chat/completions" : endpointURL
        if base.contains("/chat/completions") {
            return base.replacingOccurrences(of: "/chat/completions", with: "/models")
        }
        if base.contains("/embeddings") {
            return base.replacingOccurrences(of: "/embeddings", with: "/models")
        }
        let clean = base.hasSuffix("/") ? String(base.dropLast()) : base
        if clean.hasSuffix("/models") { return clean }
        return "\(clean)/models"
    }
}

private struct GeminiModelsListResponse: Decodable {
    let models: [GeminiModelItem]
    struct GeminiModelItem: Decodable {
        let name: String
        let displayName: String?
        let supportedGenerationMethods: [String]?
    }
}

private struct OpenAIOrAnthropicModelsListResponse: Decodable {
    let data: [Item]
    struct Item: Decodable {
        let id: String
        let displayName: String?

        enum CodingKeys: String, CodingKey {
            case id
            case displayName = "display_name"
        }
    }
}
