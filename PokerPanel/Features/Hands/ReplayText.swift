import Foundation
import PokerCore

/// Frases do replayer no idioma do app. O PokerCore só descreve o evento (`HandReplay.Event`).
enum ReplayText {
    /// `money` formata valores (dólar por padrão; o replayer pode passar big blinds). `name` troca o nome do
    /// jogador no pagamento (os arquivos compartilhados usam a posição).
    static func caption(_ event: HandReplay.Event, money: (Cents) -> String = Format.money,
                        name: (String) -> String = { $0 }) -> String {
        switch event {
        case .blinds:
            return String(localized: "Blinds", comment: "Replayer: first step, blinds posted")
        case let .street(street, cards):
            return ([streetName(street)] + cards.map(\.description)).joined(separator: " ")
        case let .action(action):
            return describe(action, money: money)
        case let .showdown(boards):
            return boards > 1
                ? String(localized: "Showdown (\(boards) boards)", comment: "Replayer: run it twice/three times")
                : String(localized: "Showdown", comment: "Replayer step")
        case let .payout(payouts, fees):
            let winners = payouts
                .map { String(localized: "\(name($0.player)) wins \(money($0.amount))", comment: "Replayer payout: player wins amount") }
                .formatted(.list(type: .and))
            guard fees.value > 0 else { return winners }
            return String(localized: "\(winners) · fees \(money(fees))", comment: "Replayer payout followed by rake/jackpot")
        }
    }

    static func streetName(_ street: Street) -> String {
        switch street {
        case .preflop: String(localized: "Preflop")
        case .flop: String(localized: "Flop")
        case .turn: String(localized: "Turn")
        case .river: String(localized: "River")
        }
    }

    static func describe(_ action: Action, money: (Cents) -> String = Format.money) -> String {
        let player = action.player
        let amount = money(action.amount)
        switch (action.kind, action.isAllIn) {
        case (.fold, _):
            return String(localized: "\(player) folds")
        case (.check, _):
            return String(localized: "\(player) checks")
        case (.call, false):
            return String(localized: "\(player) calls \(amount)")
        case (.call, true):
            return String(localized: "\(player) calls \(amount) (all-in)")
        case (.bet, false):
            return String(localized: "\(player) bets \(amount)")
        case (.bet, true):
            return String(localized: "\(player) bets \(amount) (all-in)")
        case (.raise, let allIn):
            let total = money(action.toAmount ?? action.amount)
            return allIn
                ? String(localized: "\(player) raises to \(total) (all-in)")
                : String(localized: "\(player) raises to \(total)")
        }
    }
}

extension ParseWarning {
    /// Aviso do parser para o relatório de importação, no idioma do app.
    var localizedDescription: String {
        let text: String = switch kind {
        case let .unknownLine(line): String(localized: "unknown line: \(line)")
        case let .potMismatch(contributed, totalPot):
            String(localized: "contributions \(contributed.description) ≠ total pot \(totalPot.description)")
        case let .collectedMismatch(expected, collected):
            String(localized: "net pot \(expected.description) ≠ collected \(collected.description)")
        case .missingHero: String(localized: "Hero was not dealt in")
        case let .invalidValue(value): String(localized: "invalid value: \(value)")
        }
        guard let line else { return text }
        return String(localized: "line \(line): \(text)", comment: "Parser warning prefixed with the line number in the hand")
    }
}
