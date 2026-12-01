import Foundation
import Testing
@testable import EmpleoCore
@testable import EmpleoPortals
@testable import EmpleoAI

@Suite("ModelCatalogService Live & Curated Presets Tests")
struct ModelCatalogServiceTests {
    @Test("Provides curated presets for all LLMProviderType cases")
    func curatedPresetsAllProviders() {
        for provider in LLMProviderType.allCases {
            let presets = ModelCatalogService.curatedPresets(for: provider)
            #expect(!presets.isEmpty)
        }
        let geminiPresets = ModelCatalogService.curatedPresets(for: .antigravityGemini)
        #expect(geminiPresets.first?.modelId == "gemini-3.1-pro-preview")
    }

    @Test("Fetches live models from Gemini API, Ollama, Claude API, and OpenAI Compatible API")
    func fetchLiveModelsForAllHTTPProviders() async throws {
        // 1. Gemini /v1beta/models
        let geminiHTTP = MockAIHTTPClient { req in
            #expect(req.url.path.hasSuffix("/models"))
            #expect(req.url.query?.contains("key=gem-key") == true)
            let body = """
            {
              "models": [
                {
                  "name": "models/gemini-3.1-pro-preview",
                  "displayName": "Gemini 3.1 Pro Preview",
                  "supportedGenerationMethods": ["generateContent", "countTokens"]
                },
                {
                  "name": "models/embedding-001",
                  "displayName": "Embedding 001",
                  "supportedGenerationMethods": ["embedContent"]
                }
              ]
            }
            """
            return HTTPResponse(statusCode: 200, body: Data(body.utf8))
        }
        let geminiModels = try await ModelCatalogService(httpClient: geminiHTTP).fetchLiveModels(
            provider: .antigravityGemini,
            endpointURL: "https://generativelanguage.googleapis.com/v1beta",
            apiKey: "gem-key"
        )
        #expect(geminiModels.count == 1)
        #expect(geminiModels[0].modelId == "gemini-3.1-pro-preview")
        #expect(geminiModels[0].displayName.contains("Gemini 3.1 Pro Preview"))

        // 2. Ollama /api/tags
        let ollamaHTTP = MockAIHTTPClient { _ in
            HTTPResponse(statusCode: 200, body: Data(#"{"models":[{"name":"qwen3:8b"},{"name":"bge-m3:latest"}]}"#.utf8))
        }
        let ollamaModels = try await ModelCatalogService(httpClient: ollamaHTTP).fetchLiveModels(
            provider: .ollama,
            endpointURL: "http://localhost:11434",
            apiKey: nil
        )
        #expect(ollamaModels.count == 2)
        #expect(ollamaModels[0].isEmbedding == false)
        #expect(ollamaModels[1].isEmbedding == true)

        // 3. Claude /v1/models
        let claudeHTTP = MockAIHTTPClient { req in
            #expect(req.headers["x-api-key"] == "sk-ant-test")
            return HTTPResponse(statusCode: 200, body: Data(#"{"data":[{"id":"claude-sonnet-4-5","display_name":"Claude Sonnet 4.5"}]}"#.utf8))
        }
        let claudeModels = try await ModelCatalogService(httpClient: claudeHTTP).fetchLiveModels(
            provider: .claude,
            endpointURL: "https://api.anthropic.com/v1/messages",
            apiKey: "sk-ant-test"
        )
        #expect(claudeModels.first?.modelId == "claude-sonnet-4-5")

        // 4. OpenAI Compatible /v1/models
        let oaiHTTP = MockAIHTTPClient { req in
            #expect(req.url.path == "/v1/models")
            return HTTPResponse(statusCode: 200, body: Data(#"{"data":[{"id":"gpt-4.1-mini"},{"id":"text-embedding-3-small"}]}"#.utf8))
        }
        let oaiModels = try await ModelCatalogService(httpClient: oaiHTTP).fetchLiveModels(
            provider: .openAICompatible,
            endpointURL: "https://api.openai.com/v1/chat/completions",
            apiKey: "sk-oai"
        )
        #expect(oaiModels.count == 2)
        #expect(oaiModels[1].isEmbedding == true)
    }
}
