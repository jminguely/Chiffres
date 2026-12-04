import Foundation
import Security

/// Stores sensitive per-package secrets (like a read-only Stripe Restricted API Key)
/// strictly in the local macOS Keychain — never inside the portable `.chiffres` SQLite database.
public enum KeychainSecretStore {
    private static let serviceName = "ch.minguely.Chiffres.stripe"

    public static func saveStripeAPIKey(_ key: String, forPackageId packageId: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            deleteStripeAPIKey(forPackageId: packageId)
            return
        }
        guard let data = trimmed.data(using: .utf8) else { return }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountKey(for: packageId)
        ]

        // Delete any existing entry first for clean upsert
        SecItemDelete(query as CFDictionary)

        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let status = SecItemAdd(insert as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(
                domain: "KeychainSecretStore",
                code: Int(status),
                userInfo: [NSLocalizedDescriptionKey: "Failed to save Stripe key in macOS Keychain (OSStatus \(status))."]
            )
        }
    }

    public static func loadStripeAPIKey(forPackageId packageId: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountKey(for: packageId),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public static func deleteStripeAPIKey(forPackageId packageId: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountKey(for: packageId)
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func accountKey(for packageId: String) -> String {
        "stripe-ro-\(packageId)"
    }
}
