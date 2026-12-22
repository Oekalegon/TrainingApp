import Foundation
import Security

/// Where a device keeps its pairing (MAC-102).
protocol LinkSecretStoring: Sendable {
    func read() throws -> Data?
    /// Stores `data`, or forgets the pairing for `nil`.
    func write(_ data: Data?) throws
}

/// A Keychain call that failed.
struct LinkKeychainError: LocalizedError {
    let status: OSStatus
    var errorDescription: String? { "The Keychain couldn't be used (error \(status))." }
}

/// The pairing in this device's Keychain: never in iCloud Keychain, and not carried to another device
/// by a backup.
struct KeychainLinkSecrets: LinkSecretStoring {
    /// Which end's pairing: "mac" or "phone".
    let account: String
    /// What the item is filed under; the link's own unless it keeps another secret (the Training server's token).
    var service = "org.oekalegon.trainingapp.link"

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: true
        ]
    }

    func read() throws -> Data? {
        var query = query
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw LinkKeychainError(status: status) }
        return result as? Data
    }

    func write(_ data: Data?) throws {
        let deleted = SecItemDelete(query as CFDictionary)
        guard deleted == errSecSuccess || deleted == errSecItemNotFound else { throw LinkKeychainError(status: deleted) }
        guard let data else { return }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw LinkKeychainError(status: status) }
    }
}
