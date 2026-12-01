import EmpleoCore
import EmpleoPortals
import Foundation

public struct OllamaClient: LLMClient, EmbeddingClient {
    private let httpClient: HTTPClient

    public init(httpClient: HTTPClient = URLSessionHTTPClient()) {
        self.httpClient = httpClient
    }

    public static func isEmbeddingModelName(_ name: String) -> Bool {
        let low = name.lowercased()
        let markers = ["bge-m3", "bge-", "nomic-embed", "mxbai-embed", "snowflake-arctic-embed", "all-minilm", "embed"]
        return markers.contains { low.contains($0) }
    }

    public func discoverModels(baseURL: String = "http://localhost:11434") async throws -> [String] {
        let clean = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        guard let url = URL(string: "\(clean)/api/tags") else {
            throw AIError.invalidEndpoint(baseURL)
        }
        let response = try await httpClient.send(HTTPRequest(url: url, headers: ["Accept": "application/json"], timeoutInterval: 15))
        guard (200..<300).contains(response.statusCode) else {
            throw AIError.httpError(statusCode: response.statusCode, body: String(data: response.body, encoding: .utf8) ?? "")
        }
        let decoded = try JSONDecoder().decode(OllamaTagsResponse.self, from: response.body)
        return decoded.models.map(\.name)
    }

    public func complete(
        model: LLMModelConfig,
        systemPrompt: String,
        userPrompt: String,
        apiKey: String?
    ) async throws -> LLMCompletionResponse {
        let base = model.endpointURL.hasSuffix("/") ? String(model.endpointURL.dropLast()) : model.endpointURL
        let chatURLString = base.hasSuffix("/api/chat") ? base : "\(base)/api/chat"
        guard let url = URL(string: chatURLString) else {
            throw AIError.invalidEndpoint(chatURLString)
        }

        let payload: [String: Any] = [
            "model": model.modelIdentifier,
            "stream": false,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ]
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: payload)
        let response = try await httpClient.send(HTTPRequest(
            url: url,
            method: "POST",
            headers: ["Content-Type": "application/json", "Accept": "application/json"],
            body: bodyData,
            timeoutInterval: 180
        ))
        guard (200..<300).contains(response.statusCode) else {
            throw AIError.httpError(statusCode: response.statusCode, body: String(data: response.body, encoding: .utf8) ?? "")
        }

        let decoded = try JSONDecoder().decode(OllamaChatResponse.self, from: response.body)
        let content = decoded.message.content
        let inTokens = decoded.promptEvalCount ?? max(1, (systemPrompt.count + userPrompt.count) / 4)
        let outTokens = decoded.evalCount ?? max(1, content.count / 4)

        return LLMCompletionResponse(
            content: content,
            inputTokens: inTokens,
            outputTokens: outTokens,
            estimatedCostUSD: 0
        )
    }

    public func embed(
        model: LLMModelConfig,
        input: String,
        apiKey: String?
    ) async throws -> EmbeddingResponse {
        let base = normalizedBaseURL(from: model.endpointURL)
        guard let embedURL = URL(string: "\(base)/api/embed") else {
            throw AIError.invalidEndpoint(model.endpointURL)
        }

        let payload: [String: Any] = [
            "model": model.modelIdentifier,
            "input": input
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: payload)
        let response = try await httpClient.send(HTTPRequest(
            url: embedURL,
            method: "POST",
            headers: ["Content-Type": "application/json", "Accept": "application/json"],
            body: bodyData,
            timeoutInterval: 60
        ))

        if response.statusCode == 404 {
            return try await embedLegacy(model: model, input: input, base: base)
        }

        guard (200..<300).contains(response.statusCode) else {
            throw AIError.httpError(statusCode: response.statusCode, body: String(data: response.body, encoding: .utf8) ?? "")
        }

        let decoded = try JSONDecoder().decode(OllamaEmbedResponse.self, from: response.body)
        if let first = decoded.embeddings?.first, !first.isEmpty {
            let inTokens = decoded.promptEvalCount ?? max(1, input.count / 4)
            return EmbeddingResponse(vector: first, inputTokens: inTokens, estimatedCostUSD: 0)
        }
        if let single = decoded.embedding, !single.isEmpty {
            let inTokens = decoded.promptEvalCount ?? max(1, input.count / 4)
            return EmbeddingResponse(vector: single, inputTokens: inTokens, estimatedCostUSD: 0)
        }
        throw AIError.invalidResponse("Ollama /api/embed devolvió un vector vacío.")
    }

    private func embedLegacy(model: LLMModelConfig, input: String, base: String) async throws -> EmbeddingResponse {
        guard let legacyURL = URL(string: "\(base)/api/embeddings") else {
            throw AIError.invalidEndpoint(model.endpointURL)
        }
        let payload: [String: Any] = [
            "model": model.modelIdentifier,
            "prompt": input
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: payload)
        let response = try await httpClient.send(HTTPRequest(
            url: legacyURL,
            method: "POST",
            headers: ["Content-Type": "application/json", "Accept": "application/json"],
            body: bodyData,
            timeoutInterval: 60
        ))
        guard (200..<300).contains(response.statusCode) else {
            throw AIError.httpError(statusCode: response.statusCode, body: String(data: response.body, encoding: .utf8) ?? "")
        }
        let decoded = try JSONDecoder().decode(OllamaEmbedResponse.self, from: response.body)
        guard let single = decoded.embedding ?? decoded.embeddings?.first, !single.isEmpty else {
            throw AIError.invalidResponse("Ollama /api/embeddings devolvió un vector vacío.")
        }
        return EmbeddingResponse(
            vector: single,
            inputTokens: decoded.promptEvalCount ?? max(1, input.count / 4),
            estimatedCostUSD: 0
        )
    }

    private func normalizedBaseURL(from endpoint: String) -> String {
        var base = endpoint.isEmpty ? "http://localhost:11434" : endpoint
        if base.hasSuffix("/") { base.removeLast() }
        if base.hasSuffix("/api/chat") {
            base = String(base.dropLast("/api/chat".count))
        } else if base.hasSuffix("/api/embed") {
            base = String(base.dropLast("/api/embed".count))
        }
        return base
    }
}

private struct OllamaEmbedResponse: Decodable {
    let embeddings: [[Double]]?
    let embedding: [Double]?
    let promptEvalCount: Int?

    enum CodingKeys: String, CodingKey {
        case embeddings
        case embedding
        case promptEvalCount = "prompt_eval_count"
    }
}

private struct OllamaTagsResponse: Decodable {
    let models: [ModelItem]
    struct ModelItem: Decodable { let name: String }
}

private struct OllamaChatResponse: Decodable {
    let message: Message
    let promptEvalCount: Int?
    let evalCount: Int?

    enum CodingKeys: String, CodingKey {
        case message
        case promptEvalCount = "prompt_eval_count"
        case evalCount = "eval_count"
    }

    struct Message: Decodable {
        let role: String
        let content: String
    }
}
