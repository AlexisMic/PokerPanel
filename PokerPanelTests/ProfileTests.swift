import Foundation
import PokerCore
import SwiftData
import Testing
@testable import PokerPanel

@Suite("Aba Perfil")
struct ProfileTests {
    private static func report(daysAgo: Int, leaks: [(String, Int)], plan: [String] = []) throws -> CoachReport {
        let leakJSON = leaks.map { #"{"title":"\#($0.0)","priority":\#($0.1),"evidence":"e","fix":"f","handIDs":[]}"# }.joined(separator: ",")
        let planJSON = plan.map { "\"\($0)\"" }.joined(separator: ",")
        let advice = try JSONDecoder().decode(CoachAdvice.self, from: Data("""
        {"summary":"s","sampleWarning":"w","resultVsLuck":"r","leaks":[\(leakJSON)],"strengths":[],"handNotes":[],"nextSessionPlan":[\(planJSON)]}
        """.utf8))
        let export = CoachExport(snapshot: .empty, sessions: 0, period: "Tudo", start: .now, end: .now, keyHands: [])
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
        #expect(suggestions.topLeaks.map(\.title) == ["Steal baixo", "C-bet flop baixo"])
        #expect(suggestions.plan == ["Abrir mais no BTN"])
        #expect(suggestions.recurring.map(\.leak.title) == ["Steal baixo", "fold to 3bet alto!"])
        #expect(suggestions.recurring.map(\.occurrences) == [3, 2])
        #expect(CoachSuggestions(reports: []).latest == nil)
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
