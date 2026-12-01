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

        let response = try await sendGenerateContent(
            cleanBase: cleanBase,
            modelId: normalizedModelId,
            apiKey: apiKey,
            headers: headers,
            bodyData: bodyData
        )

        let finalResponse: HTTPResponse
        if response.statusCode == 404,
           !cleanBase.contains(":generateContent"),
           let errBody = String(data: response.body, encoding: .utf8),
           let replacementId = Self.extractSuggestedReplacementModel(from: errBody, excluding: normalizedModelId) {
            finalResponse = try await sendGenerateContent(
                cleanBase: cleanBase,
                modelId: replacementId,
                apiKey: apiKey,
                headers: headers,
                bodyData: bodyData
            )
        } else {
            finalResponse = response
        }

        guard (200..<300).contains(finalResponse.statusCode) else {
            throw AIError.httpError(statusCode: finalResponse.statusCode, body: String(data: finalResponse.body, encoding: .utf8) ?? "")
        }

        let decoded = try JSONDecoder().decode(GeminiResponse.self, from: finalResponse.body)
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

    private func sendGenerateContent(
        cleanBase: String,
        modelId: String,
        apiKey: String,
        headers: [String: String],
        bodyData: Data
    ) async throws -> HTTPResponse {
        let urlString: String
        if cleanBase.contains(":generateContent") {
            urlString = cleanBase
        } else {
            urlString = "\(cleanBase)/models/\(modelId):generateContent?key=\(apiKey)"
        }
        guard let url = URL(string: urlString) else {
            throw AIError.invalidEndpoint(urlString)
        }
        return try await httpClient.send(HTTPRequest(
            url: url,
            method: "POST",
            headers: headers,
            body: bodyData,
            timeoutInterval: 120
        ))
    }

    public static func extractSuggestedReplacementModel(from errorBody: String, excluding currentModelId: String) -> String? {
        let pattern = #"models/([A-Za-z0-9._-]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(errorBody.startIndex..., in: errorBody)
        for match in regex.matches(in: errorBody, range: range) {
            guard let idRange = Range(match.range(at: 1), in: errorBody) else { continue }
            let candidate = String(errorBody[idRange])
            if candidate.caseInsensitiveCompare(currentModelId) != .orderedSame {
                return candidate
            }
        }
        return nil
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
