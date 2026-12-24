import Foundation
import PokerCore

/// `ggtool analyze [--hand=ID] [--skip=N] [--limit=N] [--all] [--villain=PERFIL] <arquivo>...`: a análise do replayer no terminal, decisão por
/// decisão, para conferir o solver em mãos reais. Só mãos em que o Hero decidiu
/// alguma coisa depois do flop; com `--all`, todas. `--villain=maniac` dá o perfil a todos os oponentes, como no "E se?".
enum AnalyzeCommand {
    static func run(hands: [ParsedHand], arguments: [String]) {
        func value(_ name: String) -> String? {
            arguments.first { $0.hasPrefix("--\(name)=") }.map { String($0.dropFirst(name.count + 3)) }
        }
        let wanted = value("hand")
        let style = value("villain").flatMap(VillainStyle.init) ?? .gto
        let played = hands.filter { hand in
            wanted.map { $0 == hand.handID } ?? arguments.contains("--all") || hand.streets.contains { $0.street > .preflop && $0.actions.contains { $0.player == ParsedHand.heroName } }
        }.dropFirst(value("skip").flatMap { Int($0) } ?? 0).prefix(value("limit").flatMap { Int($0) } ?? .max)
        var verdicts: [String: Int] = [:]
        for hand in played {
            let start = Date()
            let analysis = HandAnalysis(hand: hand, whatIf: WhatIf(
                villainStyles: Dictionary(uniqueKeysWithValues: hand.opponentsFacingHero.map { ($0, style) })))
            let bb = Double(hand.bigBlind.value)
            print("\n\(hand.handID) \(hand.heroPosition?.rawValue ?? "?") \(hand.heroCards.map(\.description).joined()) "
                + String(format: "%.1f bb  (%.1f s)", Double(hand.heroNet.value) / bb, Date().timeIntervalSince(start)))
            for decision in analysis.decisions {
                let board = analysis.streets.first { $0.street == decision.street }?.board.map(\.description).joined(separator: " ") ?? ""
                let amount = Double((decision.action.toAmount ?? decision.action.amount).value) / bb
                let source = decision.street == .preflop ? "pré" : decision.gto == nil ? "multi" : "solver"
                if decision.action.isAggressive { verdicts["tamanho \(source) \(decision.sizing?.verdict.rawValue ?? "-")", default: 0] += 1 }
                verdicts["\(source) \(decision.verdict?.rawValue ?? "-")", default: 0] += 1
                func percent(_ value: Double?) -> String { value.map { String(format: "%.0f%%", $0 * 100) } ?? "-" }
                print("  \(decision.street) [\(board)] pote \(Double(decision.potBefore.value) / bb) \(decision.action.kind) \(amount)"
                    + "  \(decision.strength.map { "\($0.made.rawValue) \($0.draws.map(\.rawValue).joined(separator: "+"))" } ?? "")"
                    + "  eq \(percent(decision.equityVsRange)) preço \(percent(decision.potOdds))  \(decision.verdict?.rawValue ?? "-") \(decision.reason?.rawValue ?? "-")")
                if let sizing = decision.sizing { print("      tamanho \(sizing.verdict.rawValue) \(sizing.direction.rawValue) \(sizing.basis)") }
                if let gto = decision.gto {
                    print("      " + gto.options.enumerated().map { i, option in
                        "\(i == gto.takenIndex ? "*" : "")\(option.choice) \(percent(option.frequency)) \(String(format: "%.2f", option.ev))"
                    }.joined(separator: " | "))
                }
            }
        }
        print("\nmãos: \(played.count)")
        for (key, count) in verdicts.sorted(by: { $0.key < $1.key }) { print("  \(key): \(count)") }
    }
}
