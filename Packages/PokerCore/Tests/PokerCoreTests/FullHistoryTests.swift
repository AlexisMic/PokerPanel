import Foundation
import Testing
@testable import PokerCore

/// Regressão no histórico completo do Alexis (44.139 mãos, fora do repositório).
/// Rode com: POKER_HISTORY_DIR=/caminho/_AllHandHistoryGGPoker swift test --filter FullHistory
@Suite("Histórico completo", .enabled(if: ProcessInfo.processInfo.environment["POKER_HISTORY_DIR"] != nil))
struct FullHistoryTests {
    static var directory: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["POKER_HISTORY_DIR"] ?? "/")
    }

    static func hands(matching filter: (String) -> Bool = { _ in true }) throws -> [ParsedHand] {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "txt" && filter($0.lastPathComponent) }
        return try files.flatMap { Fixtures.parser.parse(try String(contentsOf: $0, encoding: .utf8)).hands }
    }

    @Test func everyLineIsKnownAndPotsBalance() throws {
        let hands = try Self.hands()
        #expect(hands.count >= 44_139)
        let withWarnings = hands.filter { !$0.warnings.isEmpty }
        #expect(withWarnings.isEmpty, "\(withWarnings.prefix(5).map { "\($0.handID): \($0.warnings)" })")
    }

    /// Valores de `monthly` no poker_summary_counts.json (NL10).
    @Test(arguments: [("GG202301", 7_769, Int64(308)), ("GG202612", 4_436, Int64(3_987))])
    func matchesSummaryJSONMonth(prefix: String, hands expectedHands: Int, netCents: Int64) throws {
        let hands = try Self.hands { $0.hasPrefix(prefix) && $0.contains(" - 0.05 - 0.1 - ") }
        #expect(hands.count == expectedHands)
        #expect(hands.map(\.heroNet).sum() == Cents(netCents))
    }
}
