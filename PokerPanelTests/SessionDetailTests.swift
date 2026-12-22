import Foundation
import PokerCore
import Testing
@testable import PokerPanel

/// Tela da sessão: mãos da sessão e motivo para reanalisar.
@Suite("Tela da sessão")
struct SessionDetailTests {
    @Test func sessionHandsAreAllHandsOfTheSessionInOrder() async throws {
        let importer = try await AppFixtures.makeImporter()
        _ = try await importer.importFiles(at: AppFixtures.sessionFiles.map(AppFixtures.url), parser: AppFixtures.parser)
        let sessions = try await importer.sessions()
        #expect(sessions.count == 3)
        for session in sessions {
            let hands = try await importer.sessionHands(session)
            #expect(hands.count == session.handCount)
            #expect(hands.contains { $0.id == session.key }) // a chave da sessão é a primeira mão
            #expect(hands.map(\.playedAt) == hands.map(\.playedAt).sorted())
            #expect(hands.map(\.netCents).reduce(0, +) == session.netCents)
        }
    }

    @Test func oldReportsWithoutCoachVersionStillDecode() throws {
        var report = try CoachReportsTests.report(0, sessionKey: "HD1")
        let json = try CoachReport.encoder().encode(report)
        #expect(!String(decoding: json, as: UTF8.self).contains("coachVersion"))
        let decoded = try CoachReport.decoder().decode(CoachReport.self, from: json)
        #expect(decoded.coachVersion == nil)
        // Export schema 3 (com ranges) = versão 1 do coach.
        #expect(decoded.effectiveCoachVersion == 1)

        report.coachVersion = SessionReanalysis.currentCoachVersion
        let again = try CoachReport.decoder().decode(CoachReport.self, from: CoachReport.encoder().encode(report))
        #expect(again.coachVersion == SessionReanalysis.currentCoachVersion)
    }

    /// Nota de antes de o coach receber os vereditos não aparece ao lado da análise nova.
    @Test func oldCoachNoteIsNotShownNextToNewVerdicts() throws {
        func report(_ note: String, version: Int?) throws -> CoachReport {
            let advice = try JSONDecoder().decode(CoachAdvice.self, from: Data("""
            {"summary":"s","sampleWarning":"w","resultVsLuck":"r","leaks":[],"strengths":[],"nextSessionPlan":["p"],
             "handNotes":[{"handID":"HD1","verdict":"mistake","note":"\(note)"}]}
            """.utf8))
            let base = try CoachReportsTests.report(0)
            return CoachReport(id: UUID(), createdAt: .now, periodLabel: "Hoje", export: base.export, advice: advice,
                               costUSD: 0, coachVersion: version)
        }
        let old = try report("antiga", version: 1), new = try report("nova", version: SessionReanalysis.currentCoachVersion)
        #expect(CoachNoteState(handID: "HD1", reports: [old]) == .outdated)
        #expect(CoachNoteState(handID: "HD1", reports: [old, new])?.note?.note == "nova")
        #expect(CoachNoteState(handID: "HD2", reports: [new, old]) == nil)
        #expect(SessionReanalysis.currentCoachVersion >= SessionReanalysis.firstVersionWithVerdicts)
    }

    @MainActor @Test func reanalyzeButtonTitleShowsTheReason() {
        #expect(SessionDetailView.reanalyzeTitle(.newHands(3)).contains("3"))
        #expect(SessionDetailView.reanalyzeTitle(nil) != SessionDetailView.reanalyzeTitle(.coachUpdated))
    }
}
