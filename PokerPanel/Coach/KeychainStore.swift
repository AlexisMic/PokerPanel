import Foundation
import Security

/// Chave da API no Keychain do usuário (nunca em UserDefaults nem em arquivo).
///
/// No macOS usa o Keychain de Data Protection (`kSecUseDataProtectionKeychain`): o acesso é pelo
/// keychain-access-group do app, não por uma ACL presa à assinatura do binário, então rebuilds não pedem
/// a senha do login. Uma chave que ainda esteja no keychain legado (versões anteriores) é migrada na primeira
/// leitura. Se o binário não tiver o entitlement que dá o access group (assinatura ad-hoc, "Sign to Run
/// Locally"), o Data Protection responde `errSecMissingEntitlement` e o store volta ao keychain legado.
enum KeychainStore {
    static let service = "com.alexismic.PokerPanel.anthropic"
    static let account = "api-key"

    enum KeychainError: Error, LocalizedError, Equatable {
        case status(OSStatus)
        var errorDescription: String? {
            if case let .status(code) = self {
                return (SecCopyErrorMessageString(code, nil) as String?) ?? String(localized: "Keychain error \(code)")
            }
            return nil
        }
    }

    #if os(macOS)
    private static let live = SecretStore(
        modern: SecItemBackend(service: service, account: account, dataProtection: true),
        legacy: SecItemBackend(service: service, account: account, dataProtection: false)
    )
    #else
    // No iOS só existe o Keychain de Data Protection: um "legado" apontaria para o mesmo item e o apagaria.
    private static let live = SecretStore(
        modern: SecItemBackend(service: service, account: account, dataProtection: true),
        legacy: NoSecretBackend()
    )
    #endif

    static func load() -> String? {
        live.load().flatMap { String(data: $0, encoding: .utf8) }
    }

    static func save(_ key: String) throws {
        try live.save(Data(key.trimmingCharacters(in: .whitespacesAndNewlines).utf8))
    }

    static func delete() {
        live.delete()
    }
}

/// Um item genérico do Keychain (um service + account). Erros carregam o `OSStatus`.
protocol SecretBackend: Sendable {
    /// `nil` quando o item não existe.
    func read() throws(KeychainStore.KeychainError) -> Data?
    func write(_ data: Data) throws(KeychainStore.KeychainError)
    func remove() throws(KeychainStore.KeychainError)
}

/// Regras de migração e fallback entre o Keychain de Data Protection e o legado, separadas do Security
/// para serem testáveis com backends em memória.
struct SecretStore: Sendable {
    let modern: any SecretBackend
    let legacy: any SecretBackend

    /// Sem o entitlement do access group o Data Protection não está disponível para este binário.
    static func isUnavailable(_ error: KeychainStore.KeychainError) -> Bool {
        error == .status(errSecMissingEntitlement)
    }

    func load() -> Data? {
        do {
            if let data = try modern.read() { return data }
        } catch {
            if Self.isUnavailable(error) { return try? legacy.read() }
            return nil
        }
        // Não está no Data Protection: migra do legado, se houver (esta leitura ainda pode pedir a senha uma vez).
        guard let data = try? legacy.read() else { return nil }
        do {
            try modern.write(data)
            try? legacy.remove()
        } catch {
            // Fica no legado; a próxima leitura tenta migrar de novo.
        }
        return data
    }

    func save(_ data: Data) throws(KeychainStore.KeychainError) {
        do {
            try modern.write(data)
        } catch {
            guard Self.isUnavailable(error) else { throw error }
            try legacy.write(data)
            return
        }
        // Uma cópia antiga no legado voltaria a ser migrada por cima da nova depois de um `delete`.
        try? legacy.remove()
    }

    func delete() {
        try? modern.remove()
        try? legacy.remove()
    }
}

/// Backend sem item (iOS, onde não há keychain legado).
struct NoSecretBackend: SecretBackend {
    func read() throws(KeychainStore.KeychainError) -> Data? { nil }
    func write(_ data: Data) throws(KeychainStore.KeychainError) {}
    func remove() throws(KeychainStore.KeychainError) {}
}

/// Backend real (`SecItem*`). `dataProtection` liga `kSecUseDataProtectionKeychain` (só tem efeito no macOS;
/// no iOS todo item já é de Data Protection).
struct SecItemBackend: SecretBackend {
    let service: String
    let account: String
    let dataProtection: Bool

    private var base: [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        #if os(macOS)
        // Sempre explícito: sem o atributo, SecItemDelete/Update no macOS alcançam também o Data Protection,
        // e o `legacy.remove()` da migração apagava a chave recém-gravada no keychain novo.
        query[kSecUseDataProtectionKeychain as String] = dataProtection
        #endif
        return query
    }

    func read() throws(KeychainStore.KeychainError) -> Data? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess: return item as? Data
        case errSecItemNotFound: return nil
        default: throw .status(status)
        }
    }

    func write(_ data: Data) throws(KeychainStore.KeychainError) {
        let update = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw .status(update) }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw .status(status) }
    }

    func remove() throws(KeychainStore.KeychainError) {
        let status = SecItemDelete(base as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw .status(status) }
    }
}
