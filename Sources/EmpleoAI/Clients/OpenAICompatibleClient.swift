import EmpleoCore
import EmpleoPortals
import Foundation

public struct OpenAICompatibleClient: LLMClient, EmbeddingClient {
    private let httpClient: HTTPClient

    public init(httpClient: HTTPClient = URLSessionHTTPClient()) {
        self.httpClient = httpClient
    }

    public func complete(
        model: LLMModelConfig,
        systemPrompt: String,
        userPrompt: String,
        apiKey: String?
    ) async throws -> LLMCompletionResponse {
        let endpoint = model.endpointURL.isEmpty ? "https://api.openai.com/v1/chat/completions" : model.endpointURL
        guard let url = URL(string: endpoint) else {
            throw AIError.invalidEndpoint(endpoint)
        }

        let payload: [String: Any] = [
            "model": model.modelIdentifier,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ]
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: payload)
        var headers = ["Content-Type": "application/json", "Accept": "application/json"]
        if let apiKey, !apiKey.isEmpty {
            headers["Authorization"] = "Bearer \(apiKey)"
        } else if !model.isLocal {
            throw AIError.missingAPIKey(modelName: model.name)
        }

        let response = try await httpClient.send(HTTPRequest(
            url: url,
            method: "POST",
            headers: headers,
            body: bodyData,
            timeoutInterval: 120
        ))
        guard (200..<300).contains(response.statusCode) else {
            throw AIError.httpError(statusCode: response.statusCode, body: String(data: response.body, encoding: .utf8) ?? "")
        }

        let decoded = try JSONDecoder().decode(OpenAIChatResponse.self, from: response.body)
        let text = decoded.choices.first?.message.content ?? ""
        let inTokens = decoded.usage?.promptTokens ?? max(1, (systemPrompt.count + userPrompt.count) / 4)
        let outTokens = decoded.usage?.completionTokens ?? max(1, text.count / 4)
        let cost = LLMCostCalculator.estimatedCostUSD(model: model, inputTokens: inTokens, outputTokens: outTokens)

        return LLMCompletionResponse(
            content: text,
            inputTokens: inTokens,
            outputTokens: outTokens,
            estimatedCostUSD: cost
        )
    }

    public func embed(
        model: LLMModelConfig,
        input: String,
        apiKey: String?
    ) async throws -> EmbeddingResponse {
        let base = model.endpointURL.isEmpty ? "https://api.openai.com/v1/embeddings" : model.endpointURL
        let endpoint: String
        if base.contains("/chat/completions") {
            endpoint = base.replacingOccurrences(of: "/chat/completions", with: "/embeddings")
        } else if base.hasSuffix("/embeddings") {
            endpoint = base
        } else if base.hasSuffix("/") {
            endpoint = "\(base)embeddings"
        } else {
            endpoint = "\(base)/embeddings"
        }
        guard let url = URL(string: endpoint) else {
            throw AIError.invalidEndpoint(endpoint)
        }

        let payload: [String: Any] = [
            "model": model.modelIdentifier,
            "input": input
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: payload)
        var headers = ["Content-Type": "application/json", "Accept": "application/json"]
        if let apiKey, !apiKey.isEmpty {
            headers["Authorization"] = "Bearer \(apiKey)"
        } else if !model.isLocal {
            throw AIError.missingAPIKey(modelName: model.name)
        }

        let response = try await httpClient.send(HTTPRequest(
            url: url,
            method: "POST",
            headers: headers,
            body: bodyData,
            timeoutInterval: 60
        ))
        guard (200..<300).contains(response.statusCode) else {
            throw AIError.httpError(statusCode: response.statusCode, body: String(data: response.body, encoding: .utf8) ?? "")
        }

        let decoded = try JSONDecoder().decode(OpenAIEmbeddingResponse.self, from: response.body)
        guard let first = decoded.data.first?.embedding, !first.isEmpty else {
            throw AIError.invalidResponse("El proveedor de embeddings no devolvió ningún vector.")
        }
        let inTokens = decoded.usage?.promptTokens ?? max(1, input.count / 4)
        let cost = LLMCostCalculator.estimatedCostUSD(model: model, inputTokens: inTokens, outputTokens: 0)
        return EmbeddingResponse(vector: first, inputTokens: inTokens, estimatedCostUSD: cost)
    }
}

private struct OpenAIEmbeddingResponse: Decodable {
    let data: [Item]
    let usage: Usage?

    struct Item: Decodable {
        let embedding: [Double]
    }

    struct Usage: Decodable {
        let promptTokens: Int?

        enum CodingKeys: String, CodingKey {
            case promptTokens = "prompt_tokens"
        }
    }
}

private struct OpenAIChatResponse: Decodable {
    let choices: [Choice]
    let usage: Usage?

    struct Choice: Decodable {
        let message: Message
    }

    struct Message: Decodable {
        let content: String
    }

    struct Usage: Decodable {
        let promptTokens: Int?
        let completionTokens: Int?

        enum CodingKeys: String, CodingKey {
            case promptTokens = "prompt_tokens"
            case completionTokens = "completion_tokens"
        }
    }
}
