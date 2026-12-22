import Foundation
import PokerCore
import PokerSolver

/// `ggtool solver-calibration realization|frequencies [boards]`: médias do solver em spots heads-up variados, de onde saem as frequências do
/// `PostflopModel` (multiway) e a realização de equity do `PreflopPrice`. Rode de novo se os ranges mudarem.
enum SolverCalibration {
    private struct Matchup {
        let name: String
        let outOfPosition: ComboRange
        let inPosition: ComboRange
        let pot: Double
        let stack: Double
    }

    private static func range(_ player: String, _ line: String) -> ComboRange {
        let hand = GGParser().parse(line).hands[0]
        return VillainRange.preflop(player, in: hand).range
    }

    /// Mão de mentira só com o pré-flop, para pegar os ranges pelo mesmo caminho do app.
    private static func matchup(_ name: String, oop: Int, ip: Int, actions: String, pot: Double, stack: Double) -> Matchup {
        // Assentos: 1 UTG, 2 HJ, 3 CO, 4 BTN, 5 SB, 6 BB.
        var text = "Poker Hand #HDCAL: Hold'em No Limit ($0.05/$0.1) - 2026/12/01 18:50:38\nTable 'T' 6-max Seat #4 is the button\n"
        for seat in 1...6 { text += "Seat \(seat): \(seat == 1 ? "Hero" : "p\(seat)") ($10 in chips)\n" }
        text += "p5: posts small blind $0.05\np6: posts big blind $0.1\n*** HOLE CARDS ***\nDealt to Hero [2c 2d]\n"
        for seat in 2...6 { text += "Dealt to p\(seat)\n" }
        text += actions + "\n*** SHOWDOWN ***\n*** SUMMARY ***\nTotal pot $1 | Rake $0 | Jackpot $0 | Bingo $0 | Fortune $0 | Tax $0\n\n\n"
        func player(_ seat: Int) -> String { seat == 1 ? "Hero" : "p\(seat)" }
        return Matchup(name: name, outOfPosition: range(player(oop), text), inPosition: range(player(ip), text), pot: pot, stack: stack)
    }

    private static func solver(_ range: ComboRange) -> [SolverCombo] {
        range.combos.map { SolverCombo(HandEvaluator.code($0.first), HandEvaluator.code($0.second), weight: Float($0.weight)) }
    }

    /// `realization` precisa de muitos flops (cada um pesa muito numa classe); as frequências juntam vários spots por board.
    static func run(_ part: String, boards: Int) {
        let threeBetPot = matchup("UTG x 3bet SB", oop: 5, ip: 1, actions: "Hero: raises $0.15 to $0.25\np5: raises $0.75 to $1\nHero: calls $0.75", pot: 210, stack: 900)
        let latePot = matchup("BTN x 3bet BB", oop: 6, ip: 4, actions: "p4: raises $0.15 to $0.25\np6: raises $0.75 to $1\np4: calls $0.75", pot: 205, stack: 900)
        let single = matchup("BTN x BB", oop: 6, ip: 4, actions: "p4: raises $0.15 to $0.25\np6: calls $0.15", pot: 55, stack: 975)
        let outOfPositionCall = matchup("HJ x 3bet BTN", oop: 2, ip: 4, actions: "Hero: folds\np2: raises $0.15 to $0.25\np4: raises $0.5 to $0.75\np2: calls $0.5", pot: 165, stack: 925)
        var rng = SplitMix64(seed: 20_261_222)
        func board(_ count: Int) -> [UInt8] {
            var cards: [UInt8] = []
            while cards.count < count {
                let card = UInt8(rng.next() % 52)
                if !cards.contains(card) { cards.append(card) }
            }
            return cards
        }

        // Realização de equity: EV do combo no flop (sem rake) sobre equity × pote.
        for matchup in part == "realization" ? [threeBetPot, latePot, outOfPositionCall] : [] {
            var sums: [String: (ev: Double, equity: Double, weight: Double)] = [:]
            for _ in 0..<boards {
                let cards = board(3)
                let spot = PostflopSpot(board: cards, pot: matchup.pot, stack: matchup.stack,
                                        ranges: [solver(matchup.outOfPosition), solver(matchup.inPosition)],
                                        rakeRate: 0.05, rakeCap: 100, riversPerTurn: 3)
                guard let solver = PostflopSolver(spot) else { continue }
                solver.solve(maxIterations: 50, target: 0.03)
                for player in 0...1 {
                    let other = player == 0 ? matchup.inPosition : matchup.outOfPosition
                    for (i, ev) in solver.comboEVs(player).enumerated() where i % 3 == 0 {
                        guard let ev else { continue }
                        let combo = solver.combos[player][i]
                        let hole = [HandEvaluator.card(combo.a), HandEvaluator.card(combo.b)]
                        guard let equity = RangeEquity.equity(hero: hole, board: cards.map(HandEvaluator.card), opponents: [other], samples: 400),
                              let holeClass = HoleCardClass(cards: hole) else { continue }
                        let kind = holeClass.isPair ? "par" : holeClass.suited ? "suited" : "offsuit"
                        for key in ["\(player == 0 ? "OOP" : "IP") \(kind)", "\(player == 0 ? "OOP" : "IP") \(holeClass)"] {
                            let old = sums[key] ?? (0, 0, 0)
                            sums[key] = (old.ev + ev / matchup.pot, old.equity + equity, old.weight + 1)
                        }
                    }
                }
            }
            print("\n\(matchup.name): realização = EV / (equity × pote)")
            for (key, sum) in sums.sorted(by: { $0.key < $1.key }) {
                print(String(format: "  %@  eq %.3f  R %.2f  n %.0f", key, sum.equity / sum.weight, sum.ev / sum.equity, sum.weight))
            }
        }

        guard part != "realization" else { return }

        // Frequência de cada ação por quinto do range.
        var table: [String: [(Double, Double)]] = [:]
        func add(_ key: String, _ range: [(strength: Double, weight: Double, frequency: Double)]) {
            let sorted = range.sorted { $0.strength > $1.strength }
            let total = sorted.reduce(0) { $0 + $1.weight }
            guard total > 0 else { return }
            var before = 0.0
            for item in sorted {
                let fifth = min(Int((before + item.weight / 2) / total * 5), 4)
                before += item.weight
                table[key, default: Array(repeating: (0, 0), count: 5)][fifth].0 += item.weight / total * item.frequency
                table[key]![fifth].1 += item.weight / total
            }
        }
        for matchup in [threeBetPot, latePot, single] {
            for count in [4, 4, 5, 5] {
                for _ in 0..<boards {
                    let cards = board(count)
                    let visible = cards.map(HandEvaluator.card)
                    for (name, fraction) in [("small", 0.33), ("medium", 0.66), ("large", 1.25)] {
                        let bet = matchup.pot * fraction
                        let spot = PostflopSpot(board: cards, pot: matchup.pot, stack: matchup.stack,
                                                ranges: [solver(matchup.outOfPosition), solver(matchup.inPosition)],
                                                line: [.check, .bet(to: bet), .call], betSizes: [0.33, 0.66, 1.25])
                        guard let solver = PostflopSolver(spot) else { continue }
                        solver.solve(maxIterations: 75, target: 0.01)
                        let decisions = solver.lineDecisions()
                        func rows(_ step: Int, _ matches: (SolverAction) -> Bool) -> [(strength: Double, weight: Double, frequency: Double)] {
                            let d = decisions[step]
                            return solver.combos[d.player].enumerated().map { i, combo in
                                let hole = [HandEvaluator.card(combo.a), HandEvaluator.card(combo.b)]
                                let frequency = d.actions.indices.filter { matches(d.actions[$0]) }.reduce(0) { $0 + Double(d.strategy[$1][i]) }
                                return (ComboRange.score(hole, board: visible), Double(d.reach[d.player][i]), frequency)
                            }
                        }
                        if name == "medium" {
                            add("check first", rows(0) { $0 == .check })
                            add("check behind", rows(1) { $0 == .check })
                        }
                        add("bet \(name)", rows(1) { $0 == .bet(to: bet) })
                        add("call \(name)", rows(2) { $0 == .call })
                        add("raise \(name)", rows(2) { if case .bet = $0 { true } else { false } })
                    }
                }
            }
        }
        print("\nfrequência por quinto do range (forte → fraco)")
        for (key, fifths) in table.sorted(by: { $0.key < $1.key }) {
            print("  \(key): " + fifths.map { String(format: "%.3f", $0.0 / max($0.1, 1e-9)) }.joined(separator: "  "))
        }
    }
}
