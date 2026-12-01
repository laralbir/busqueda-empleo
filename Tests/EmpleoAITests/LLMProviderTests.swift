import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoStorage
@testable import EmpleoPortals
@testable import EmpleoAI

@Suite("LLM Provider Clients Tests")
struct LLMProviderTests {
    @Test("OllamaClient discovers local tags and parses /api/chat response with zero cost")
    func ollamaDiscoveryAndChat() async throws {
        let client = MockAIHTTPClient { req in
            if req.url.path.hasSuffix("/api/tags") {
                let tags = """
                { "models": [{ "name": "qwen2.5-coder:14b" }, { "name": "llama3.2:latest" }] }
                """
                return HTTPResponse(statusCode: 200, body: Data(tags.utf8))
            } else {
                let chat = """
                {
                  "message": { "role": "assistant", "content": "{\\"ok\\": true}" },
                  "prompt_eval_count": 120,
                  "eval_count": 45
                }
                """
                return HTTPResponse(statusCode: 200, body: Data(chat.utf8))
            }
        }

        let ollama = OllamaClient(httpClient: client)
        let models = try await ollama.discoverModels(baseURL: "http://localhost:11434")
        #expect(models == ["qwen2.5-coder:14b", "llama3.2:latest"])

        let config = LLMModelConfig(
            name: "Qwen Local",
            provider: .ollama,
            modelIdentifier: "qwen2.5-coder:14b",
            endpointURL: "http://localhost:11434",
            isLocal: true
        )
        let response = try await ollama.complete(
            model: config,
            systemPrompt: "Respond JSON",
            userPrompt: "Test",
            apiKey: nil
        )
        #expect(response.content == "{\"ok\": true}")
        #expect(response.inputTokens == 120)
        #expect(response.outputTokens == 45)
        #expect(response.estimatedCostUSD == 0)

        let ollamaCalls = await client.calls
        #expect(ollamaCalls.last?.timeoutInterval == 180)
    }

    @Test("ClaudeClient sends Anthropic headers and computes token usage and cost")
    func claudeClient() async throws {
        let client = MockAIHTTPClient { _ in
            let body = """
            {
              "content": [{ "type": "text", "text": "Respuesta Claude" }],
              "usage": { "input_tokens": 1000, "output_tokens": 500 }
            }
            """
            return HTTPResponse(statusCode: 200, body: Data(body.utf8))
        }

        let config = LLMModelConfig(
            name: "Claude Sonnet",
            provider: .claude,
            modelIdentifier: "claude-sonnet-4-5",
            endpointURL: "https://api.anthropic.com/v1/messages",
            isLocal: false,
            inputCostPerMillionUSD: 3.0,
            outputCostPerMillionUSD: 15.0
        )

        let claude = ClaudeClient(httpClient: client)
        let resp = try await claude.complete(
            model: config,
            systemPrompt: "sys",
            userPrompt: "usr",
            apiKey: "sk-ant-test"
        )

        #expect(resp.content == "Respuesta Claude")
        #expect(resp.inputTokens == 1000)
        #expect(resp.outputTokens == 500)
        // (1000 * 3 + 500 * 15) / 1_000_000 = 0.0105
        #expect(abs(resp.estimatedCostUSD - 0.0105) < 0.00001)

        let calls = await client.calls
        #expect(calls.first?.headers["x-api-key"] == "sk-ant-test")
        #expect(calls.first?.headers["anthropic-version"] == "2023-06-01")
        #expect(calls.first?.timeoutInterval == 120)
    }

    @Test("AntigravityGeminiClient and OpenAICompatibleClient parse responses and usage metadata")
    func geminiAndOpenAIClients() async throws {
        let geminiClientMock = MockAIHTTPClient { _ in
            let body = """
            {
              "candidates": [
                { "content": { "parts": [{ "text": "Respuesta Antigravity" }] } }
              ],
              "usageMetadata": { "promptTokenCount": 400, "candidatesTokenCount": 200 }
            }
            """
            return HTTPResponse(statusCode: 200, body: Data(body.utf8))
        }
        let geminiConfig = LLMModelConfig(
            name: "Antigravity Pro",
            provider: .antigravityGemini,
            modelIdentifier: "gemini-2.5-pro",
            endpointURL: "https://generativelanguage.googleapis.com/v1beta",
            isLocal: false,
            inputCostPerMillionUSD: 1.25,
            outputCostPerMillionUSD: 5.0
        )
        let geminiResp = try await AntigravityGeminiClient(httpClient: geminiClientMock)
            .complete(model: geminiConfig, systemPrompt: "sys", userPrompt: "usr", apiKey: "gem-key")
        #expect(geminiResp.content == "Respuesta Antigravity")
        #expect(geminiResp.inputTokens == 400)
        #expect(geminiResp.outputTokens == 200)

        let prefixedConfig = LLMModelConfig(
            name: "Gemini 3.1 Preview",
            provider: .antigravityGemini,
            modelIdentifier: "models/gemini-3.1-pro-preview",
            endpointURL: "https://generativelanguage.googleapis.com/v1beta",
            isLocal: false
        )
        _ = try await AntigravityGeminiClient(httpClient: geminiClientMock)
            .complete(model: prefixedConfig, systemPrompt: "sys", userPrompt: "usr", apiKey: "gem-key")
        let geminiCalls = await geminiClientMock.calls
        #expect(geminiCalls.last?.url.path.contains("/models/models/") == false)
        #expect(geminiCalls.last?.url.path.contains("/models/gemini-3.1-pro-preview:generateContent") == true)
        #expect(geminiCalls.last?.timeoutInterval == 120)

        // HTTP 404 deprecated model retry test
        let retryHTTP = MockAIHTTPClient { req in
            if req.url.path.contains("gemini-2.5-pro:generateContent") {
                let err404 = """
                {
                  "error": {
                    "code": 404,
                    "message": "This model models/gemini-2.5-pro is no longer available to new users. Please update your code to use models/gemini-3.1-pro-preview for the latest features.",
                    "status": "NOT_FOUND"
                  }
                }
                """
                return HTTPResponse(statusCode: 404, body: Data(err404.utf8))
            }
            return HTTPResponse(statusCode: 200, body: Data(#"{"candidates":[{"content":{"parts":[{"text":"OK tras reintento"}]}}],"usageMetadata":{"promptTokenCount":50,"candidatesTokenCount":10}}"#.utf8))
        }
        let retried = try await AntigravityGeminiClient(httpClient: retryHTTP)
            .complete(model: geminiConfig, systemPrompt: "sys", userPrompt: "usr", apiKey: "gem-key")
        #expect(retried.content == "OK tras reintento")
        let retryCalls = await retryHTTP.calls
        #expect(retryCalls.count == 2)
        #expect(retryCalls.last?.url.path.contains("/models/gemini-3.1-pro-preview:generateContent") == true)

        let oaiMock = MockAIHTTPClient { _ in
            let body = """
            {
              "choices": [{ "message": { "content": "Respuesta OpenAI" } }],
              "usage": { "prompt_tokens": 300, "completion_tokens": 100 }
            }
            """
            return HTTPResponse(statusCode: 200, body: Data(body.utf8))
        }
        let oaiConfig = LLMModelConfig(
            name: "OpenAI Compatible",
            provider: .openAICompatible,
            modelIdentifier: "gpt-4o-mini",
            endpointURL: "https://api.openai.com/v1/chat/completions",
            isLocal: false
        )
        let oaiResp = try await OpenAICompatibleClient(httpClient: oaiMock)
            .complete(model: oaiConfig, systemPrompt: "sys", userPrompt: "usr", apiKey: "oai-key")
        #expect(oaiResp.content == "Respuesta OpenAI")
        #expect(oaiResp.inputTokens == 300)
        let oaiCalls = await oaiMock.calls
        #expect(oaiCalls.last?.timeoutInterval == 120)
    }
}
