import PokerCore
import SwiftUI

struct HandReplayView: View {
    let handID: String
    @Environment(AppModel.self) private var model
    @State private var replay: HandReplay?
    @State private var hand: ParsedHand?
    @State private var analysis: HandAnalysis?
    @State private var rawText = ""
    @State private var stepIndex = 0
    @State private var showRaw = false
    @State private var failed = false
    @AppStorage("replayer.amountsInBB") private var inBB = true

    /// Largura a partir da qual a análise fica ao lado da mesa.
    private static let sideBySideWidth: CGFloat = 860

    @State private var isWide = false

    var body: some View {
        Group {
            if let replay, replay.steps.indices.contains(stepIndex) {
                if isWide {
                    HStack(spacing: 0) {
                        ScrollView { main(replay).padding(16) }
                            .frame(maxWidth: .infinity)
                        Divider()
                        ScrollViewReader { proxy in
                            ScrollView { panel(replay).padding(16) }
                                .onChange(of: currentDecision(replay)?.id) { _, id in
                                    guard let id else { return }
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        proxy.scrollTo(HandAnalysisPanel.scrollID(id), anchor: .center)
                                    }
                                }
                        }
                        .frame(width: 360)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            main(replay)
                            Divider()
                            panel(replay)
                        }
                        .padding(16)
                    }
                }
            } else if failed {
                ContentUnavailableView("Couldn't open the hand", systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Mede a largura sem GeometryReader no meio do conteúdo: só muda de layout ao cruzar o limite,
        // com folga para não oscilar (o conteúdo nunca impõe largura ao painel do HSplitView).
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            let wide = isWide ? width >= Self.sideBySideWidth - 40 : width >= Self.sideBySideWidth
            if wide != isWide { isWide = wide }
        }
        .task(id: handID) { await load() }
    }

    private func load() async {
        if replay?.handID == handID { return }
        replay = nil
        analysis = nil
        failed = false
        guard let result = await model.replay(for: handID) else {
            failed = true
            return
        }
        guard !Task.isCancelled else { return }
        replay = result.replay
        hand = result.hand
        rawText = result.rawText
        stepIndex = 0
        let computed = await model.analysis(for: result.hand)
        guard !Task.isCancelled, computed.handID == handID else { return }
        analysis = computed
        if !model.didLoadCoachReports { await model.loadCoachReports() }
    }

    // MARK: Coluna principal

    private func main(_ replay: HandReplay) -> some View {
        let step = replay.steps[stepIndex]
        let amount = ReplayAmount(bigBlind: replay.bigBlind, inBB: inBB)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(handID).font(.headline).textSelection(.enabled)
                Spacer()
                Picker("Amounts", selection: $inBB) {
                    Text(verbatim: "bb").tag(true)
                    Text(verbatim: "$").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Show amounts in big blinds or dollars")
            }

            ReplayTableView(step: step, amount: amount, heroVerdict: currentDecision(replay)?.verdict)
                .aspectRatio(1.75, contentMode: .fit)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)

            HStack(spacing: 8) {
                Image(systemName: AnalysisText.symbol(currentDecision(replay)?.verdict))
                    .foregroundStyle(AnalysisText.color(currentDecision(replay)?.verdict))
                    .opacity(currentDecision(replay) == nil ? 0 : 1)
                Text(caption(step.event, amount: amount))
                    .font(.title3.weight(.semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            controls(replay)

            StreetTimeline(replay: replay, amount: amount, stepIndex: stepIndex,
                           verdicts: analysis.map(replay.heroVerdicts) ?? [:]) { stepIndex = $0 }

            DisclosureGroup("Original text", isExpanded: $showRaw) {
                ScrollView {
                    Text(rawText)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 220)
            }
        }
    }

    private func controls(_ replay: HandReplay) -> some View {
        HStack {
            Button("Start", systemImage: "backward.end.fill") { stepIndex = 0 }
            Button("Previous street", systemImage: "backward.fill") { stepIndex = previousStreetStart(replay) }
                .keyboardShortcut(.upArrow, modifiers: [])
            Button("Previous", systemImage: "chevron.left") { stepIndex = max(0, stepIndex - 1) }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Text(verbatim: "\(stepIndex + 1)/\(replay.steps.count)").monospacedDigit().frame(minWidth: 50)
            Button("Next", systemImage: "chevron.right") { stepIndex = min(replay.steps.count - 1, stepIndex + 1) }
                .keyboardShortcut(.rightArrow, modifiers: [])
            Button("Next street", systemImage: "forward.fill") { stepIndex = nextStreetStart(replay) }
                .keyboardShortcut(.downArrow, modifiers: [])
            Button("End", systemImage: "forward.end.fill") { stepIndex = replay.steps.count - 1 }
            Spacer()
            ShareLink(item: HandShare(replay: replay, stepIndex: stepIndex),
                      preview: SharePreview(Text(verbatim: "PokerPanel · \(handID)"))) {
                Label("Share Image", systemImage: "photo")
            }
            .help("Share this moment of the hand as an image")
            if let hand, hand.handID == replay.handID, let analysis {
                ShareLink(item: HandAnalysisShare(hand: hand, analysis: analysis, coachNote: coachNote, inBB: inBB),
                          preview: SharePreview(Text(verbatim: "PokerPanel · \(handID)"))) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .help("Share the hand and its analysis as a PDF")
            } else {
                Button("Share", systemImage: "square.and.arrow.up") {}
                    .disabled(true)
            }
        }
        .labelStyle(.iconOnly)
    }

    private func panel(_ replay: HandReplay) -> some View {
        HandAnalysisPanel(analysis: analysis, coachNote: coachNote,
                          amount: ReplayAmount(bigBlind: replay.bigBlind, inBB: inBB),
                          currentDecision: currentDecision(replay)?.id) { decision in
            let steps = replay.heroSteps
            if steps.indices.contains(decision.id) { stepIndex = steps[decision.id] }
        }
    }

    // MARK: Passos ↔ decisões

    private func currentDecision(_ replay: HandReplay) -> HandAnalysis.Decision? {
        guard let analysis, let ordinal = replay.heroSteps.firstIndex(of: stepIndex),
              analysis.decisions.indices.contains(ordinal) else { return nil }
        return analysis.decisions[ordinal]
    }

    private func streetStarts(_ replay: HandReplay) -> [Int] {
        replay.steps.filter { step in
            switch step.event {
            case .blinds, .street, .showdown, .payout: true
            case .action: false
            }
        }
        .map(\.index)
    }

    private func nextStreetStart(_ replay: HandReplay) -> Int {
        streetStarts(replay).first { $0 > stepIndex } ?? replay.steps.count - 1
    }

    private func previousStreetStart(_ replay: HandReplay) -> Int {
        streetStarts(replay).last { $0 < stepIndex } ?? 0
    }

    private var coachNote: CoachAdvice.HandNote? {
        model.coachReports.lazy.flatMap(\.advice.handNotes).first { $0.handID == handID }
    }

    private func caption(_ event: HandReplay.Event, amount: ReplayAmount) -> String {
        guard inBB else { return ReplayText.caption(event) }
        return ReplayText.caption(event, money: amount.callAsFunction)
    }
}

/// Layout simples que quebra a linha quando os itens não cabem.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let available = proposal.width ?? .infinity
        let rows = arrange(width: available, subviews: subviews)
        // Ocupa a largura proposta quando ela é finita: o tamanho não depende do conteúdo.
        let width = available.isFinite ? available : (rows.map(\.width).max() ?? 0)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.items.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.items.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.items.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.items.append(index)
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}
