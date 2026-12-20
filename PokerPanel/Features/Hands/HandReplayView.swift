import PokerCore
import SwiftUI

struct HandReplayView: View {
    let handID: String
    @Environment(AppModel.self) private var model
    @State private var replay: HandReplay?
    @State private var rawText = ""
    @State private var stepIndex = 0
    @State private var showRaw = false
    @State private var failed = false

    var body: some View {
        Group {
            if let replay, replay.steps.indices.contains(stepIndex) {
                #if os(macOS)
                content(replay, replay.steps[stepIndex])
                #else
                ScrollView { content(replay, replay.steps[stepIndex]) }
                #endif
            } else if failed {
                ContentUnavailableView("Couldn't open the hand", systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .task {
            if let result = await model.replay(for: handID) {
                replay = result.replay
                rawText = result.rawText
                stepIndex = 0
            } else {
                failed = true
            }
        }
    }

    private func content(_ replay: HandReplay, _ step: HandReplay.Step) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(handID).font(.headline).textSelection(.enabled)
                Spacer()
                Text("Pot \(Format.money(step.pot))").font(.headline).monospacedDigit()
            }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(step.boards.enumerated()), id: \.offset) { _, board in
                    HStack(spacing: 4) {
                        ForEach(0..<5, id: \.self) { i in CardView(card: i < board.count ? board[i] : nil, size: 20) }
                    }
                }
            }

            Text(ReplayText.caption(step.event))
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 4) {
                ForEach(step.players) { player in
                    PlayerRow(player: player, bigBlind: replay.bigBlind)
                }
            }

            HStack {
                Button("Start", systemImage: "backward.end.fill") { stepIndex = 0 }
                Button("Previous", systemImage: "chevron.left") { stepIndex = max(0, stepIndex - 1) }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Text(verbatim: "\(stepIndex + 1)/\(replay.steps.count)").monospacedDigit().frame(minWidth: 50)
                Button("Next", systemImage: "chevron.right") { stepIndex = min(replay.steps.count - 1, stepIndex + 1) }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                Button("End", systemImage: "forward.end.fill") { stepIndex = replay.steps.count - 1 }
                Spacer()
                ShareLink(item: HandShare(replay: replay, stepIndex: stepIndex),
                          preview: SharePreview(Text(verbatim: "PokerPanel · \(handID)"))) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .help("Share this moment of the hand as an image")
            }
            .labelStyle(.iconOnly)

            DisclosureGroup("Original text", isExpanded: $showRaw) {
                ScrollView {
                    Text(rawText)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 220)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

private struct PlayerRow: View {
    let player: HandReplay.PlayerState
    let bigBlind: Cents

    var body: some View {
        HStack {
            Text(player.position?.rawValue ?? "—")
                .font(.caption.bold())
                .frame(width: 34, alignment: .leading)
            Text(player.isHero ? "Hero" : player.name)
                .fontWeight(player.isHero ? .bold : .regular)
                .frame(width: 80, alignment: .leading)
            CardsView(cards: player.cards.isEmpty ? [] : player.cards, size: 13)
                .frame(width: 64, alignment: .leading)
            Spacer()
            if player.committed.value > 0 {
                Text(verbatim: Format.money(player.committed)).monospacedDigit().foregroundStyle(.orange)
            }
            Text(verbatim: Format.money(player.stack))
                .monospacedDigit()
                .frame(width: 70, alignment: .trailing)
            Text(verbatim: bigBlind.value > 0 ? "\(Format.decimal(Double(player.stack.value) / Double(bigBlind.value))) bb" : "")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(player.isActor ? Color.accentColor.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .opacity(player.folded ? 0.4 : 1)
    }
}
