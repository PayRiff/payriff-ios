import CryptoKit
import Foundation
import Security

/// The Keychain account of an App Attest key (CONTRACT §21.5, revision 17, `attestation.json` →
/// `registration.keychain`): one key per API host and publishable key.
///
/// Payriff binds a key to the Payriff application of the publishable key that registered it. Under
/// another application the key is unknown, and it cannot be registered again, so an app that uses
/// two publishable keys needs a key for each.
enum AppAttestKeyAccount {
    /// `<API host>/<publishable key hash>`: the hash is the lower-case hex SHA-256 of the UTF-8
    /// bytes of `publishableKey` exactly as `X-Public-Key` sends it, for example
    /// `api.payriff.com/5983ada8…6826` for `pr_pk_live_TEST`. `host` is the lower-cased API host.
    static func account(host: String, publishableKey: String) -> String {
        host + "/" + SHA256.hash(data: Data(publishableKey.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The account of SDK 1.1's item: the bare API host (`legacyAccount`). Its key may belong to
    /// another publishable key and nothing would tell the SDK, so it is deleted and never read.
    static func legacyAccount(host: String) -> String {
        host
    }
}

/// Where the App Attest key id is kept, one per account (``AppAttestKeyAccount``): the Keychain in
/// the app (``KeychainAppAttestKeyStore``), memory in tests.
protocol AppAttestKeyStore: Sendable {
    /// The key id stored for `account`, or `nil` when there is none or it cannot be read.
    func keyId(forAccount account: String) -> String?
    /// Stores `keyId` for `account`, replacing any other; whether that worked.
    @discardableResult
    func setKeyId(_ keyId: String, forAccount account: String) -> Bool
    /// Deletes the key id stored for `account`.
    func deleteKeyId(forAccount account: String)
}

/// The key ids in the Keychain (CONTRACT §21.5): a generic password of the service
/// `com.payriff.sdk.app-attest` whose account is ``AppAttestKeyAccount/account(host:publishableKey:)``
/// (`api.payriff.com/5983ada8…`) and whose value is the key id, readable after the first unlock,
/// on this device only and never synchronized. A key id is not secret, but it identifies the
/// device; it is never logged. SDK 1.1's items, whose account is the bare host, are deleted
/// through the same queries.
struct KeychainAppAttestKeyStore: AppAttestKeyStore {
    static let service = "com.payriff.sdk.app-attest"

    /// The item of `account`. `kSecUseDataProtectionKeychain` gives a Mac Catalyst app the iOS
    /// Keychain, where the accessibility applies; iOS always uses it.
    static func itemQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    /// The new item of `account` with `keyId`.
    static func addQuery(keyId: String, account: String) -> [String: Any] {
        var query = itemQuery(account: account)
        query[kSecValueData as String] = Data(keyId.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return query
    }

    func keyId(forAccount account: String) -> String? {
        var query = Self.itemQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    func setKeyId(_ keyId: String, forAccount account: String) -> Bool {
        // A new item, so that its attributes are always the ones above.
        _ = SecItemDelete(Self.itemQuery(account: account) as CFDictionary)
        return SecItemAdd(Self.addQuery(keyId: keyId, account: account) as CFDictionary, nil) == errSecSuccess
    }

    func deleteKeyId(forAccount account: String) {
        _ = SecItemDelete(Self.itemQuery(account: account) as CFDictionary)
    }
}
