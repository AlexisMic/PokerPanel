import CoreTransferable
import ImageIO
import PokerCore
import SwiftUI
import UniformTypeIdentifiers

// Exportar uma análise do coach ou uma mão, em PDF ou PNG, com a marca PokerPanel discreta no rodapé.
// Tudo renderizado no app com `ImageRenderer`; o arquivo só é gerado quando o usuário escolhe o destino.

enum ShareFormat: Sendable, CaseIterable {
    case pdf, png

    var contentType: UTType {
        switch self {
        case .pdf: .pdf
        case .png: .png
        }
    }

    var fileExtension: String {
        switch self {
        case .pdf: "pdf"
        case .png: "png"
        }
    }
}

/// O que o `ShareMenu` sabe exportar.
protocol ShareableDocument: Sendable {
    /// Nome do arquivo sem extensão.
    var baseName: String { get }
    @MainActor func data(_ format: ShareFormat) throws -> Data
}

extension ShareableDocument {
    func fileName(_ format: ShareFormat) -> String { "\(ShareRenderer.fileSafe(baseName)).\(format.fileExtension)" }
}

/// Análise do coach.
struct CoachReportShare: ShareableDocument {
    let report: CoachReport

    var baseName: String { "PokerPanel - \(report.periodLabel)" }

    func data(_ format: ShareFormat) throws -> Data {
        try ShareRenderer.data(ReportShareCard(report: report), format)
    }
}

/// A mão inteira com a análise de cada decisão.
struct HandAnalysisShare: ShareableDocument {
    let hand: ParsedHand
    let analysis: HandAnalysis
    let coachNote: CoachAdvice.HandNote?
    /// Mesma unidade que o usuário está vendo no replayer.
    let inBB: Bool

    var baseName: String { "PokerPanel - \(hand.handID)" }

    func data(_ format: ShareFormat) throws -> Data {
        try ShareRenderer.data(HandAnalysisShareCard(self), format, colorScheme: .dark)
    }
}

/// Arquivos temporários entregues ao sistema. Quem recebe pode ler depois (AirDrop, Mail), então cada um só é
/// apagado quando outro é gerado mais de um dia depois.
enum ShareFile {
    static func write(_ data: Data, name: String,
                      root: URL = .temporaryDirectory.appending(path: "Share", directoryHint: .isDirectory)) throws -> URL {
        removeOld(in: root)
        let folder = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func removeOld(in root: URL) {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for folder in folders {
            guard let created = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate,
                  created < Date.now.addingTimeInterval(-86_400) else { continue }
            try? FileManager.default.removeItem(at: folder)
        }
    }
}

#if os(iOS)
/// `Transferable` tem um tipo de conteúdo fixo por tipo: um para PDF, outro para imagem.
struct SharedPDF<Document: ShareableDocument>: Transferable {
    let document: Document

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { item in
            SentTransferredFile(try ShareFile.write(try await item.document.data(.pdf), name: item.document.fileName(.pdf)))
        }
    }
}

struct SharedImage<Document: ShareableDocument>: Transferable {
    let document: Document

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { item in
            SentTransferredFile(try ShareFile.write(try await item.document.data(.png), name: item.document.fileName(.png)))
        }
    }
}
#endif

enum ShareRenderError: LocalizedError {
    case renderFailed
    var errorDescription: String? { String(localized: "Couldn't create the file to share.") }
}

@MainActor
enum ShareRenderer {
    /// Largura de A4 em pontos. A altura acompanha o conteúdo (uma página só, boa para ler no celular).
    static let pageWidth: CGFloat = 595

    static func data<V: View>(_ view: V, _ format: ShareFormat, colorScheme: ColorScheme = .light) throws -> Data {
        switch format {
        case .pdf: try pdf(view, colorScheme: colorScheme)
        case .png: try png(view, colorScheme: colorScheme)
        }
    }

    static func pdf<V: View>(_ view: V, colorScheme: ColorScheme = .light) throws -> Data {
        let renderer = ImageRenderer(content: printable(view, width: pageWidth, colorScheme: colorScheme))
        renderer.proposedSize = ProposedViewSize(width: pageWidth, height: nil)
        let data = NSMutableData()
        var failed = true
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let consumer = CGDataConsumer(data: data as CFMutableData),
                  let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return }
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
            context.closePDF()
            failed = false
        }
        guard !failed, data.length > 0 else { throw ShareRenderError.renderFailed }
        return data as Data
    }

    /// A mesma página do PDF, em 2x.
    static func png<V: View>(_ view: V, colorScheme: ColorScheme = .light) throws -> Data {
        let renderer = ImageRenderer(content: printable(view, width: pageWidth, colorScheme: colorScheme))
        renderer.proposedSize = ProposedViewSize(width: pageWidth, height: nil)
        renderer.scale = 2
        guard let image = renderer.cgImage else { throw ShareRenderError.renderFailed }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil)
        else { throw ShareRenderError.renderFailed }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw ShareRenderError.renderFailed }
        return data as Data
    }

    /// Tema e fundo fixos: o arquivo fica igual em qualquer aparelho.
    private static func printable<V: View>(_ view: V, width: CGFloat, colorScheme: ColorScheme = .light) -> some View {
        WholePointHeight { view.frame(width: width) }
            .background(colorScheme == .dark ? Color(white: 0.13) : .white)
            .environment(\.colorScheme, colorScheme)
    }

    nonisolated static func fileSafe(_ name: String) -> String {
        name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: "-")
    }
}

/// Arredonda a altura para cima. Com altura fracionária, a última linha de pixels da imagem fica transparente.
private struct WholePointHeight: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(proposal) ?? .zero
        return CGSize(width: size.width, height: size.height.rounded(.up))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: proposal)
    }
}

// MARK: Rodapé

struct ShareBrandFooter: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "suit.spade.fill")
            Text(verbatim: "PokerPanel").fontWeight(.semibold)
            Text("· poker analysis and coach").foregroundStyle(.secondary)
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.primary.opacity(0.7))
    }
}

// MARK: Análise

/// Layout de impressão da análise: cabeçalho com avatar, resultado, leaks, pontos fortes, mãos e plano.
struct ReportShareCard: View {
    let report: CoachReport

    var body: some View {
        let advice = report.advice
        let results = report.export.results
        let handNotes = Self.handNotes(of: report)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(report.periodLabel).font(.title.bold())
                Text(report.createdAt, format: .dateTime.day().month(.wide).year())
                    .font(.subheadline).foregroundStyle(.secondary)
            }

            AnalysisProfileCard(export: report.export)

            HStack(spacing: 18) {
                metric("Hands", Format.integer(results.hands))
                metric("Result", Format.usd(results.netUSD), color: Color.result(results.netUSD))
                if let bb = results.bbPer100 { metric("bb/100", Format.decimal(bb)) }
                if let ev = results.evBBPer100 { metric("EV bb/100", Format.decimal(ev)) }
            }

            Text(advice.summary)

            block("Leaks") {
                ForEach(advice.leaks.sorted { $0.priority < $1.priority }) { leak in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "P\(leak.priority) · \(leak.title)").font(.headline)
                        Text(leak.evidence).font(.callout).foregroundStyle(.secondary)
                        Text(leak.fix).font(.callout)
                    }
                }
            }

            if !advice.strengths.isEmpty {
                block("Strengths") {
                    ForEach(advice.strengths, id: \.self) { Label($0, systemImage: "checkmark.circle").foregroundStyle(.green) }
                }
            }

            if !handNotes.isEmpty {
                block("Hand notes") {
                    ForEach(handNotes) { note in
                        HStack(alignment: .top, spacing: 8) {
                            Text(CoachReportContent.verdictLabel(note.verdict))
                                .font(.caption.bold())
                                .foregroundStyle(CoachReportContent.verdictColor(note.verdict))
                                .frame(width: 64, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                if let hand = report.export.keyHands.first(where: { $0.id == note.handID }) {
                                    HStack(spacing: 6) {
                                        Text(verbatim: hand.position).font(.caption.bold())
                                        CardsView(cards: hand.cards.split(separator: " ").compactMap { Card($0) }, size: 11)
                                        Text(verbatim: Self.netBB(hand.netBB))
                                            .font(.caption.weight(.semibold)).monospacedDigit()
                                            .foregroundStyle(Color.result(hand.netBB))
                                    }
                                }
                                Text(note.note).font(.callout)
                            }
                        }
                    }
                }
            }

            block("Plan for the next session") {
                ForEach(Array(advice.nextSessionPlan.enumerated()), id: \.offset) { index, item in
                    Text(verbatim: "\(index + 1). \(item)").font(.callout)
                }
            }

            Divider()
            ShareBrandFooter()
        }
        .padding(32)
        .foregroundStyle(.black)
    }

    /// Só notas de mãos que estão no export, como na tela do coach.
    static func handNotes(of report: CoachReport) -> [CoachAdvice.HandNote] {
        CoachVerifier.verify(report.advice, export: report.export).validHandNotes
    }

    static func netBB(_ value: Double) -> String {
        (value >= 0 ? "+" : "") + Format.decimal(value) + " bb"
    }

    private func metric(_ title: LocalizedStringKey, _ value: String, color: Color = .black) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: value).font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(color)
        }
    }

    private func block<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title3.bold())
            content()
        }
    }
}
