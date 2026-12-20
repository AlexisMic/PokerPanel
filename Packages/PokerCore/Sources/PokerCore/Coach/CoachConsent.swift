import Foundation

/// Permissão do usuário para enviar dados ao coach (Anthropic). Exigida pela diretriz 5.1.2(i) da App Store:
/// o app diz o que vai, para quem, e só envia depois do aceite.
///
/// A versão sobe quando o export passa a levar uma categoria nova de dado. Um aceite de versão antiga deixa de
/// valer e a tela de consentimento volta a aparecer. Dados derivados das mesmas mãos (ranges, por exemplo) não
/// contam como categoria nova.
public struct CoachConsent: Codable, Hashable, Sendable {
    /// Categorias de dado que vão no `CoachExport`. A UI traduz cada uma; aqui não há texto de interface.
    public enum DataCategory: String, CaseIterable, Sendable {
        /// Stats agregadas, resultado real e ajustado por EV, resultado por posição.
        case aggregateStats
        /// Até 15 mãos-chave: cartas do Hero, posição, ações em bb, cartas mostradas e resultado.
        case keyHands
        /// Tipo e nível do jogador calculados pelo app.
        case profile
        /// Leaks da análise anterior, com o valor da stat naquela época.
        case previousLeaks
    }

    /// O que nunca vai no export. Coberto por teste (`CoachConsentTests`).
    public enum ExcludedData: String, CaseIterable, Sendable {
        /// O texto do hand history.
        case rawHandHistory
        /// Nome de usuário do Hero no site.
        case heroScreenName
        /// Nomes (hashes) dos oponentes: aparecem só pela posição.
        case opponentNames
        /// Valores em dinheiro por mão (as mãos vão em big blinds).
        case perHandMoney
    }

    /// Versão do texto de consentimento em vigor.
    public static let currentVersion = 1

    /// Categorias cobertas pela versão atual.
    public static let categories: [DataCategory] = DataCategory.allCases

    public let version: Int
    public let acceptedAt: Date

    public init(version: Int = CoachConsent.currentVersion, acceptedAt: Date) {
        self.version = version
        self.acceptedAt = acceptedAt
    }

    /// O aceite vale para a versão atual.
    public var isCurrent: Bool { version >= Self.currentVersion }

    /// Pode enviar ao coach? Sem aceite ou com aceite de versão antiga, não.
    public static func allowsSending(_ consent: CoachConsent?) -> Bool {
        consent?.isCurrent == true
    }

    // MARK: Armazenamento

    /// Chave no `UserDefaults`. Local ao aparelho, fora do iCloud: cada aparelho pede o aceite uma vez.
    public static let defaultsKey = "coachConsent"

    /// Lê o aceite salvo. Dado corrompido conta como sem aceite.
    public static func load(from defaults: UserDefaults) -> CoachConsent? {
        guard let data = defaults.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(CoachConsent.self, from: data)
    }

    public func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    public static func revoke(in defaults: UserDefaults) {
        defaults.removeObject(forKey: defaultsKey)
    }
}
