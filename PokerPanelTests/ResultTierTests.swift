import Testing
@testable import PokerPanel

@Suite("Faixa de resultado da sessão")
struct ResultTierTests {
    @Test(arguments: [
        (150.0, ResultTier.bigWin), (100.0, .win), (20.0, .win), (19.9, .smallWin), (0.5, .smallWin),
        (0.0, .breakEven),
        (-0.5, .smallLoss), (-19.9, .smallLoss), (-20.0, .loss), (-100.0, .loss), (-100.1, .bigLoss),
    ])
    func tier(netBB: Double, expected: ResultTier) {
        #expect(ResultTier(netBB: netBB) == expected)
    }
}
