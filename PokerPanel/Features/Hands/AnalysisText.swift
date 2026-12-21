import Foundation
import PokerCore
import SwiftUI

/// Frases da análise por street no idioma do app. O PokerCore só devolve enums e números (`HandAnalysis`).
enum AnalysisText {
    static func verdict(_ verdict: HandAnalysis.Verdict) -> String {
        switch verdict {
        case .good: String(localized: "Good", comment: "Hand analysis verdict")
        case .fine: String(localized: "OK", comment: "Hand analysis verdict")
        case .questionable: String(localized: "Questionable", comment: "Hand analysis verdict")
        case .mistake: String(localized: "Mistake", comment: "Hand analysis verdict")
        }
    }

    static func color(_ verdict: HandAnalysis.Verdict?) -> Color {
        switch verdict {
        case .good: .green
        case .fine: .teal
        case .questionable: .orange
        case .mistake: .red
        case nil: .secondary
        }
    }

    static func symbol(_ verdict: HandAnalysis.Verdict?) -> String {
        switch verdict {
        case .good: "checkmark.circle.fill"
        case .fine: "circle.fill"
        case .questionable: "exclamationmark.triangle.fill"
        case .mistake: "xmark.octagon.fill"
        case nil: "info.circle"
        }
    }

    /// Frase que explica o veredito, com os números da decisão.
    static func reason(_ decision: HandAnalysis.Decision) -> String? {
        guard let reason = decision.reason else { return nil }
        let equity = Format.percent(decision.equityVsRange)
        let needed = Format.percent(decision.notes.lazy.compactMap { if case let .potOdds(n) = $0 { n } else { nil } }.first)
        switch reason {
        case .inRange:
            return String(localized: "Within the reference range for this spot.")
        case .borderline:
            return String(localized: "Borderline hand: both playing and folding are fine here.")
        case .tooLoose:
            return String(localized: "Outside the reference range: the standard play is to fold.")
        case .tooTight:
            return String(localized: "This hand is in the core of the range: folding it gives up value.")
        case .wrongAction:
            return String(localized: "The reference range doesn't use this action here (limp, or flat from the SB): raise or fold.")
        case .callWithOdds:
            return String(localized: "Call with the right price: \(equity) equity vs \(needed) needed.")
        case .callCloseToOdds:
            return String(localized: "A bit below the price (\(equity) vs \(needed) needed), acceptable with implied odds.")
        case .callWithoutOdds:
            return String(localized: "Call without the price: \(equity) equity vs \(needed) needed.")
        case .foldWithoutOdds:
            return String(localized: "Fold without the price: \(equity) equity vs \(needed) needed.")
        case .foldWithEquity:
            return String(localized: "Fold with enough equity to call: \(equity) vs \(needed) needed.")
        case .foldStrongHand:
            return String(localized: "Fold with two pair or better while getting the price (\(equity) vs \(needed) needed).")
        case .valueRaise:
            return String(localized: "Raise for value: \(equity) equity against the estimated range.")
        case .valueBet:
            return String(localized: "Bet for value: \(equity) equity against the estimated range.")
        case .semiBluffRaise, .semiBluffBet:
            return String(localized: "Semi-bluff with a strong draw (\(equity) equity).")
        case .bluffRaise, .bluffBet:
            return String(localized: "Bluff with \(equity) equity: it only works if villain folds often.")
        case .thinBet:
            return decision.street == .river && decision.verdict == .questionable
                ? String(localized: "Thin river bet: \(equity) equity, worse hands rarely call.")
                : String(localized: "Thin bet: \(equity) equity against the estimated range.")
        case .checkBehindStrong:
            return String(localized: "Checked behind on the river with \(equity) equity: a value bet was likely missed.")
        }
    }

    static func role(_ role: HandAnalysis.Role) -> String {
        switch role {
        case .open: String(localized: "Open raise")
        case .isoRaise: String(localized: "Iso-raise")
        case .threeBet: String(localized: "3-bet")
        case .fourBet: String(localized: "4-bet")
        case .cbet: String(localized: "C-bet")
        case .donkBet: String(localized: "Donk bet")
        case .checkRaise: String(localized: "Check-raise")
        case .probeBet: String(localized: "Probe bet")
        case .barrel: String(localized: "Barrel")
        case .stab: String(localized: "Bet after checks")
        }
    }

    static func made(_ made: HandStrength.Made) -> String {
        switch made {
        case .nothing: String(localized: "No made hand")
        case .bottomPair: String(localized: "Bottom pair")
        case .middlePair: String(localized: "Middle pair")
        case .topPairWeakKicker: String(localized: "Top pair, weak kicker")
        case .topPair: String(localized: "Top pair, good kicker")
        case .overpair: String(localized: "Overpair")
        case .twoPair: String(localized: "Two pair")
        case .set: String(localized: "Set")
        case .trips: String(localized: "Trips")
        case .straight: String(localized: "Straight")
        case .flush: String(localized: "Flush")
        case .fullHouse: String(localized: "Full house")
        case .quads: String(localized: "Quads")
        case .straightFlush: String(localized: "Straight flush")
        }
    }

    static func draw(_ draw: HandStrength.Draw) -> String {
        switch draw {
        case .flushDraw: String(localized: "flush draw")
        case .openEnded: String(localized: "open-ended straight draw")
        case .gutshot: String(localized: "gutshot")
        }
    }

    static func strength(_ strength: HandStrength) -> String {
        let draws = HandStrength.Draw.allCases.filter(strength.draws.contains).map(draw)
        guard !draws.isEmpty else { return made(strength.made) }
        if strength.made == .nothing { return draws.formatted(.list(type: .and)).capitalizedFirst }
        return ([made(strength.made)] + draws).joined(separator: " + ")
    }

    static func expected(_ expected: PreflopCheck.Expected) -> String {
        switch expected {
        case .raise: String(localized: "raise", comment: "Expected preflop action")
        case .threeBet: String(localized: "3-bet", comment: "Expected preflop action")
        case .call: String(localized: "call", comment: "Expected preflop action")
        case .fold: String(localized: "fold", comment: "Expected preflop action")
        case .mixed: String(localized: "mixed (any reasonable action)", comment: "Expected preflop action")
        }
    }

    /// "RFI UTG" / "BB vs CO" no idioma do app.
    static func spot(_ check: PreflopCheck) -> String {
        switch check.spot {
        case .rfi: String(localized: "Unopened pot, \(check.position.rawValue)", comment: "Preflop spot: first to enter from position")
        case .vsOpen: String(localized: "\(check.position.rawValue) vs \(check.opener?.rawValue ?? "?") open", comment: "Preflop spot: hero position vs opener position")
        }
    }

    /// Uma linha de fato da decisão (as que não são o veredito).
    static func fact(_ note: HandAnalysis.Note) -> String? {
        switch note {
        case let .preflop(check):
            return String(localized: "\(spot(check)) · \(check.hand) · reference: \(expected(check.expected))")
        case .preflopNotCovered:
            return String(localized: "Preflop spot outside the reference ranges (limped pot, facing a 3-bet, straddle or stack outside 60–200 bb).")
        case let .strength(value):
            return Self.strength(value)
        case let .potOdds(needed):
            return String(localized: "Price: needs \(Format.percent(needed)) equity to call")
        case let .betSize(fraction):
            return String(localized: "Size: \(Format.percent(fraction)) of the pot")
        case let .equityVsRange(equity, opponents):
            return opponents > 1
                ? String(localized: "Equity vs estimated ranges (\(opponents) players): \(Format.percent(equity))")
                : String(localized: "Equity vs estimated range: \(Format.percent(equity))")
        case let .equityVsShown(equity):
            return String(localized: "Against the cards shown at showdown: \(Format.percent(equity))")
        case .role:
            return nil
        }
    }

    static func preflopCheck(_ decision: HandAnalysis.Decision) -> PreflopCheck? {
        decision.notes.lazy.compactMap { if case let .preflop(check) = $0 { check } else { nil } }.first
    }

    static func roleOf(_ decision: HandAnalysis.Decision) -> HandAnalysis.Role? {
        decision.notes.lazy.compactMap { if case let .role(role) = $0 { role } else { nil } }.first
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
