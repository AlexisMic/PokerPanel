import PokerCore
import SwiftUI

/// Página de uma mão (PDF ou imagem): resultado, stacks, mesa final, ações por street e o mesmo painel de análise do replayer.
/// Oponentes só pela posição.
struct HandAnalysisShareCard: View {
    private let hand: ParsedHand
    private let analysis: HandAnalysis
    private let coachNote: CoachAdvice.HandNote?
    private let replay: HandReplay
    private let amount: ReplayAmount

    init(_ share: HandAnalysisShare) {
        hand = share.hand
        analysis = share.analysis
        coachNote = share.coachNote
        replay = HandReplay(hand: share.hand)
        amount = ReplayAmount(bigBlind: share.hand.bigBlind, inBB: share.inBB)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            startingStacks
            if let step = Self.tableStep(in: replay) {
                ReplayTableView(step: step, amount: amount, showsOpponentNames: false)
                    .frame(height: 300)
                    .padding(.bottom, 14)
            }
            if let payout {
                Text(verbatim: payout).font(.callout.weight(.semibold))
            }
            StreetTimeline(replay: replay, amount: amount, verdicts: replay.heroVerdicts(analysis))
            Divider()
            HandAnalysisPanel(analysis: analysis, coachNote: coachNote.map(CoachNoteState.current), amount: amount, currentDecision: nil) { _ in }
            Divider()
            ShareBrandFooter()
        }
        .padding(32)
        .foregroundStyle(.primary)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(verbatim: (["NL\(hand.bigBlind.value)"] + [hand.heroPosition?.rawValue].compactMap(\.self)).joined(separator: " · "))
                        .font(.title2.bold())
                    CardsView(cards: hand.heroCards, size: 17)
                }
                Text(hand.playedAt, format: .dateTime.day().month(.wide).year())
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(verbatim: (hand.heroNet.value > 0 ? "+" : "") + amount(hand.heroNet))
                    .font(.title2.bold())
                    .foregroundStyle(Color.result(Double(hand.heroNet.value)))
                if let pot = Self.finalPot(in: replay) {
                    Text("Pot \(amount(pot))").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
        }
    }

    private var startingStacks: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Starting stacks").font(.caption.bold()).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(hand.seats.filter(\.isDealtIn), id: \.seat) { seat in
                    let isHero = seat.player == ParsedHand.heroName
                    VStack(spacing: 2) {
                        Text(verbatim: seat.position?.rawValue ?? "—").font(.caption2.bold())
                            .foregroundStyle(isHero ? .primary : .secondary)
                        Text(verbatim: amount(seat.startingStack)).font(.caption.weight(.semibold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
                    .background(isHero ? Color.accentColor.opacity(0.3) : Color.secondary.opacity(0.1),
                                in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
    }

    /// Pote final (prêmios + rake/jackpot, sem o uncalled devolvido), igual ao "Total pot" do arquivo.
    static func finalPot(in replay: HandReplay) -> Cents? {
        for case let .payout(payouts, fees) in replay.steps.map(\.event) {
            return payouts.reduce(fees) { $0 + $1.amount }
        }
        return nil
    }

    /// Quem levou o pote, pela posição.
    private var payout: String? {
        guard let event = replay.steps.last?.event, case .payout = event else { return nil }
        return ReplayText.caption(event, money: amount.callAsFunction, name: Self.publicName(in: hand))
    }

    static func publicName(in hand: ParsedHand) -> (String) -> String {
        { $0 == ParsedHand.heroName ? $0 : hand.position(of: $0)?.rawValue ?? "—" }
    }

    /// O passo que resume a mão: o showdown (board completo e cartas mostradas) ou, sem ele, a última ação.
    /// O pagamento não serve: o pote já foi zerado.
    static func tableStep(in replay: HandReplay) -> HandReplay.Step? {
        replay.steps.last { step in
            if case .payout = step.event { false } else { true }
        }
    }
}
