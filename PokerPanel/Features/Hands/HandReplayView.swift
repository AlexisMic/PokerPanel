import PokerCore
import SwiftUI

struct HandReplayView: View {
    let handID: String
    @Environment(AppModel.self) private var model
    @State private var replay: HandReplay?
    @State private var analysis: HandAnalysis?
    @State private var rawText = ""
    @State private var stepIndex = 0
    @State private var showRaw = false
    @State private var failed = false
    @AppStorage("replayer.amountsInBB") private var inBB = true

    /// Largura a partir da qual a análise fica ao lado da mesa.
    private static let sideBySideWidth: CGFloat = 860

    var body: some View {
        Group {
            if let replay, replay.steps.indices.contains(stepIndex) {
                // Larguras explícitas em cada coluna: o conteúdo nunca negocia largura com o GeometryReader
                // (sem isso o HSplitView e o GeometryReader entram em loop de layout).
                GeometryReader { geo in
                    let width = geo.size.width
                    if width >= Self.sideBySideWidth {
                        let panelWidth = min(380, (width * 0.36).rounded())
                        let mainWidth = width - panelWidth - 1
                        HStack(spacing: 0) {
                            ScrollView { main(replay, width: mainWidth - 32).padding(16) }
                                .frame(width: mainWidth)
                            Divider()
                            ScrollViewReader { proxy in
                                ScrollView { panel(replay).frame(width: panelWidth - 32).padding(16) }
                                    .onChange(of: currentDecision(replay)?.id) { _, id in
                                        guard let id else { return }
                                        withAnimation(.easeOut(duration: 0.2)) {
                                            proxy.scrollTo(HandAnalysisPanel.scrollID(id), anchor: .center)
                                        }
                                    }
                            }
                            .frame(width: panelWidth)
                        }
                    } else {
                        let content = max(width - 32, 200)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 20) {
                                main(replay, width: content)
                                Divider()
                                panel(replay)
                            }
                            .frame(width: content)
                            .padding(16)
                        }
                        .frame(width: width)
                    }
                }
            } else if failed {
                ContentUnavailableView("Couldn't open the hand", systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .task(id: handID) { await load() }
    }

    private func load() async {
        // Já carregada (a task pode reiniciar sem a mão mudar): não refaz nada.
        if replay?.handID == handID, analysis?.handID == handID { return }
        replay = nil
        analysis = nil
        failed = false
        guard let result = await model.replay(for: handID) else {
            failed = true
            return
        }
        replay = result.replay
        rawText = result.rawText
        stepIndex = 0
        if model.coachReports.isEmpty { await model.loadCoachReports() }
        let hand = result.hand
        let computed = await Task.detached(priority: .userInitiated) { HandAnalysis(hand: hand) }.value
        guard !Task.isCancelled, computed.handID == handID else { return }
        analysis = computed
    }

    // MARK: Coluna principal

    private func main(_ replay: HandReplay, width: CGFloat) -> some View {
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
                .frame(width: width, height: (width / 1.75).rounded())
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
                           verdicts: heroVerdictsByStep(replay)) { stepIndex = $0 }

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
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .help("Share this moment of the hand as an image")
        }
        .labelStyle(.iconOnly)
    }

    private func panel(_ replay: HandReplay) -> some View {
        HandAnalysisPanel(analysis: analysis, coachNote: coachNote,
                          amount: ReplayAmount(bigBlind: replay.bigBlind, inBB: inBB),
                          currentDecision: currentDecision(replay)?.id) { decision in
            let steps = heroSteps(replay)
            if steps.indices.contains(decision.id) { stepIndex = steps[decision.id] }
        }
    }

    // MARK: Passos ↔ decisões

    /// Índices dos passos com ação do Hero, na ordem (o n-ésimo corresponde à decisão n da análise).
    private func heroSteps(_ replay: HandReplay) -> [Int] {
        replay.steps.filter { step in
            if case let .action(action) = step.event { action.player == ParsedHand.heroName } else { false }
        }
        .map(\.index)
    }

    private func currentDecision(_ replay: HandReplay) -> HandAnalysis.Decision? {
        guard let analysis, let ordinal = heroSteps(replay).firstIndex(of: stepIndex),
              analysis.decisions.indices.contains(ordinal) else { return nil }
        return analysis.decisions[ordinal]
    }

    private func heroVerdictsByStep(_ replay: HandReplay) -> [Int: HandAnalysis.Verdict] {
        guard let analysis else { return [:] }
        var result: [Int: HandAnalysis.Verdict] = [:]
        for (ordinal, step) in heroSteps(replay).enumerated() where analysis.decisions.indices.contains(ordinal) {
            if let verdict = analysis.decisions[ordinal].verdict { result[step] = verdict }
        }
        return result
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

/// Linha do tempo: uma linha por street com as ações em chips; clicar leva ao passo.
private struct StreetTimeline: View {
    let replay: HandReplay
    let amount: ReplayAmount
    let stepIndex: Int
    let verdicts: [Int: HandAnalysis.Verdict]
    let onSelect: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Street.allCases, id: \.self) { street in
                let steps = replay.steps.filter { step in
                    guard step.street == street, case .action = step.event else { return false }
                    return true
                }
                if !steps.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ReplayText.streetName(street)).font(.caption.bold())
                            if let board = steps.first?.boards.first, !board.isEmpty {
                                CardsView(cards: board, size: 9)
                            }
                        }
                        .frame(width: 92, alignment: .leading)
                        FlowLayout(spacing: 4) {
                            ForEach(steps) { step in chip(step) }
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    private func chip(_ step: HandReplay.Step) -> some View {
        guard case let .action(action) = step.event else { return AnyView(EmptyView()) }
        let isHero = action.player == ParsedHand.heroName
        let position = replay.steps[0].players.first { $0.name == action.player }?.position?.rawValue ?? "—"
        let current = step.index == stepIndex
        let verdict = verdicts[step.index]
        return AnyView(
            Button { onSelect(step.index) } label: {
                HStack(spacing: 3) {
                    if isHero, let verdict {
                        Circle().fill(AnalysisText.color(verdict)).frame(width: 6, height: 6)
                    }
                    Text(verbatim: isHero ? "\(position) Hero" : position).fontWeight(isHero ? .bold : .semibold)
                    Text(verbatim: amount.label(action))
                }
                .font(.caption)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(current ? Color.accentColor.opacity(0.3) : action.kind == .fold ? Color.clear : Color.secondary.opacity(0.12),
                            in: Capsule())
                .overlay(Capsule().strokeBorder(current ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: 1))
                .foregroundStyle(action.kind == .fold ? .secondary : .primary)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        )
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
