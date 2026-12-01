import EmpleoCore
import EmpleoPortals
import Foundation

public struct OllamaClient: LLMClient {
    private let httpClient: HTTPClient

    public init(httpClient: HTTPClient = URLSessionHTTPClient()) {
        self.httpClient = httpClient
    }

    public func discoverModels(baseURL: String = "http://localhost:11434") async throws -> [String] {
        let clean = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        guard let url = URL(string: "\(clean)/api/tags") else {
            throw AIError.invalidEndpoint(baseURL)
        }
        let response = try await httpClient.send(HTTPRequest(url: url, headers: ["Accept": "application/json"]))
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
            body: bodyData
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
