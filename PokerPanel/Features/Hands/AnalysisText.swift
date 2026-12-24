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

    /// Veredito com o peso do erro e, quando dá para estimar, o custo: "Minor mistake · −2.1 bb".
    static func verdict(of decision: HandAnalysis.Decision) -> String? {
        guard let verdict = decision.verdict else { return nil }
        let name = switch decision.severity {
        case .minor: String(localized: "Minor mistake", comment: "Hand analysis verdict: loses less than 3 bb")
        case .severe: String(localized: "Serious mistake", comment: "Hand analysis verdict: loses more than 10 bb")
        case .moderate, nil: Self.verdict(verdict)
        }
        guard verdict >= .questionable, let loss = decision.evLossBB, loss >= 0.05 else { return name }
        return "\(name) · −\(Format.decimal(loss)) bb"
    }

    /// Veredito só do tamanho: "On target", "A bit small", "Too big · −1.8 bb".
    static func verdict(of sizing: SizingRead) -> String {
        let name = switch (sizing.verdict, sizing.direction) {
        case (.good, _), (_, .onTarget): String(localized: "On target", comment: "Verdict on a bet size")
        case (.fine, .tooSmall): String(localized: "A bit small", comment: "Verdict on a bet size")
        case (.fine, .tooBig): String(localized: "A bit big", comment: "Verdict on a bet size")
        case (_, .tooSmall): String(localized: "Too small", comment: "Verdict on a bet size")
        case (_, .tooBig): String(localized: "Too big", comment: "Verdict on a bet size")
        }
        guard sizing.verdict >= .questionable, let loss = sizing.evLossBB, loss >= 0.05 else { return name }
        return "\(name) · −\(Format.decimal(loss)) bb"
    }

    /// Qual seria o tamanho certo, e de onde vem essa conta.
    static func reason(_ sizing: SizingRead, bigBlind: Cents, amount: ReplayAmount, villain: VillainStyle = .gto) -> String {
        switch sizing.basis {
        case .solver where sizing.direction == .onTarget && villain != .gto:
            return String(localized: "Size: right against this opponent.")
        case let .solver(best, loss):
            return sizing.direction == .onTarget
                ? String(localized: "Size: in line with GTO for the estimated ranges.")
                : String(localized: "Size: among bets and raises, the best is \(choice(best, amount: amount)); this one loses \(Format.decimal(loss)) bb on average against it.")
        case let .bigBlinds(range):
            let low = amount(Cents(Int64((range.lowerBound * Double(bigBlind.value)).rounded())))
            let high = amount(Cents(Int64((range.upperBound * Double(bigBlind.value)).rounded())))
            return low == high ? String(localized: "Size: the approximate reference is \(low).")
                : String(localized: "Size: the approximate reference is \(low) to \(high).")
        case let .potFraction(range):
            return String(localized: "Size: the approximate reference is \(Format.percent(range.lowerBound)) to \(Format.percent(range.upperBound)) of the pot.")
        case .allIn where sizing.direction == .onTarget:
            return String(localized: "Size: all-in is right for this stack (approximate reference).")
        case .allIn:
            return String(localized: "Size: with this stack, the approximate reference is all-in.")
        }
    }

    /// Avisa quando o veredito da ação não vem do solver.
    static func basis(_ basis: HandAnalysis.Basis) -> String? {
        switch basis {
        case .solver: nil
        case .referenceRange: String(localized: "Action judged by the reference range, not by a solver.")
        case .approximate: String(localized: "Action judged by an approximate reference, not by GTO.")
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
        let equity = Format.percent(decision.priceEquity)
        let needed = Format.percent(decision.potOdds)
        let loss = Format.decimal(decision.evLossBB)
        let exploits = decision.gto.map { $0.villain != .gto } ?? false
        switch reason {
        case .versusProfile:
            if decision.verdict == .good {
                return decision.action.kind == .call
                    ? String(localized: "Good call against this opponent's range (approximate).")
                    : String(localized: "Good fold against this opponent's range (approximate).")
            }
            return decision.action.kind == .call
                ? String(localized: "Against this opponent's range, calling loses about \(loss) bb compared with folding (approximate).")
                : String(localized: "Against this opponent's range, folding gives up about \(loss) bb compared with calling (approximate).")
        case .gtoFollows where exploits:
            return String(localized: "Best play against this opponent.")
        case .gtoSmallLoss where exploits && decision.sizing != nil:
            return String(localized: "Close to the best play against this opponent: even with the best size, this action loses \(loss) bb on average.")
        case .gtoLoss where exploits && decision.sizing != nil:
            return String(localized: "There is a better play against this opponent: even with the best size, this action loses \(loss) bb on average.")
        case .gtoSmallLoss where exploits:
            return String(localized: "Close to the best play against this opponent: loses \(loss) bb on average.")
        case .gtoLoss where exploits:
            return String(localized: "There is a better play against this opponent: this one loses \(loss) bb on average.")
        case .inRange:
            return String(localized: "Within the reference range for this spot.")
        case .borderline:
            return String(localized: "Borderline hand: both playing and folding are fine here.")
        case .tooLoose where decision.basis == .approximate:
            return String(localized: "Outside the approximate reference for this action.")
        case .tooLoose:
            return String(localized: "Outside the reference range: the standard play is to fold.")
        case .tooTight:
            return String(localized: "This hand is in the core of the range: folding it gives up value.")
        case .wrongAction:
            return String(localized: "The reference range doesn't use this action here (limp, or flat from the SB): raise or fold.")
        case .callWithOdds:
            return String(localized: "Call with the right price: \(equity) equity vs \(needed) needed.")
        case .callCloseToOdds:
            return String(localized: "A bit below the price (\(equity) vs \(needed) needed), within the margin of the estimate.")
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
        case .bluffRaise where decision.verdict == .questionable, .bluffBet where decision.verdict == .questionable:
            return String(localized: "Bluff with \(equity) equity and no strong draw: this many opponents rarely all fold.")
        case .bluffRaise, .bluffBet:
            return String(localized: "Bluff with \(equity) equity: it only works if villain folds often.")
        case .thinBet:
            return decision.street == .river && decision.verdict == .questionable
                ? String(localized: "Thin river bet: \(equity) equity, worse hands rarely call.")
                : String(localized: "Thin bet: \(equity) equity against the estimated range.")
        case .checkBehindStrong:
            return String(localized: "Checked behind with \(equity) equity: a value bet was likely missed.")
        case .checkWithValue:
            return String(localized: "Check with \(equity) equity: betting for value was also an option.")
        case .checkStandard:
            return String(localized: "Standard check: \(equity) equity isn't enough to bet for value.")
        case .missedRaise:
            return String(localized: "This hand wins more by raising the limpers.")
        case .freeCheck:
            return String(localized: "Free flop from the big blind: checking is standard with this hand.")
        case .gtoFollows:
            return String(localized: "Matches GTO for the estimated ranges.")
        // Com o tamanho julgado à parte, a frase diz que esta perda é só da ação.
        case .gtoSmallLoss where decision.sizing != nil:
            return String(localized: "Close to GTO: even with the best size, this action loses \(Format.decimal(decision.evLossBB)) bb on average against the best option.")
        case .gtoLoss where decision.sizing != nil:
            return String(localized: "Away from GTO: even with the best size, this action loses \(Format.decimal(decision.evLossBB)) bb on average against the best option.")
        case .gtoSmallLoss:
            return String(localized: "Close to GTO: loses \(Format.decimal(decision.evLossBB)) bb on average against the best option.")
        case .gtoLoss:
            return String(localized: "Away from GTO: loses \(Format.decimal(decision.evLossBB)) bb on average against the best option.")
        }
    }

    /// Uma opção do solver: "check", "bet 5.5 bb".
    static func choice(_ choice: GTORead.Choice, amount: ReplayAmount) -> String {
        switch choice {
        case .fold: String(localized: "fold", comment: "Solver option")
        case .check: String(localized: "check", comment: "Solver option")
        case .call: String(localized: "call", comment: "Solver option")
        case let .bet(to): String(localized: "bet \(amount(to))", comment: "Solver option, with the amount")
        case let .raise(to): String(localized: "raise to \(amount(to))", comment: "Solver option, with the amount")
        case .allIn: String(localized: "all-in", comment: "Solver option")
        }
    }

    /// Estratégia do equilíbrio com a mão do Hero: "GTO: check 35% · bet 21.7 bb 45%". Opções abaixo de 1% ficam de fora.
    /// Contra um perfil, a melhor opção e quanto as outras perdem para ela: "Best: call · fold (−12.3 bb)".
    static func strategy(_ gto: GTORead, amount: ReplayAmount) -> String {
        if gto.villain != .gto {
            let best = gto.best
            let others = gto.options.filter { $0 != best }.sorted { $0.ev > $1.ev }
                .map { "\(choice($0.choice, amount: amount)) (−\(Format.decimal(best.ev - $0.ev)) bb)" }
            let options = ([choice(best.choice, amount: amount)] + others).joined(separator: " · ")
            return String(localized: "Best: \(options)", comment: "Best option against an opponent profile, then the others with how much they lose")
        }
        let options = gto.options.filter { $0.frequency >= 0.01 }.sorted { $0.frequency > $1.frequency }
            .map { "\(choice($0.choice, amount: amount)) \($0.frequency.formatted(.percent.precision(.fractionLength(0))))" }
            .joined(separator: " · ")
        return String(localized: "GTO: \(options)", comment: "Solver strategy: actions with their frequencies")
    }

    /// Aviso de que o oponente fez algo que o equilíbrio quase não faz, e o range depois disso vale pouco.
    static func rarePlay(_ gto: GTORead) -> String? {
        guard gto.isVillainPlayRare else { return nil }
        if gto.villain != .gto {
            return String(localized: "An opponent with this profile makes this play only \(Format.percent(gto.villainFrequency)) of the time: the range after it, and the equity, are less reliable.")
        }
        return String(localized: "The solver makes the opponent's play here only \(Format.percent(gto.villainFrequency)) of the time: the range after it, and the equity, are less reliable.")
    }

    static func name(_ style: VillainStyle) -> String {
        switch style {
        case .gto: String(localized: "GTO", comment: "Opponent profile: plays the equilibrium")
        case .nit: PlayerType.nit.localizedName
        case .tag: PlayerType.TAG.localizedName
        case .lag: PlayerType.LAG.localizedName
        case .fish: String(localized: "Passive fish", comment: "Opponent profile: loose-passive")
        case .maniac: PlayerType.maniac.localizedName
        }
    }

    /// Como o perfil joga, em relação à referência.
    static func summary(_ style: VillainStyle) -> String {
        switch style {
        case .gto: String(localized: "Estimated reference ranges and balanced play after the flop. Same as the official verdict.")
        case .nit: String(localized: "Plays few hands, rarely bluffs and folds more than it should.")
        case .tag: String(localized: "Close to the reference: slightly tighter, bets a bit more and rarely bluff-raises.")
        case .lag: String(localized: "Opens and 3-bets wider, bets and bluffs more.")
        case .fish: String(localized: "Calls too much before and after the flop, rarely raises or bluffs.")
        case .maniac: String(localized: "Plays almost everything, raises and bluffs far too often.")
        }
    }

    /// O que tem que ser verdade para o call no river dar lucro, e as estimativas ao lado.
    static func turningPoint(_ point: HandAnalysis.TurningPoint, official: HandAnalysis.TurningPoint?) -> String {
        let needed = Format.percent(point.needed), estimated = Format.percent(point.estimated)
        guard let official else {
            return String(localized: "Turning point: the call makes money if the opponent has a worse hand (bluffs included) more than \(needed) of the time. Estimate here: \(estimated).")
        }
        return String(localized: "Turning point: the call makes money if the opponent has a worse hand (bluffs included) more than \(needed) of the time. Estimate here: \(estimated); in the official analysis: \(Format.percent(official.estimated)).")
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
        case let .potOdds(needed, afterRake):
            return afterRake
                ? String(localized: "Price after rake: needs \(Format.percent(needed)) equity to call")
                : String(localized: "Price: needs \(Format.percent(needed)) equity to call")
        case let .betSize(fraction):
            return String(localized: "Size: \(Format.percent(fraction)) of the pot")
        case let .equityVsRange(equity, opponents):
            return opponents > 1
                ? String(localized: "Equity vs estimated ranges (\(opponents) players): \(Format.percent(equity))")
                : String(localized: "Equity vs estimated range: \(Format.percent(equity))")
        case let .realizedEquity(equity):
            return String(localized: "Equity it realizes after the flop (position, playability and rake): \(Format.percent(equity))")
        // O resultado fica num bloco próprio, fora da avaliação.
        case .role, .gto, .sizing, .priceLoss, .equityVsShown:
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
