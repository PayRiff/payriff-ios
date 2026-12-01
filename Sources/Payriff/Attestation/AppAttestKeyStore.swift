import Foundation
import Security

/// Where the App Attest key id is kept, one per API host (CONTRACT §21.5, `attestation.json` →
/// `registration.keychain`): the Keychain in the app (``KeychainAppAttestKeyStore``), memory in
/// tests.
protocol AppAttestKeyStore: Sendable {
    /// The key id stored for `host`, or `nil` when there is none or it cannot be read.
    func keyId(forHost host: String) -> String?
    /// Stores `keyId` for `host`, replacing any other; whether that worked.
    @discardableResult
    func setKeyId(_ keyId: String, forHost host: String) -> Bool
    /// Deletes the key id stored for `host`.
    func deleteKeyId(forHost host: String)
}

/// The key ids in the Keychain (CONTRACT §21.5): a generic password of the service
/// `com.payriff.sdk.app-attest` whose account is the API host (`api.payriff.com`,
/// `sb-api.payriff.com`, `api.gccpay.sa`) and whose value is the key id, readable after the first
/// unlock, on this device only and never synchronized. A key id is not secret, but it identifies
/// the device; it is never logged.
struct KeychainAppAttestKeyStore: AppAttestKeyStore {
    static let service = "com.payriff.sdk.app-attest"

    /// The item of `host`. `kSecUseDataProtectionKeychain` gives a Mac Catalyst app the iOS
    /// Keychain, where the accessibility applies; iOS always uses it.
    static func itemQuery(host: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: host,
            kSecAttrSynchronizable as String: false,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    /// The new item of `host` with `keyId`.
    static func addQuery(keyId: String, host: String) -> [String: Any] {
        var query = itemQuery(host: host)
        query[kSecValueData as String] = Data(keyId.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return query
    }

    func keyId(forHost host: String) -> String? {
        var query = Self.itemQuery(host: host)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    func setKeyId(_ keyId: String, forHost host: String) -> Bool {
        // A new item, so that its attributes are always the ones above.
        _ = SecItemDelete(Self.itemQuery(host: host) as CFDictionary)
        return SecItemAdd(Self.addQuery(keyId: keyId, host: host) as CFDictionary, nil) == errSecSuccess
    }

    func deleteKeyId(forHost host: String) {
        _ = SecItemDelete(Self.itemQuery(host: host) as CFDictionary)
    }
}
