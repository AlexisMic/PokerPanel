import Foundation
import Testing
@testable import PokerCore

@Suite("Veredito da ação separado do tamanho")
struct BetSizingTests {
    typealias Spot = SizingRead.PreflopSpot

    private func spot(raises: Int = 0, limpers: Int = 0, callers: Int = 0, facing: Double = 1, _ position: Position = .co,
                      inPosition: Bool = true, maximum: Double = 100) -> Spot {
        Spot(raises: raises, limpers: limpers, callers: callers, facing: facing, position: position,
             inPosition: inPosition, maximum: maximum)
    }

    private func expect(_ to: Double, _ spot: Spot, _ verdict: HandAnalysis.Verdict, _ direction: SizingRead.Direction,
                        sourceLocation: SourceLocation = #_sourceLocation) {
        let read = SizingRead.preflop(raiseTo: to, spot)
        #expect(read.verdict == verdict && read.direction == direction, "\(read)", sourceLocation: sourceLocation)
    }

    @Test func aberturas() {
        expect(2.5, spot(), .good, .onTarget)
        expect(2.6, spot(), .good, .onTarget)
        expect(3, spot(), .fine, .tooBig)
        expect(5, spot(), .questionable, .tooBig)
        expect(2, spot(.btn), .good, .onTarget)
        expect(2, spot(.sb), .questionable, .tooSmall)
        expect(3, spot(.sb), .good, .onTarget)
        // All-in de 100 bb num open não vira "certo" por ser all-in; com 6 bb, sim.
        expect(100, spot(), .questionable, .tooBig)
        expect(6, spot(maximum: 6), .good, .onTarget)
    }

    @Test func isoTresBetSqueezeEQuatroBet() {
        expect(4, spot(limpers: 1), .good, .onTarget)
        expect(2, spot(limpers: 1), .questionable, .tooSmall)
        expect(5, spot(limpers: 1, .sb, inPosition: false), .good, .onTarget)
        // Do doc: contra open de 2,5 bb, 7,5-8 em posição e 9-11 fora; squeeze 10 e 12.
        expect(7.5, spot(raises: 1, facing: 2.5), .good, .onTarget)
        expect(7.5, spot(raises: 1, facing: 2.5, .bb, inPosition: false), .fine, .tooSmall)
        expect(10, spot(raises: 1, facing: 2.5, .bb, inPosition: false), .good, .onTarget)
        expect(5, spot(raises: 1, facing: 2.5), .questionable, .tooSmall)
        expect(10, spot(raises: 1, callers: 1, facing: 2.5), .good, .onTarget)
        expect(12, spot(raises: 1, callers: 1, facing: 2.5, .bb, inPosition: false), .good, .onTarget)
        expect(22, spot(raises: 2, facing: 10), .good, .onTarget)
        expect(100, spot(raises: 2, facing: 10), .questionable, .tooBig)
        // 5bet: all-in é a referência; com stack curto, o 4bet também.
        expect(100, spot(raises: 3, facing: 22), .good, .onTarget)
        expect(48, spot(raises: 3, facing: 22), .fine, .tooSmall)
        expect(40, spot(raises: 2, facing: 9, maximum: 40), .good, .onTarget)
    }

    @Test func multiway() {
        func read(_ fraction: Double, _ street: Street, raise: Bool = false, allIn: Bool = false) -> SizingRead {
            .multiway(potFraction: fraction, street: street, isRaise: raise, isAllIn: allIn)
        }
        #expect(read(0.33, .flop).verdict == .good)
        #expect(read(0.9, .flop).verdict == .fine)
        #expect(read(1.5, .flop).verdict == .questionable && read(1.5, .flop).direction == .tooBig)
        #expect(read(0.1, .river).direction == .tooSmall)
        #expect(read(0.1, .river, allIn: true).verdict == .good)
        #expect(read(0.75, .turn, raise: true).verdict == .good)
    }

    @Test func perdaDoSolverSeparadaEmAcaoETamanho() throws {
        func gto(_ evs: [Double], taken: Int) -> GTORead {
            let choices: [GTORead.Choice] = [.check, .bet(to: Cents(30)), .bet(to: Cents(70)), .allIn]
            return GTORead(options: zip(choices, evs).map { .init(choice: $0, frequency: 0.25, ev: $1) }, takenIndex: taken, potBB: 10)
        }
        // Apostar é certo, mas pequeno demais.
        let small = gto([4, 5, 7, 6], taken: 1)
        #expect(small.actionLoss == 0 && small.sizeLoss == 2 && small.evLoss == 2)
        let sizing = try #require(SizingRead(small))
        #expect(sizing.verdict == .mistake && sizing.direction == .tooSmall && sizing.severity == .minor)
        #expect(sizing.basis == .solver(best: .bet(to: Cents(70)), evLoss: 2))
        // Check era melhor, e ainda por cima o tamanho foi grande demais.
        let big = gto([8, 7, 6, 3], taken: 3)
        #expect(big.actionLoss == 1 && big.sizeLoss == 4 && big.evLoss == 5)
        #expect(try #require(SizingRead(big)).direction == .tooBig)
        // Check não tem tamanho: a perda é toda da ação.
        let check = gto([4, 5, 7, 6], taken: 0)
        #expect(check.sizeLoss == nil && check.actionLoss == 3 && SizingRead(check) == nil)
    }

    @Test func potesComLimpEReraises() throws {
        func hand(_ text: String) throws -> HoleCardClass { try #require(HoleCardClass(text)) }
        func judge(_ kind: Action.Kind, _ text: String, _ position: Position, limpers: Int = 1, headsUp: Bool = false) throws -> HandAnalysis.Verdict? {
            ApproximateReference.unraised(kind, try hand(text), position: position, limpers: limpers, headsUpTable: headsUp)?.verdict
        }
        #expect(try judge(.raise, "AQo", .btn) == .good)
        #expect(try judge(.raise, "72o", .btn) == .questionable)
        #expect(try judge(.check, "72o", .bb) == .good)
        #expect(try judge(.check, "AA", .bb) == .questionable)
        #expect(try judge(.call, "55", .co) == .fine)
        #expect(try judge(.call, "K7o", .co) == .questionable)
        #expect(try judge(.fold, "72o", .co) == .good)
        #expect(try judge(.fold, "AKs", .co) == .questionable)
        #expect(try judge(.raise, "72o", .sb, limpers: 0, headsUp: true) == .fine)
        // Squeeze e 4bet.
        func raise(_ text: String, raises: Int, callers: Int = 1) throws -> HandAnalysis.Verdict {
            ApproximateReference.reraise(try hand(text), raises: raises, callers: callers, position: .bb, opener: .co).verdict
        }
        #expect(try raise("AKs", raises: 1) == .good)
        #expect(try raise("A5s", raises: 1) == .fine)
        #expect(try raise("J8o", raises: 1) == .questionable)
        #expect(try raise("A9o", raises: 2) == .questionable)
        #expect(try raise("AA", raises: 4) == .good)
    }

    /// Raise all-in de 92 bb num pote de 21 bb, com 99 em J-A-5: além da ação, o tamanho custa EV. Os dois saem
    /// separados até o export do coach. (Com AJ o mesmo all-in empata com os outros tamanhos no equilíbrio.)
    @Test func overbetRealSaiSeparado() throws {
        let text = PostflopReadTests.ajHand
            .replacingOccurrences(of: "Js Ah", with: "9s 9h")
            .replacingOccurrences(of: "Hero: raises $0.87 to $1.39\naaaa0005: calls $0.87", with: "Hero: raises $8.75 to $9.27 and is all-in\naaaa0005: folds")
        let turn = try #require(text.range(of: "*** TURN ***")), end = try #require(text.range(of: "*** SHOWDOWN ***"))
        let short = text.replacingCharacters(in: turn.lowerBound..<end.lowerBound, with: "Uncalled bet ($8.75) returned to Hero\n")
            .replacingOccurrences(of: "aaaa0005 collected $19 from pot", with: "Hero collected $2.5 from pot")
        let hand = try #require(Fixtures.parser.parse(short).hands.first)
        let analysis = HandAnalysis(hand: hand, precision: SolverPrecision(flopBudget: 25_000, maxIterations: 100, target: 0.005))
        let open = try #require(analysis.decisions.first)
        #expect(open.basis == .referenceRange && open.sizing?.verdict == .good)
        let flop = try #require(analysis.decisions(on: .flop).first)
        let sizing = try #require(flop.sizing), gto = try #require(flop.gto)
        #expect(flop.basis == .solver && flop.verdict == .questionable)
        #expect(sizing.direction == .tooBig && sizing.severity == .severe)
        #expect(flop.overallVerdict == sizing.verdict && flop.evLossBB == gto.actionLoss)

        let line = try #require(CoachExport.keyHand(hand, analysis: analysis).decisions?.last)
        #expect(line.verdict == "questionable" && line.source == "solver" && line.sizing?.verdict == sizing.verdict.rawValue)
        #expect(line.sizing?.direction == "too_big" && line.sizing?.best != nil && line.sizing?.reference == nil)
        // Erro grave só no tamanho também marca a mão.
        #expect(CoachExport.keyHand(hand, analysis: analysis).label(for: "good") == "mistake")
    }
}
