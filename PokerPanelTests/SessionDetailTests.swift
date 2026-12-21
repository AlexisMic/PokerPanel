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

    @MainActor @Test func reanalyzeButtonTitleShowsTheReason() {
        #expect(SessionDetailView.reanalyzeTitle(.newHands(3)).contains("3"))
        #expect(SessionDetailView.reanalyzeTitle(nil) != SessionDetailView.reanalyzeTitle(.coachUpdated))
    }
}
