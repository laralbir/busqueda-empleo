import Testing
@testable import EmpleoStorage

@Suite("SecretStore Tests")
struct SecretStoreTests {
    @Test("InMemorySecretStore saves, reads and deletes secrets safely")
    func inMemorySecrets() async throws {
        let store = InMemorySecretStore()
        try await store.setSecret("secret-value-123", forKey: "claude_api_key")
        let fetched = try await store.getSecret(forKey: "claude_api_key")
        #expect(fetched == "secret-value-123")

        try await store.deleteSecret(forKey: "claude_api_key")
        let afterDelete = try await store.getSecret(forKey: "claude_api_key")
        #expect(afterDelete == nil)
    }
}
