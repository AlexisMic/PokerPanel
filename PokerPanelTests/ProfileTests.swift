import Foundation
import PokerCore
import SwiftData
import Testing
@testable import PokerPanel

@Suite("Aba Perfil")
struct ProfileTests {
    private static func report(daysAgo: Int, leaks: [(String, Int)], keys: [String?] = [], plan: [String] = [],
                               counts: StatCounts? = nil) throws -> CoachReport {
        let leakJSON = leaks.enumerated().map { index, leak in
            let key = index < keys.count ? keys[index].map { #""leakKey":"\#($0)","# } ?? "" : ""
            return #"{"title":"\#(leak.0)",\#(key)"priority":\#(leak.1),"evidence":"e","fix":"f","handIDs":[]}"#
        }.joined(separator: ",")
        let planJSON = plan.map { "\"\($0)\"" }.joined(separator: ",")
        let advice = try JSONDecoder().decode(CoachAdvice.self, from: Data("""
        {"summary":"s","sampleWarning":"w","resultVsLuck":"r","leaks":[\(leakJSON)],"strengths":[],"handNotes":[],"nextSessionPlan":[\(planJSON)]}
        """.utf8))
        let export = CoachExport(snapshot: counts.map { DashboardSnapshot(counts: $0) } ?? .empty, sessions: 0, period: "Tudo", start: .now, end: .now, keyHands: [])
        return CoachReport(id: UUID(), createdAt: Date(timeIntervalSince1970: 1_800_000_000 - Double(daysAgo) * 86_400),
                           periodLabel: "Tudo", export: export, advice: advice, costUSD: 0.05)
    }

    @Test func suggestionsComeFromTheLatestReportAndRecurringLeaks() throws {
        let reports = try [
            Self.report(daysAgo: 10, leaks: [("Fold to 3-bet alto", 1), ("Steal baixo", 2)]),
            Self.report(daysAgo: 0, leaks: [("Steal baixo", 1), ("C-bet flop baixo", 2), ("River passivo", 3)], plan: ["Abrir mais no BTN"]),
            Self.report(daysAgo: 5, leaks: [("fold to 3bet alto!", 2), ("Steal Baixo", 1)]),
        ]
        let suggestions = CoachSuggestions(reports: reports)
        #expect(suggestions.latest?.id == reports[1].id)
        #expect(suggestions.topLeaks.map(\.leak.title) == ["Steal baixo", "C-bet flop baixo"])
        #expect(suggestions.plan == ["Abrir mais no BTN"])
        #expect(suggestions.recurring.map(\.leak.title) == ["Steal baixo", "fold to 3bet alto!"])
        #expect(suggestions.recurring.map(\.occurrences) == [3, 2])
        #expect(CoachSuggestions(reports: []).latest == nil)
        #expect(suggestions.topLeaks.allSatisfy { $0.progress == nil }) // relatórios sem leakKey
    }

    @Test func leakKeyGroupsAcrossTitlesAndTracksProgress() throws {
        let threeBet = { (fold: Int) in StatCounts(counts: ["hands": 5_000, "vs_3bet_opp": 1_000, "vs_3bet_fold": fold], sums: [:]) }
        let reports = try [
            // Primeira vez: 75%; títulos diferentes, mesma chave.
            Self.report(daysAgo: 10, leaks: [("Overfold contra 3bet", 1)], keys: ["fold_to_3bet_high"], counts: threeBet(750)),
            Self.report(daysAgo: 0, leaks: [("Fold to 3bet alto", 1), ("Tilt", 2)], keys: ["fold_to_3bet_high", "other"], counts: threeBet(720)),
        ]
        let suggestions = CoachSuggestions(reports: reports, current: threeBet(700))
        let top = try #require(suggestions.topLeaks.first)
        #expect(top.leak.leakKey == .stat(.foldToThreeBet, .high))
        // Desde a última análise: 72% → 70%.
        #expect(top.progress?.trend == .improved)
        #expect(abs((top.progress?.then ?? 0) - 0.72) < 1e-9)
        #expect(suggestions.topLeaks.last?.progress == nil) // other

        let recurring = try #require(suggestions.recurring.first)
        #expect(suggestions.recurring.count == 1)
        #expect(recurring.occurrences == 2)
        #expect(recurring.leak.title == "Fold to 3bet alto") // versão mais recente
        #expect(abs((recurring.item.progress?.then ?? 0) - 0.75) < 1e-9) // desde a primeira vez

        // Já dentro da faixa (52-65%).
        #expect(CoachSuggestions(reports: reports, current: threeBet(600)).topLeaks.first?.progress?.trend == .resolved)
    }

    @Test func uncertainLeaksStayOutOfSuggestions() throws {
        // Fold to 3bet a 60%, dentro da faixa (52-65%): o verificador marca "fold_to_3bet_high" como incerto.
        let inRange = StatCounts(counts: ["hands": 5_000, "vs_3bet_opp": 1_000, "vs_3bet_fold": 600], sums: [:])
        let reports = try [
            Self.report(daysAgo: 5, leaks: [("Overfold contra 3bet", 1)], keys: ["fold_to_3bet_high"], counts: inRange),
            Self.report(daysAgo: 0, leaks: [("Fold to 3bet alto", 1), ("Tilt", 2)], keys: ["fold_to_3bet_high", "other"], counts: inRange),
        ]
        let suggestions = CoachSuggestions(reports: reports, current: inRange)
        #expect(suggestions.topLeaks.map(\.leak.title) == ["Tilt"])
        #expect(suggestions.recurring.isEmpty)
    }

    @Test func importerProfileUsesAllHandsAndMonths() async throws {
        let importer = try await AppFixtures.makeImporter()
        let urls = try AppFixtures.sessionFiles.map(AppFixtures.url)
        _ = try await importer.importFiles(at: urls, parser: AppFixtures.parser)

        let data = try await importer.profile()
        #expect(data.profile.lifetimeType.hands == 258)
        #expect(data.profile.recentType.hands == 258) // menos que a janela de 10 mil
        #expect(data.profile.recentType.type == .unknown) // abaixo de 1.000 mãos
        #expect(data.months.map(\.period.id) == ["2026-12"])
        #expect(data.months.first?.hands == 258)

        // Cache: a mesma resposta até a próxima importação.
        #expect(try await importer.profile() == data)
        await importer.invalidateCaches()
        #expect(try await importer.profile() == data)
    }

    @Test func profileTextsComeFromTheApp() {
        // O PokerCore só tem os enums; cada caso precisa de nome e descrição próprios no app.
        #expect(Set(PlayerType.allCases.map(\.localizedName)).count == PlayerType.allCases.count)
        #expect(Set(PlayerExperience.allCases.map(\.localizedName)).count == PlayerExperience.allCases.count)
        #expect(PlayerType.allCases.allSatisfy { !$0.localizedSummary.isEmpty })
        #expect(PlayerExperience.allCases.allSatisfy { !$0.localizedSummary.isEmpty })

        let all = ExperienceRequirement.fixRedFlags([.steal, .cbetFlop], count: 2).localizedText
        let some = ExperienceRequirement.fixRedFlags([.steal, .cbetFlop], count: 1).localizedText
        #expect(all.contains("Steal") && all.contains("C-bet flop"))
        #expect(some != all && some.contains("1"))
    }
}
