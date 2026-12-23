import Foundation
import ImageIO
import PDFKit
import PokerCore
import Testing
@testable import PokerPanel

/// Arquivos de compartilhamento gerados no app (PDF e imagem da análise e da mão).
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

    /// A mão exportada leva todas as decisões, a nota do coach e nenhum nome de oponente.
    @Test(arguments: [true, false])
    func handAnalysisBecomesAPDF(inBB: Bool) throws {
        let hands = try AppFixtures.sessionFiles.flatMap { AppFixtures.parser.parse(try AppFixtures.text($0)).hands }
        // O maior pote que o Hero levou até o showdown decidindo no river: passa por todas as partes do PDF.
        let hand = try #require(hands.filter { hand in
            hand.shownCards.count >= 2 && hand.shownCards[ParsedHand.heroName] != nil
                && hand.actions(on: .river).contains { $0.player == ParsedHand.heroName }
        }.max { $0.pot.total < $1.pot.total })
        let analysis = HandAnalysis(hand: hand)
        #expect(!analysis.decisions.isEmpty)
        let note = try JSONDecoder().decode(CoachAdvice.HandNote.self, from: Data("""
        {"handID":"\(hand.handID)","verdict":"good","note":"Nota do coach"}
        """.utf8))
        let share = HandAnalysisShare(hand: hand, analysis: analysis, coachNote: note, inBB: inBB)
        let data = try share.data(.pdf)
        let document = try #require(PDFDocument(data: data))
        #expect(document.pageCount == 1)
        let text = try #require(document.string)
        #expect(text.contains("Nota do coach"))
        for decision in analysis.decisions {
            let verdict = try #require(AnalysisText.verdict(of: decision))
            #expect(text.contains(verdict))
            if let sizing = decision.sizing { #expect(text.contains(AnalysisText.verdict(of: sizing))) }
        }
        for seat in hand.seats where seat.player != ParsedHand.heroName {
            #expect(!text.contains(seat.player.prefix(8)))
        }
        // A imagem é a mesma página do PDF, em 2x.
        let png = try share.data(.png)
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let page = try #require(document.page(at: 0)).bounds(for: .mediaBox)
        #expect(CGFloat(image.width) == page.width * 2)
        #expect(CGFloat(image.height) == page.height * 2)
        // Fundo até a última linha: altura fracionária deixava um risco transparente embaixo.
        let lastRow = try #require(image.cropping(to: CGRect(x: 0, y: image.height - 1, width: image.width, height: 1)))
        var pixel = [UInt8](repeating: 0, count: 4)
        try pixel.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                 space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(lastRow, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        #expect(pixel[3] == 255)
        if inBB {
            Attachment.record(Array(data), named: "hand-analysis.pdf")
            Attachment.record(Array(png), named: "hand-analysis.png")
        }
    }

    /// Sem showdown a mesa mostra a última ação, nunca o pagamento (pote zerado).
    @Test func sharedTableNeverShowsThePayoutStep() throws {
        for hand in AppFixtures.parser.parse(try AppFixtures.text(AppFixtures.sessionFiles[0])).hands {
            let step = try #require(HandAnalysisShareCard.tableStep(in: HandReplay(hand: hand)))
            #expect(step.pot.value > 0)
        }
    }

    @Test func finalPotMatchesTotalPotWithoutUncalledBet() throws {
        let hands = try AppFixtures.sessionFiles.flatMap { AppFixtures.parser.parse(try AppFixtures.text($0)).hands }
        // "Total pot $4.73" no arquivo; $0.28 de uncalled voltaram para o Hero e não entram.
        let showdown = try #require(hands.first { $0.handID == "HD3163432958" })
        #expect(HandAnalysisShareCard.finalPot(in: HandReplay(hand: showdown)) == Cents(473))
        // Walk no BB: "Total pot $0.1", com $0.05 de uncalled devolvido.
        let walk = try #require(hands.first { $0.handID == "HD3163432917" })
        #expect(HandAnalysisShareCard.finalPot(in: HandReplay(hand: walk)) == Cents(10))
    }

    /// O sistema recebe um arquivo de verdade, com nome e extensão certos, e dois envios não se sobrescrevem.
    @Test func sharedFilesAreWrittenWithTheirNames() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let share = CoachReportShare(report: try CoachReportsTests.report(0))
        let first = try ShareFile.write(Data("a".utf8), name: share.fileName(.pdf), root: root)
        let second = try ShareFile.write(Data("b".utf8), name: share.fileName(.pdf), root: root)
        #expect(first.lastPathComponent == "PokerPanel - Hoje.pdf")
        #expect(share.fileName(.png) == "PokerPanel - Hoje.png")
        #expect(try Data(contentsOf: first) == Data("a".utf8))
        #expect(try Data(contentsOf: second) == Data("b".utf8))
    }

    @Test func fileNamesAreSafe() {
        #expect(ShareRenderer.fileSafe("Sessão 20/12, 14:00") == "Sessão 20-12, 14-00")
    }
}
