import Foundation
import Testing
@testable import PokerPanel

@Suite("Idioma do app")
struct AppLanguageTests {
    private static func store() -> (AppLanguageStore, () -> Void) {
        let suite = "PokerPanelLanguage-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (AppLanguageStore(defaults: defaults, domain: suite), { defaults.removePersistentDomain(forName: suite) })
    }

    @Test func padraoEhSistema() {
        let (store, cleanup) = Self.store()
        defer { cleanup() }
        #expect(store.selection == .system)
    }

    @Test func gravaELeAppleLanguages() {
        let (store, cleanup) = Self.store()
        defer { cleanup() }
        store.selection = .portuguese
        #expect(store.defaults.persistentDomain(forName: store.domain)?["AppleLanguages"] as? [String] == ["pt-BR"])
        #expect(store.selection == .portuguese)
        store.selection = .english
        #expect(store.selection == .english)
        store.selection = .system
        #expect(store.defaults.persistentDomain(forName: store.domain)?["AppleLanguages"] == nil)
        #expect(store.selection == .system)
    }

    @Test func escolhaFeitaNosAjustesDoSistema() {
        let (store, cleanup) = Self.store()
        defer { cleanup() }
        // Ajustes do Sistema grava com região ("pt-PT", "en-GB"): conta como o idioma que temos.
        store.defaults.set(["pt-PT"], forKey: "AppleLanguages")
        #expect(store.selection == .portuguese)
        store.defaults.set(["en-GB"], forKey: "AppleLanguages")
        #expect(store.selection == .english)
        store.defaults.set(["fr-FR"], forKey: "AppleLanguages")
        #expect(store.selection == .system)
    }

    @Test func idiomaEfetivo() {
        #expect(AppLanguageStore.effective(.system, systemPreferred: ["pt-PT", "en"]) == .portuguese)
        #expect(AppLanguageStore.effective(.system, systemPreferred: ["fr"]) == .english)
        #expect(AppLanguageStore.effective(.english, systemPreferred: ["pt-BR"]) == .english)
        #expect(AppLanguageStore.effective(.portuguese, systemPreferred: ["en"]) == .portuguese)
    }
}
