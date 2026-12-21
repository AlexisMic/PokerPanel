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

    /// O coach às vezes devolve nota de uma mão que não existe ("HD3187245400x", "Ignorar."): fica fora do PDF.
    @Test func pdfLeavesOutNotesOfUnknownHands() throws {
        let hand = try #require(AppFixtures.parser.parse(try AppFixtures.text(AppFixtures.sessionFiles[0])).hands.first)
        let export = CoachExport(snapshot: .empty, sessions: 1, period: "Hoje", start: .distantPast, end: .distantPast,
                                 keyHands: [hand])
        let advice = try JSONDecoder().decode(CoachAdvice.self, from: Data("""
        {"summary":"s","sampleWarning":"w","resultVsLuck":"r","leaks":[],"strengths":[],"nextSessionPlan":["p"],
         "handNotes":[{"handID":"\(hand.handID)","verdict":"good","note":"n"},
                      {"handID":"\(hand.handID)x","verdict":"variance","note":"Ignorar."}]}
        """.utf8))
        let report = CoachReport(id: UUID(), createdAt: .now, periodLabel: "Hoje", export: export, advice: advice,
                                 costUSD: 0, sessionKey: nil)
        #expect(ReportShareCard.handNotes(of: report).map(\.handID) == [hand.handID])
    }

    @Test func handStepBecomesAPNG() throws {
        let hand = try #require(AppFixtures.parser.parse(try AppFixtures.text(AppFixtures.sessionFiles[0])).hands.first)
        let replay = HandReplay(hand: hand)
        let data = try ShareRenderer.png(HandShareCard(replay: replay, stepIndex: replay.steps.count - 1))
        #expect(data.starts(with: Data([0x89, 0x50, 0x4E, 0x47])))
    }

    @Test func finalPotMatchesTotalPotWithoutUncalledBet() throws {
        let hands = try AppFixtures.sessionFiles.flatMap { AppFixtures.parser.parse(try AppFixtures.text($0)).hands }
        // "Total pot $4.73" no arquivo; $0.28 de uncalled voltaram para o Hero e não entram.
        let showdown = try #require(hands.first { $0.handID == "HD3163432958" })
        #expect(HandShareCard.finalPot(in: HandReplay(hand: showdown)) == Cents(473))
        // Walk no BB: "Total pot $0.1", com $0.05 de uncalled devolvido.
        let walk = try #require(hands.first { $0.handID == "HD3163432917" })
        #expect(HandShareCard.finalPot(in: HandReplay(hand: walk)) == Cents(10))
    }

    @Test func fileNamesAreSafe() {
        #expect(ShareRenderer.fileSafe("Sessão 20/12, 14:00") == "Sessão 20-12, 14-00")
    }
}
