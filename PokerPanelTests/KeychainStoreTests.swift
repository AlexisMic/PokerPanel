import Foundation
import Security
import Testing
@testable import PokerPanel

/// Backend em memória; `failure` faz toda operação falhar com aquele status.
final class MemoryBackend: SecretBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Data?
    private let failure: OSStatus?
    private(set) var writes = 0

    init(_ stored: String? = nil, failure: OSStatus? = nil) {
        self.stored = stored.map { Data($0.utf8) }
        self.failure = failure
    }

    var value: String? { lock.withLock { stored.map { String(decoding: $0, as: UTF8.self) } } }

    func read() throws(KeychainStore.KeychainError) -> Data? {
        if let failure { throw .status(failure) }
        return lock.withLock { stored }
    }

    func write(_ data: Data) throws(KeychainStore.KeychainError) {
        if let failure { throw .status(failure) }
        lock.withLock { stored = data; writes += 1 }
    }

    func remove() throws(KeychainStore.KeychainError) {
        if let failure { throw .status(failure) }
        lock.withLock { stored = nil }
    }
}

@Suite("Keychain da chave da API")
struct KeychainStoreTests {
    private func text(_ data: Data?) -> String? { data.map { String(decoding: $0, as: UTF8.self) } }

    @Test func leDoDataProtectionSemTocarNoLegado() {
        let modern = MemoryBackend("nova"), legacy = MemoryBackend("velha")
        #expect(text(SecretStore(modern: modern, legacy: legacy).load()) == "nova")
        #expect(legacy.value == "velha")
    }

    @Test func migraChaveDoLegadoSemPerder() {
        let modern = MemoryBackend(), legacy = MemoryBackend("sk-ant-api-legada")
        let store = SecretStore(modern: modern, legacy: legacy)
        #expect(text(store.load()) == "sk-ant-api-legada")
        #expect(modern.value == "sk-ant-api-legada")
        #expect(legacy.value == nil)
        // Segunda leitura já vem do Data Protection.
        #expect(text(store.load()) == "sk-ant-api-legada")
        #expect(modern.writes == 1)
    }

    @Test func migracaoQueFalhaMantemOLegado() {
        let modern = FailingWriteBackend(), legacy = MemoryBackend("legada")
        #expect(text(SecretStore(modern: modern, legacy: legacy).load()) == "legada")
        #expect(legacy.value == "legada")
    }

    @Test func semEntitlementUsaOLegado() throws {
        let modern = MemoryBackend(failure: errSecMissingEntitlement), legacy = MemoryBackend()
        let store = SecretStore(modern: modern, legacy: legacy)
        try store.save(Data("chave".utf8))
        #expect(legacy.value == "chave")
        #expect(text(store.load()) == "chave")
        store.delete()
        #expect(legacy.value == nil)
    }

    @Test func outroErroDoDataProtectionNaoCaiNoLegado() {
        let modern = MemoryBackend(failure: errSecInteractionNotAllowed), legacy = MemoryBackend()
        let store = SecretStore(modern: modern, legacy: legacy)
        #expect(throws: KeychainStore.KeychainError.status(errSecInteractionNotAllowed)) {
            try store.save(Data("chave".utf8))
        }
        #expect(legacy.value == nil)
        #expect(store.load() == nil)
    }

    @Test func salvarApagaCopiaLegadaEDeleteLimpaOsDois() throws {
        let modern = MemoryBackend(), legacy = MemoryBackend("velha")
        let store = SecretStore(modern: modern, legacy: legacy)
        try store.save(Data("nova".utf8))
        #expect(modern.value == "nova")
        #expect(legacy.value == nil)
        store.delete()
        #expect(store.load() == nil)
    }

    #if os(macOS)
    /// Contra o Keychain real, num item descartável: com o access group (Team escolhido em Signing) o Data
    /// Protection grava e lê; com "Sign to Run Locally" responde errSecMissingEntitlement. Os dois são válidos aqui.
    @Test func dataProtectionRealGravaOuRecusaPorEntitlement() throws {
        let backend = SecItemBackend(service: "com.alexismic.PokerPanel.tests.\(UUID().uuidString)", account: "probe",
                                     dataProtection: true)
        do {
            try backend.write(Data("probe".utf8))
        } catch {
            #expect(SecretStore.isUnavailable(error), "status inesperado: \(error)")
            print("Data Protection Keychain indisponível neste build: \(error)")
            return
        }
        defer { try? backend.remove() }
        let read = try backend.read()
        #expect(text(read) == "probe")
        print("Data Protection Keychain disponível neste build")
    }

    /// Regressão: o delete do legado sem `kSecUseDataProtectionKeychain: false` apagava também o item do Data
    /// Protection, e a chave sumia logo depois da migração ou de salvar nos Ajustes.
    @Test func removerDoLegadoNaoApagaODataProtection() throws {
        let service = "com.alexismic.PokerPanel.tests.\(UUID().uuidString)"
        let modern = SecItemBackend(service: service, account: "probe", dataProtection: true)
        let legacy = SecItemBackend(service: service, account: "probe", dataProtection: false)
        do {
            try modern.write(Data("nova".utf8))
        } catch {
            #expect(SecretStore.isUnavailable(error), "status inesperado: \(error)")
            return // build sem Team: não há Data Protection para testar
        }
        defer { try? modern.remove() }
        try legacy.remove()
        let read = try modern.read()
        #expect(text(read) == "nova")

        // O caminho completo: migração de um item legado e depois save.
        try modern.remove()
        try legacy.write(Data("legada".utf8))
        defer { try? legacy.remove() }
        let store = SecretStore(modern: modern, legacy: legacy)
        #expect(text(store.load()) == "legada")
        let migrated = try modern.read()
        #expect(text(migrated) == "legada")
        let leftover = try legacy.read()
        #expect(leftover == nil)
        try store.save(Data("salva".utf8))
        #expect(text(store.load()) == "salva")
        let saved = try modern.read()
        #expect(text(saved) == "salva")
    }
    #endif
}

/// Lê "nada" e recusa gravar: simula uma migração que falha no meio.
struct FailingWriteBackend: SecretBackend {
    func read() throws(KeychainStore.KeychainError) -> Data? { nil }
    func write(_ data: Data) throws(KeychainStore.KeychainError) { throw .status(errSecIO) }
    func remove() throws(KeychainStore.KeychainError) {}
}
