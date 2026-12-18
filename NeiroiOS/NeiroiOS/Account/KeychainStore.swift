import Foundation
import os
import Security

/// Persists sensitive YouTube Music session cookies in the iOS Keychain, accessible after first
/// unlock so background cookie rotation continues working while the device is locked.
enum KeychainStore {
    private static let service = Bundle.main.bundleIdentifier ?? "dev.neiro.ios"
    private static let lock = OSAllocatedUnfairLock()

    static func string(for key: String) -> String? {
        lock.withLock {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: key,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
            ]
            var result: AnyObject?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            guard status == errSecSuccess, let data = result as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }
    }

    @discardableResult
    static func set(_ value: String?, for key: String) -> Bool {
        lock.withLock {
            let baseQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: key,
            ]
            guard let value else {
                let status = SecItemDelete(baseQuery as CFDictionary)
                return status == errSecSuccess || status == errSecItemNotFound
            }
            let attributes: [String: Any] = [
                kSecValueData as String: Data(value.utf8),
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            ]
            let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
            if updateStatus == errSecSuccess {
                return true
            }
            if updateStatus == errSecItemNotFound {
                var addQuery = baseQuery
                addQuery[kSecValueData as String] = Data(value.utf8)
                addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
                return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
            }
            return false
        }
    }
}
