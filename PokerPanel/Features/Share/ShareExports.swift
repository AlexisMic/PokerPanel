import CoreTransferable
import ImageIO
import PokerCore
import SwiftUI
import UniformTypeIdentifiers

// Compartilhar uma análise (PDF) ou uma mão (PNG), com a marca PokerPanel discreta no rodapé.
// Tudo renderizado no app com `ImageRenderer`; o arquivo só é gerado quando o usuário escolhe o destino.

/// Análise do coach como PDF.
struct CoachReportShare: Transferable, Sendable {
    let report: CoachReport

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { item in
            try await MainActor.run { try ShareRenderer.pdf(ReportShareCard(report: item.report)) }
        }
        .suggestedFileName { "PokerPanel - \(ShareRenderer.fileSafe($0.report.periodLabel)).pdf" }
    }
}

/// A mão inteira com a análise de cada decisão, como PDF.
struct HandAnalysisShare: Transferable, Sendable {
    let hand: ParsedHand
    let analysis: HandAnalysis
    let coachNote: CoachAdvice.HandNote?
    /// Mesma unidade que o usuário está vendo no replayer.
    let inBB: Bool

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { item in
            try await MainActor.run { try ShareRenderer.pdf(HandAnalysisShareCard(item), colorScheme: .dark) }
        }
        .suggestedFileName { "PokerPanel - \($0.hand.handID).pdf" }
    }
}

/// Um momento de uma mão (o passo aberto no replayer) como imagem.
struct HandShare: Transferable, Sendable {
    let replay: HandReplay
    let stepIndex: Int

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            try await MainActor.run { try ShareRenderer.png(HandShareCard(replay: item.replay, stepIndex: item.stepIndex)) }
        }
        .suggestedFileName { "PokerPanel - \($0.replay.handID).png" }
    }
}

enum ShareRenderError: LocalizedError {
    case renderFailed
    var errorDescription: String? { String(localized: "Couldn't create the file to share.") }
}

@MainActor
enum ShareRenderer {
    /// Largura de A4 em pontos. A altura acompanha o conteúdo (uma página só, boa para ler no celular).
    static let pageWidth: CGFloat = 595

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

    static func png<V: View>(_ view: V, width: CGFloat = 420) throws -> Data {
        let renderer = ImageRenderer(content: printable(view, width: width))
        renderer.scale = 3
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
        view
            .frame(width: width)
            .background(colorScheme == .dark ? Color(white: 0.13) : .white)
            .environment(\.colorScheme, colorScheme)
    }

    nonisolated static func fileSafe(_ name: String) -> String {
        name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: "-")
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

// MARK: Mão

/// Cartão de uma mão: mesa no passo escolhido, board, pote e o que aconteceu. Oponentes só pela posição.
struct HandShareCard: View {
    let replay: HandReplay
    let stepIndex: Int

    var body: some View {
        let step = replay.steps[min(max(stepIndex, 0), replay.steps.count - 1)]
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(verbatim: "NL\(replay.bigBlind.value)").font(.headline)
                Spacer()
                Text("Pot \(Format.money(displayedPot(step)))").font(.headline).monospacedDigit()
            }
            if step.boards.contains(where: { !$0.isEmpty }) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(step.boards.enumerated()), id: \.offset) { _, board in
                        HStack(spacing: 4) {
                            ForEach(0..<5, id: \.self) { i in CardView(card: i < board.count ? board[i] : nil, size: 22) }
                        }
                    }
                }
            }
            Text(ReplayText.caption(step.event)).font(.title3.weight(.semibold))

            VStack(spacing: 4) {
                ForEach(step.players) { player in
                    HStack {
                        Text(player.position?.rawValue ?? "—").font(.caption.bold()).frame(width: 36, alignment: .leading)
                        Text(verbatim: player.isHero ? "Hero" : "")
                            .fontWeight(.bold)
                            .frame(width: 44, alignment: .leading)
                        CardsView(cards: player.cards, size: 14)
                        Spacer()
                        if player.committed.value > 0 {
                            Text(verbatim: Format.money(player.committed)).monospacedDigit().foregroundStyle(.orange)
                        }
                        Text(verbatim: stackText(player.stack))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                            .frame(minWidth: 84, alignment: .trailing)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(player.isActor ? Color.accentColor.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                    .opacity(player.folded ? 0.4 : 1)
                }
            }
            Divider()
            ShareBrandFooter()
        }
        .padding(20)
        .foregroundStyle(.black)
    }

    /// Depois do pagamento o pote do passo é zero; mostra o pote final (prêmios + rake/jackpot, sem o uncalled
    /// devolvido), igual ao "Total pot" do arquivo.
    private func displayedPot(_ step: HandReplay.Step) -> Cents {
        step.pot.value == 0 ? (Self.finalPot(in: replay) ?? step.pot) : step.pot
    }

    static func finalPot(in replay: HandReplay) -> Cents? {
        for case let .payout(payouts, fees) in replay.steps.map(\.event) {
            return payouts.reduce(fees) { $0 + $1.amount }
        }
        return nil
    }


    private func stackText(_ stack: Cents) -> String {
        guard replay.bigBlind.value > 0 else { return Format.money(stack) }
        return Format.decimal(Double(stack.value) / Double(replay.bigBlind.value)) + " bb"
    }
}
