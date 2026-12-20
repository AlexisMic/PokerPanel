import Foundation
import PokerCore
import Testing
@testable import PokerPanel

/// Arquivos de compartilhamento gerados no app (PDF da análise e PNG da mão).
@Suite("Compartilhar análise e mão")
@MainActor
struct ShareExportTests {
    @Test func reportBecomesAOnePagePDF() throws {
        let report = try CoachReportsTests.report(0, sessionKey: "HD1")
        let data = try ShareRenderer.pdf(ReportShareCard(report: report))
        #expect(data.starts(with: Data("%PDF".utf8)))
        #expect(data.count > 1_000)
    }

    @Test func handStepBecomesAPNG() throws {
        let hand = try #require(AppFixtures.parser.parse(try AppFixtures.text(AppFixtures.sessionFiles[0])).hands.first)
        let replay = HandReplay(hand: hand)
        let data = try ShareRenderer.png(HandShareCard(replay: replay, stepIndex: replay.steps.count - 1))
        #expect(data.starts(with: Data([0x89, 0x50, 0x4E, 0x47])))
    }

    @Test func fileNamesAreSafe() {
        #expect(ShareRenderer.fileSafe("Sessão 20/12, 14:00") == "Sessão 20-12, 14-00")
    }
}
