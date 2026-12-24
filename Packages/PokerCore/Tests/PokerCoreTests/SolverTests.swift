import Foundation
import Testing
@testable import PokerCore
@testable import PokerSolver

@Suite("Solver pós-flop")
struct SolverTests {
    private func codes(_ text: String) -> [UInt8] { text.split(separator: " ").map { HandEvaluator.code(Card($0)!) } }
    private func range(_ text: String) throws -> [SolverCombo] {
        Combo.combos(of: try HandRange(text)).map { SolverCombo(HandEvaluator.code($0.first), HandEvaluator.code($0.second)) }
    }

    @Test func avaliadorBateComOHandEvaluator() {
        var rng = SplitMix64(seed: 7)
        var previous: (UInt32, UInt32)?
        for _ in 0..<60_000 {
            var mask: UInt64 = 0
            while mask.nonzeroBitCount < 7 { mask |= 1 << (rng.next() % 52) }
            var suits: (UInt16, UInt16, UInt16, UInt16) = (0, 0, 0, 0)
            for c in 0..<52 where mask & 1 << UInt64(c) != 0 { HandEvaluator.add(UInt8(c), to: &suits) }
            let pair = (SevenCard.evaluate(mask), HandEvaluator.evaluate(suits: suits))
            if let previous {
                #expect((pair.0 < previous.0) == (pair.1 < previous.1) && (pair.0 == previous.0) == (pair.1 == previous.1))
            }
            previous = pair
        }
    }

    /// Jogo com solução analítica: IP polarizado (nuts ou ar), OOP só com bluff-catchers, aposta do tamanho `s` do pote.
    /// Equilíbrio: blefes/valor = s/(1+s) e o OOP paga 1/(1+s).
    @Test(arguments: [0.5, 1.0, 2.0])
    func jogoPolarizadoNoRiver(size: Double) throws {
        let spot = PostflopSpot(board: codes("Ks Kd 8c 5h 2s"), pot: 100, stack: 100 * size,
                                ranges: [try range("QQ"), try range("AA, 43s, 76s")], betSizes: [size])
        let solver = try #require(PostflopSolver(spot))
        #expect(solver.solve(maxIterations: 3_000, target: 0.0005) <= 0.0005)

        var line = spot
        line.line = [.check, .bet(to: 100 * size)]
        let onLine = try #require(PostflopSolver(line))
        onLine.solve(maxIterations: 3_000, target: 0.0005)
        let decisions = onLine.lineDecisions()
        // Range que aposta = o que chega ao vilão: inclui a frequência mínima da linha real, que toma o lugar de blefes.
        var value = 0.0, bluffs = 0.0
        for (combo, weight) in zip(onLine.combos[1], decisions[2].reach[1]) {
            if combo.a >> 2 == 12 && combo.b >> 2 == 12 { value += Double(weight) } else { bluffs += Double(weight) }
        }
        #expect(abs(value - 6) < 0.1)
        #expect(abs(bluffs / value - size / (1 + size)) < 0.03)
        let facing = decisions[2]
        let call = try #require(facing.actions.firstIndex(of: .call))
        let frequency = facing.strategy[call].reduce(0, +) / Float(facing.strategy[call].count)
        #expect(abs(Double(frequency) - 1 / (1 + size)) < 0.03)
        // Bluff-catcher é indiferente: pagar vale o mesmo que foldar.
        for value in facing.values[call] { #expect(abs(try #require(value)) < 2) }
    }

    /// No mesmo jogo, contra a aposta do IP: quem blefa demais faz o call ganhar, quem blefa de menos faz perder.
    @Test func melhorRespostaAQuemSaiDoEquilibrio() throws {
        func facingBet(_ bias: StrategyBias?) throws -> (bluffShare: Double, call: Double) {
            let spot = PostflopSpot(board: codes("Ks Kd 8c 5h 2s"), pot: 100, stack: 100,
                                    ranges: [try range("QQ"), try range("AA, 43s, 76s")], line: [.check, .bet(to: 100)], betSizes: [1])
            let solver = try #require(PostflopSolver(spot))
            solver.solve(maxIterations: 2_000, target: 0.0005)
            if let bias { solver.deviate(1, by: bias) }
            let decision = solver.lineDecisions()[2]
            var value = 0.0, bluffs = 0.0
            for (combo, weight) in zip(solver.combos[1], decision.reach[1]) {
                if combo.a >> 2 == 12 && combo.b >> 2 == 12 { value += Double(weight) } else { bluffs += Double(weight) }
            }
            let call = try #require(decision.actions.firstIndex(of: .call))
            // AA continua apostando com qualquer tendência: o desvio não joga valor fora.
            #expect(value > 5)
            return (bluffs / (value + bluffs), try #require(decision.values[call][0]))
        }
        let balanced = try facingBet(nil), neutral = try facingBet(StrategyBias())
        let maniac = try facingBet(StrategyBias(bet: .init(bluff: 0.3, value: 0.15))), nit = try facingBet(StrategyBias(bet: .init(bluff: -0.2)))
        #expect(abs(balanced.bluffShare - 1.0 / 3) < 0.03 && abs(balanced.call) < 5)
        // Sem tendência, quase o equilíbrio.
        #expect(abs(neutral.bluffShare - balanced.bluffShare) < 0.08)
        #expect(maniac.bluffShare > 0.5 && nit.bluffShare < 0.25)
        // O call vale exatamente o que as contas do pote dizem para essa parte de blefes: ganha 200, perde 100.
        for spot in [maniac, nit] { #expect(abs(spot.call - (spot.bluffShare * 300 - 100)) < 3) }
        #expect(maniac.call > 50 && nit.call < -25)
    }

    @Test func semApostasOValorEAEquity() throws {
        // Stack zero: o EV do range é a equity vezes o pote.
        let board = "9s 2h 7c"
        let spot = PostflopSpot(board: codes(board), pot: 100, stack: 0.0005, ranges: [try range("TT"), try range("AKs, QQ")])
        let solver = try #require(PostflopSolver(spot))
        solver.solve(maxIterations: 2)
        let ev = solver.rangeEV(0)
        #expect(abs(ev + solver.rangeEV(1) - 100) < 0.1)
        var expected = 0.0, total = 0.0
        for hero in Combo.combos(of: try HandRange("TT")) {
            for villain in Combo.combos(of: try HandRange("AKs, QQ")) {
                expected += EquityCalculator().equities(hands: [hero.cards, villain.cards], board: board.split(separator: " ").map { Card($0)! })[0]
                total += 1
            }
        }
        #expect(abs(ev / 100 - expected / total) < 0.002)
    }

    @Test func convergeNoTurn() throws {
        let spot = PostflopSpot(board: codes("Jc Ac 5d Qh"), pot: 434, stack: 788,
                                ranges: [try range("QQ+, JJ, AKs, AKo, AQs, A5s"), try range("88-QQ, AJs-AKs, KQs, AKo, QJs, JTs, AJo")])
        let solver = try #require(PostflopSolver(spot))
        let start = Date()
        let left = solver.solve(maxIterations: 400, target: 0.005)
        print("turn", left, solver.iterations, "nós", solver.nodeCount, "MB", solver.dataBytes / 1_000_000, Date().timeIntervalSince(start))
        #expect(left <= 0.005)
        #expect(abs(solver.rangeEV(0) + solver.rangeEV(1) - 434) < 1)
    }
}
