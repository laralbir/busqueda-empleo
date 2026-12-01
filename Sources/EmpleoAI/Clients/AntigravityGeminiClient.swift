import EmpleoCore
import EmpleoPortals
import Foundation

public struct AntigravityGeminiClient: LLMClient {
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

        let base = model.endpointURL.isEmpty ? "https://generativelanguage.googleapis.com/v1beta" : model.endpointURL
        let cleanBase = base.hasSuffix("/") ? String(base.dropLast()) : base
        let trimmedId = model.modelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedModelId = trimmedId.hasPrefix("models/") ? String(trimmedId.dropFirst("models/".count)) : trimmedId
        let urlString: String
        if cleanBase.contains(":generateContent") {
            urlString = cleanBase
        } else {
            urlString = "\(cleanBase)/models/\(normalizedModelId):generateContent?key=\(apiKey)"
        }
        guard let url = URL(string: urlString) else {
            throw AIError.invalidEndpoint(urlString)
        }

        let payload: [String: Any] = [
            "systemInstruction": [
                "parts": [["text": systemPrompt]]
            ],
            "contents": [
                ["role": "user", "parts": [["text": userPrompt]]]
            ]
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: payload)
        var headers = ["Content-Type": "application/json", "Accept": "application/json"]
        if cleanBase.contains(":generateContent") {
            headers["Authorization"] = "Bearer \(apiKey)"
        }

        let response = try await httpClient.send(HTTPRequest(
            url: url,
            method: "POST",
            headers: headers,
            body: bodyData
        ))
        guard (200..<300).contains(response.statusCode) else {
            throw AIError.httpError(statusCode: response.statusCode, body: String(data: response.body, encoding: .utf8) ?? "")
        }

        let decoded = try JSONDecoder().decode(GeminiResponse.self, from: response.body)
        let text = decoded.candidates?.first?.content?.parts?.compactMap(\.text).joined(separator: "\n") ?? ""
        let inTokens = decoded.usageMetadata?.promptTokenCount ?? max(1, (systemPrompt.count + userPrompt.count) / 4)
        let outTokens = decoded.usageMetadata?.candidatesTokenCount ?? max(1, text.count / 4)
        let cost = LLMCostCalculator.estimatedCostUSD(model: model, inputTokens: inTokens, outputTokens: outTokens)

        return LLMCompletionResponse(
            content: text,
            inputTokens: inTokens,
            outputTokens: outTokens,
            estimatedCostUSD: cost
        )
    }
}

private struct GeminiResponse: Decodable {
    let candidates: [Candidate]?
    let usageMetadata: UsageMetadata?

    struct Candidate: Decodable {
        let content: Content?
    }

    struct Content: Decodable {
        let parts: [Part]?
    }

    struct Part: Decodable {
        let text: String?
    }

    struct UsageMetadata: Decodable {
        let promptTokenCount: Int?
        let candidatesTokenCount: Int?
    }
}
