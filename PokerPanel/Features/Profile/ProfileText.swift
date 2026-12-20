import Foundation
import PokerCore

/// Textos do Perfil no idioma do app. O PokerCore só expõe os enums (`PlayerType`, `PlayerExperience`,
/// `ExperienceRequirement`); nomes e descrições ficam aqui, com o pt-BR no Localizable.xcstrings.
extension PlayerType {
    var localizedName: String {
        switch self {
        case .nit: String(localized: "Nit", comment: "Player type (poker jargon)")
        case .TAG: String(localized: "TAG", comment: "Player type: tight-aggressive")
        case .LAG: String(localized: "LAG", comment: "Player type: loose-aggressive")
        case .callingStation: String(localized: "Calling station", comment: "Player type: loose-passive")
        case .maniac: String(localized: "Maniac", comment: "Player type: hyper loose-aggressive")
        case .unknown: String(localized: "Undefined", comment: "Player type or level when there are not enough hands")
        }
    }

    var localizedSummary: String {
        switch self {
        case .nit:
            String(localized: "Tight and conservative. Plays few hands and rarely raises. Predictable and easy to exploit, but loses chips slowly.")
        case .TAG:
            String(localized: "Tight-aggressive. Plays fewer hands, but bets and raises aggressively when involved. The most profitable and consistent style at low stakes.")
        case .LAG:
            String(localized: "Loose-aggressive. Plays many hands and applies a lot of pressure. Can be very effective, but needs skill to avoid bleeding chips.")
        case .callingStation:
            String(localized: "Loose-passive. Plays too many hands and calls more than raises. Hard to bluff, but loses in the long run paying to see cards.")
        case .maniac:
            String(localized: "Extremely loose and aggressive: plays almost everything and raises nonstop. Wins big pots, but the style is not sustainable.")
        case .unknown:
            String(localized: "Not enough hands to classify yet.")
        }
    }
}

extension PlayerExperience {
    var localizedName: String {
        switch self {
        case .whale: String(localized: "Whale", comment: "Player level: weakest")
        case .fish: String(localized: "Fish", comment: "Player level")
        case .normal: String(localized: "Average", comment: "Player level: middle of the ladder")
        case .reg: String(localized: "Regular", comment: "Player level: solid winning player")
        case .shark: String(localized: "Shark", comment: "Player level: strongest")
        case .unknown: String(localized: "Undefined", comment: "Player type or level when there are not enough hands")
        }
    }

    var localizedSummary: String {
        switch self {
        case .whale: String(localized: "Very inexperienced: makes bad decisions often and is easy to exploit.")
        case .fish: String(localized: "Inexperienced: makes frequent mistakes and usually loses money.")
        case .normal: String(localized: "Understands the basics of the game and its strategies, with no clear edge.")
        case .reg: String(localized: "Solid: knows the strategies and plays well consistently.")
        case .shark: String(localized: "Advanced: wins consistently and exploits weaker players.")
        case .unknown: String(localized: "Not enough hands to assess yet.")
        }
    }
}

extension ExperienceRequirement {
    var localizedText: String {
        switch self {
        case let .moreHands(count):
            return String(localized: "Reach \(Format.integer(count)) hands in the window", comment: "Requirement for next level")
        case let .evBBPer100(value):
            let formatted = value.formatted(.number.precision(.fractionLength(0...1)))
            return String(localized: "EV bb/100 of at least \(formatted)", comment: "Requirement for next level")
        case .confidentWinner:
            return String(localized: "Positive win rate with statistical confidence (bigger sample or higher win rate)", comment: "Requirement for next level")
        case let .fixRedFlags(stats, count) where count >= stats.count:
            let names = stats.map(\.name).formatted(.list(type: .and))
            return String(localized: "Fix the red flags: \(names)", comment: "Requirement for next level; names are stat names")
        case let .fixRedFlags(stats, count):
            let names = stats.map(\.name).formatted(.list(type: .or))
            return String(localized: "Fix \(count) of these red flags: \(names)", comment: "Requirement for next level; count of red flags, then stat names")
        }
    }
}

extension LeakKey {
    /// Nome da métrica do leak (nomes de stats são jargão e não se traduzem).
    var metricName: String {
        switch self {
        case let .stat(stat, _): stat.name
        case .vpipPfrGap: "VPIP − PFR"
        case .other: ""
        }
    }

    func formatted(_ value: Double) -> String {
        if case let .stat(stat, _) = self, stat.kind == .ratio {
            return value.formatted(.number.precision(.fractionLength(2)))
        }
        return Format.percent(value)
    }
}

extension LeakProgress.Trend {
    var localizedName: String {
        switch self {
        case .resolved: String(localized: "Fixed", comment: "Leak progress: stat is back in the target range")
        case .improved: String(localized: "Improving", comment: "Leak progress")
        case .unchanged: String(localized: "No change", comment: "Leak progress")
        case .worsened: String(localized: "Getting worse", comment: "Leak progress")
        }
    }
}
