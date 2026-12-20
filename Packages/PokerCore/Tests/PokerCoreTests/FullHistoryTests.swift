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

    /// Contadores de `monthly` do poker_summary_counts.json, chave a chave.
    /// - 2026-08 a 2026-11: o JSON não soma o time bank card ao resultado; só `net_*` diverge, por centavos.
    /// - 2026-12 fica de fora: o JSON mistura duas versões do script antigo (squeeze e vs_open
    ///   não batem nem com as próprias definições de 2023).
    @Test(arguments: ["2023-01", "2023-02", "2023-03", "2026-07", "2026-08", "2026-09", "2026-10", "2026-11"])
    func matchesSummaryJSONCounters(month: String) throws {
        let data = try Data(contentsOf: Fixtures.root.appendingPathComponent("summary/poker_summary_counts.json"))
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let stakes = try #require(root["stakes"] as? [String: Any])
        let nl10 = try #require(stakes["NL10"] as? [String: Any])
        let monthly = try #require(nl10["monthly"] as? [String: Any])
        let reference = try #require(monthly[month] as? [String: Double])

        let filePrefix = "GG" + month.replacingOccurrences(of: "-", with: "")
        let hands = try Self.hands { $0.hasPrefix(filePrefix) && $0.contains(" - 0.05 - 0.1 - ") }
            .filter { $0.rawTimestamp.replacingOccurrences(of: "/", with: "-").hasPrefix(month) }
        let ours = hands.map { HandFacts.extract(from: $0) }.merged()
        let timeBankMonths: Set = ["2026-08", "2026-09", "2026-10", "2026-11"]

        for (key, value) in reference {
            if timeBankMonths.contains(month), key.hasPrefix("net_") { continue }
            if let count = ours.counts[key] {
                #expect(Double(count) == value, "\(month) \(key)")
            } else {
                #expect(abs(ours.sum(key) - value) < 0.051, "\(month) \(key): \(ours.sum(key)) != \(value)")
            }
        }
    }

    /// Golden do Perfil (calibração de 2026-12-20): TAG passivo, nível mediano.
    @Test func profileGolden() throws {
        let facts = try Self.hands().sorted { $0.playedAt < $1.playedAt }.map { HandFacts.extract(from: $0) }
        let profile = PlayerProfile(recent: Array(facts.suffix(PlayerProfile.recentWindow)).merged(), lifetime: facts.merged())
        #expect(profile.lifetimeType.type == .TAG)
        #expect(profile.lifetimeType.runnerUp == .nit)
        #expect(profile.lifetimeExperience.level == .normal)
        #expect(Set(profile.lifetimeExperience.redFlags.map(\.id)) == [Stat.steal.id, Stat.cbetFlop.id])
        #expect(profile.recentExperience.level == .normal)
    }
}
