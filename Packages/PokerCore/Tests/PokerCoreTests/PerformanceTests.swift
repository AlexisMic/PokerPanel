import Foundation
import Testing
@testable import PokerCore

@Suite("Desempenho")
struct PerformanceTests {
    /// Meta do plano: 40 mil mãos em menos de 5 s num Mac M-series (build release).
    /// Aqui o limite é folgado porque o teste roda em debug; o número medido sai no log.
    @Test(.timeLimit(.minutes(2)))
    func parsesFortyThousandHands() throws {
        var text = ""
        for file in try Fixtures.files(in: "sessions") {
            text += try String(contentsOf: file, encoding: .utf8) + "\n\n"
        }
        let copies = 40_000 / 258 + 1
        let big = String(repeating: text, count: copies)

        let clock = ContinuousClock()
        var count = 0
        let elapsed = clock.measure { count = Fixtures.parser.parse(big).hands.count }
        print("parse de \(count) mãos: \(elapsed)")
        #expect(count >= 40_000)
    }
}
