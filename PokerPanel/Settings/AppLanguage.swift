import Foundation
#if os(macOS)
import AppKit
#endif

/// Idioma do app escolhido nos Ajustes. Grava `AppleLanguages` no domínio do app, a mesma chave que
/// Ajustes do Sistema → Idioma e Região → Aplicativos usa; então as duas telas ficam em sincronia.
/// O Foundation só lê essa chave na abertura do app: a troca vale ao reabrir.
enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case english = "en"
    case portuguese = "pt-BR"

    var id: Self { self }

    /// Nome de cada idioma no próprio idioma (padrão da Apple), exceto "Sistema", que é traduzido.
    var label: String {
        switch self {
        case .system: String(localized: "System")
        case .english: "English"
        case .portuguese: "Português (Brasil)"
        }
    }
}

struct AppLanguageStore {
    static let key = "AppleLanguages"

    let defaults: UserDefaults
    /// Domínio persistente do app (sem os idiomas globais do sistema, que também aparecem em `defaults`).
    let domain: String

    init(defaults: UserDefaults = .standard, domain: String = Bundle.main.bundleIdentifier ?? "com.alexismic.PokerPanel") {
        self.defaults = defaults
        self.domain = domain
    }

    var selection: AppLanguage {
        get {
            let languages = defaults.persistentDomain(forName: domain)?[Self.key] as? [String]
            guard let first = languages?.first?.lowercased() else { return .system }
            if first.hasPrefix("pt") { return .portuguese }
            if first.hasPrefix("en") { return .english }
            return .system
        }
        nonmutating set {
            switch newValue {
            case .system: defaults.removeObject(forKey: Self.key)
            case .english, .portuguese: defaults.set([newValue.rawValue], forKey: Self.key)
            }
        }
    }

    /// Idioma em que esta execução do app está (en ou pt-BR).
    static var running: AppLanguage {
        Bundle.main.preferredLocalizations.first?.lowercased().hasPrefix("pt") == true ? .portuguese : .english
    }

    /// Idiomas do sistema sem a escolha do app. `Locale.preferredLanguages` já vem com o `AppleLanguages` do app
    /// aplicado na abertura, então "Sistema" seria calculado errado depois de uma troca.
    static var systemLanguages: [String] {
        UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?[key] as? [String]
            ?? Locale.preferredLanguages
    }

    /// Idioma que o app vai usar na próxima abertura, dada a escolha e os idiomas preferidos do sistema.
    static func effective(_ selection: AppLanguage, systemPreferred: [String] = systemLanguages) -> AppLanguage {
        switch selection {
        case .english, .portuguese: selection
        case .system: systemPreferred.first?.lowercased().hasPrefix("pt") == true ? .portuguese : .english
        }
    }
}

#if os(macOS)
/// Abre uma nova instância do app e fecha esta (para aplicar o idioma).
enum AppRelauncher {
    @MainActor
    static func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            guard error == nil else { return }
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }
}
#endif
