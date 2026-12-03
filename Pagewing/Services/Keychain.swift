import CryptoKit
import Foundation
import Security

/// Small Keychain wrapper. Items stay on this device only and are not synced.
enum Keychain {
    static let service = "com.innovativeholdings.pagewing"

    static func string(for account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func set(_ value: String?, for account: String) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)
        guard let value, !value.isEmpty else { return true }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}

/// The parent PIN, kept as a salted SHA-256 hash in the Keychain.
enum ParentPIN {
    private static let account = "parent-pin"

    static var isSet: Bool { Keychain.string(for: account) != nil }

    static func set(_ pin: String) {
        let salt = UUID().uuidString
        Keychain.set(salt + ":" + hash(pin, salt: salt), for: account)
    }

    static func verify(_ pin: String) -> Bool {
        guard let stored = Keychain.string(for: account) else { return false }
        let parts = stored.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return false }
        return hash(pin, salt: parts[0]) == parts[1]
    }

    static func clear() {
        Keychain.set(nil, for: account)
    }

    static func hash(_ pin: String, salt: String) -> String {
        SHA256.hash(data: Data((salt + pin).utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func isAcceptable(_ pin: String) -> Bool {
        (4...6).contains(pin.count) && pin.allSatisfy(\.isNumber)
    }
}

/// The Story Studio API key. Never written to the family file or logs.
enum AIKey {
    private static let account = "ai-api-key"
    static var value: String { Keychain.string(for: account) ?? "" }
    static func set(_ key: String) { Keychain.set(key.trimmingCharacters(in: .whitespacesAndNewlines), for: account) }
}
