import Foundation
#if canImport(Security)
import Security
#endif

/// Chave da API do `ggtool eval` no Keychain do login (item genérico próprio, separado do app).
enum KeychainKey {
    static let service = "PokerPanel ggtool"
    static let account = "anthropic-api-key"

    #if canImport(Security)
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func load() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ key: String) throws {
        _ = SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(key.utf8)
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw EvalCommand.Failure("Keychain recusou a chave (OSStatus \(status))") }
    }

    static func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw EvalCommand.Failure("Keychain não apagou a chave (OSStatus \(status))")
        }
    }
    #else
    static func load() -> String? { nil }
    static func save(_ key: String) throws { throw EvalCommand.Failure("Keychain só existe no macOS; use ANTHROPIC_API_KEY") }
    static func delete() throws { throw EvalCommand.Failure("Keychain só existe no macOS") }
    #endif
}
