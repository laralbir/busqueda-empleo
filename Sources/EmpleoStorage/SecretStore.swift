import Foundation
import Security

public enum SecretStoreError: Error, LocalizedError, Sendable {
    case encodingFailed
    case keychainStatus(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "No se pudo codificar el secreto en UTF-8."
        case .keychainStatus(let status):
            return "Error en macOS Keychain (OSStatus: \(status))."
        }
    }
}

public protocol SecretStore: Sendable {
    func setSecret(_ value: String, forKey key: String) async throws
    func getSecret(forKey key: String) async throws -> String?
    func deleteSecret(forKey key: String) async throws
}

public actor InMemorySecretStore: SecretStore {
    private var storage: [String: String] = [:]

    public init(initialValues: [String: String] = [:]) {
        self.storage = initialValues
    }

    public func setSecret(_ value: String, forKey key: String) async throws {
        storage[key] = value
    }

    public func getSecret(forKey key: String) async throws -> String? {
        storage[key]
    }

    public func deleteSecret(forKey key: String) async throws {
        storage.removeValue(forKey: key)
    }
}

public struct KeychainSecretStore: SecretStore {
    private let service: String

    public init(service: String = AppPaths.bundleIdentifier) {
        self.service = service
    }

    public func setSecret(_ value: String, forKey key: String) async throws {
        guard let data = value.data(using: .utf8) else {
            throw SecretStoreError.encodingFailed
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]

        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw SecretStoreError.keychainStatus(addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw SecretStoreError.keychainStatus(updateStatus)
        }
    }

    public func getSecret(forKey key: String) async throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw SecretStoreError.keychainStatus(status)
        }
        guard let data = result as? Data, let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }

    public func deleteSecret(forKey key: String) async throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SecretStoreError.keychainStatus(status)
        }
    }
}
