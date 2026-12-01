import EmpleoCore
import EmpleoPortals
import Foundation

public struct ClaudeClient: LLMClient {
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
        guard let apiKey, !apiKey.isEmpty else {
            throw AIError.missingAPIKey(modelName: model.name)
        }
        let endpoint = model.endpointURL.isEmpty ? "https://api.anthropic.com/v1/messages" : model.endpointURL
        guard let url = URL(string: endpoint) else {
            throw AIError.invalidEndpoint(endpoint)
        }

        let payload: [String: Any] = [
            "model": model.modelIdentifier,
            "max_tokens": 4096,
            "system": systemPrompt,
            "messages": [
                ["role": "user", "content": userPrompt]
            ]
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: payload)
        let response = try await httpClient.send(HTTPRequest(
            url: url,
            method: "POST",
            headers: [
                "Content-Type": "application/json",
                "x-api-key": apiKey,
                "anthropic-version": "2023-06-01"
            ],
            body: bodyData,
            timeoutInterval: 120
        ))
        guard (200..<300).contains(response.statusCode) else {
            throw AIError.httpError(statusCode: response.statusCode, body: String(data: response.body, encoding: .utf8) ?? "")
        }

        let decoded = try JSONDecoder().decode(ClaudeResponse.self, from: response.body)
        let text = decoded.content.compactMap(\.text).joined(separator: "\n")
        let inTokens = decoded.usage?.inputTokens ?? max(1, (systemPrompt.count + userPrompt.count) / 4)
        let outTokens = decoded.usage?.outputTokens ?? max(1, text.count / 4)
        let cost = LLMCostCalculator.estimatedCostUSD(model: model, inputTokens: inTokens, outputTokens: outTokens)

        return LLMCompletionResponse(
            content: text,
            inputTokens: inTokens,
            outputTokens: outTokens,
            estimatedCostUSD: cost
        )
    }
}

private struct ClaudeResponse: Decodable {
    let content: [Block]
    let usage: Usage?

    struct Block: Decodable {
        let type: String?
        let text: String?
    }

    struct Usage: Decodable {
        let inputTokens: Int
        let outputTokens: Int

        enum CodingKeys: String, CodingKey {
            case inputTokens = "input_tokens"
            case outputTokens = "output_tokens"
        }
    }
}
