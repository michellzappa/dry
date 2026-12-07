import DryCore
import Foundation
import Security

/// Errors returned when saving or deleting secrets in macOS Keychain.
public enum KeychainStoreError: Error, LocalizedError {
    case unexpectedStatus(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return "Keychain operation failed with status \(status)."
        }
    }
}

/// Stores and retrieves optional AI provider API keys and publish tokens in Keychain.
public enum KeychainStore {
    private static let aiServiceName = "com.centaurlabs.dry.ai"
    private static let publishServiceName = "com.centaurlabs.dry.publish"
    private static let publishAccount = "live-publish"

    public static func saveAPIKey(_ key: String, for provider: AIProviderKind) throws {
        try saveSecret(key, service: aiServiceName, account: provider.rawValue)
    }

    public static func loadAPIKey(for provider: AIProviderKind) -> String? {
        loadSecret(service: aiServiceName, account: provider.rawValue)
    }

    public static func deleteAPIKey(for provider: AIProviderKind) throws {
        try deleteSecret(service: aiServiceName, account: provider.rawValue)
    }

    public static func savePublishToken(_ token: String) throws {
        try saveSecret(token, service: publishServiceName, account: publishAccount)
    }

    public static func loadPublishToken() -> String? {
        loadSecret(service: publishServiceName, account: publishAccount)
    }

    public static func deletePublishToken() throws {
        try deleteSecret(service: publishServiceName, account: publishAccount)
    }

    private static func saveSecret(_ secret: String, service: String, account: String) throws {
        let data = Data(secret.utf8)
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        let attributes: [CFString: Any] = [
            kSecValueData: data
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            throw KeychainStoreError.unexpectedStatus(updateStatus)
        }

        var addQuery = query
        addQuery[kSecValueData] = data
        addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw KeychainStoreError.unexpectedStatus(addStatus)
        }
    }

    private static func loadSecret(service: String, account: String) -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let secret = String(data: data, encoding: .utf8),
              !secret.isEmpty else {
            return nil
        }
        return secret
    }

    private static func deleteSecret(service: String, account: String) throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainStoreError.unexpectedStatus(status)
        }
    }
}
