import PokerCore
import SwiftUI

/// "E se?": refaz a análise com outra mão do Hero ou outro perfil dos oponentes e compara com o veredito oficial,
/// que não muda. Tudo local.
struct WhatIfPanel: View {
    let hand: ParsedHand
    let official: HandAnalysis
    let amount: ReplayAmount
    /// Cartas da hipótese; `nil` = as da mão. Fica no replayer para sobreviver à troca de layout.
    @Binding var cards: [Card]?

    @Environment(AppModel.self) private var model
    /// `nil` até carregar o que está salvo na mão.
    @State private var styles: [String: VillainStyle]?
    @State private var result: (whatIf: WhatIf, analysis: HandAnalysis)?

    private var whatIf: WhatIf { WhatIf(heroCards: cards, villainStyles: styles ?? [:]) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("What if?").font(.title3.bold())
                Text("See how the verdicts change with another hand or another kind of opponent. The betting line stays the same, and so does the official verdict.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            heroHand
            opponents
            comparison
        }
        .task { styles = await model.villainStyles(for: hand.handID) }
        .task(id: whatIf) { await recalculate() }
    }

    private func recalculate() async {
        let request = whatIf
        guard request.changes(hand) else { return }
        // Trocar as duas cartas em seguida não dispara o solver duas vezes.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        let analysis = await model.analysis(for: hand, whatIf: request)
        guard !Task.isCancelled else { return }
        result = (request, analysis)
    }

    // MARK: Controles

    private var heroHand: some View {
        let current = cards ?? hand.heroCards
        return HStack(spacing: 6) {
            Text("Hero's hand").font(.callout.weight(.medium))
            Spacer()
            if cards != nil {
                Button("Original hand") { cards = nil }
                    .linkButtonStyle()
                    .font(.caption)
            }
            ForEach(current.indices, id: \.self) { slot in
                CardPickerButton(card: current[slot],
                                 unavailable: hand.cardsUnavailableToHero.union(current.indices.filter { $0 != slot }.map { current[$0] })) { card in
                    var changed = current
                    changed[slot] = card
                    cards = Set(changed) == Set(hand.heroCards) ? nil : changed
                }
            }
        }
    }

    @ViewBuilder
    private var opponents: some View {
        let players = hand.opponentsFacingHero
        if !players.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(players, id: \.self) { player in
                    HStack {
                        Text("Opponent · \(hand.position(of: player)?.rawValue ?? "—")", comment: "What-if panel: opponent by table position")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Picker("Opponent's profile", selection: style(of: player)) {
                            ForEach(VillainStyle.allCases, id: \.self) { Text(verbatim: AnalysisText.name($0)).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    Text(verbatim: AnalysisText.summary(styles?[player] ?? .gto))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("The profile is saved with the hand. It changes the range of each preflop action and, heads-up, how the opponent bets, raises and calls after the flop: the verdict becomes your best response to that. With three or more players, only the preflop ranges change. The numbers of each profile are estimates.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .disabled(styles == nil)
        }
    }

    private func style(of player: String) -> Binding<VillainStyle> {
        Binding {
            styles?[player] ?? .gto
        } set: { style in
            guard var changed = styles else { return }
            changed[player] = style == .gto ? nil : style
            styles = changed
            model.saveVillainStyles(changed, for: hand.handID)
        }
    }

    // MARK: Comparação

    @ViewBuilder
    private var comparison: some View {
        if whatIf.changes(hand) {
            if let result, result.whatIf == whatIf {
                ForEach(Array(zip(official.decisions, result.analysis.decisions)), id: \.0.id) { before, after in
                    WhatIfDecisionCard(official: before, changed: after, amount: amount)
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Recalculating…").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Uma decisão com o veredito oficial e o da hipótese, e a explicação do segundo.
struct WhatIfDecisionCard: View {
    let official: HandAnalysis.Decision
    let changed: HandAnalysis.Decision
    let amount: ReplayAmount

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "\(ReplayText.streetName(official.street)) · \(amount.label(official.action))").font(.callout.bold())
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Text("Official", comment: "What-if panel: row with the official verdict").foregroundStyle(.secondary)
                    VerdictChips(decision: official)
                }
                GridRow {
                    Text("What if?").foregroundStyle(.secondary)
                    VerdictChips(decision: changed)
                }
            }
            .font(.caption)
            if let reason = AnalysisText.reason(changed) {
                Text(verbatim: reason).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if let sizing = changed.sizing {
                Text(verbatim: AnalysisText.reason(sizing, bigBlind: amount.bigBlind, amount: amount, villain: changed.gto?.villain ?? .gto))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let gto = changed.gto {
                Text(verbatim: AnalysisText.strategy(gto, amount: amount))
                    .font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                if let warning = AnalysisText.rarePlay(gto) {
                    Label { Text(verbatim: warning) } icon: { Image(systemName: "exclamationmark.triangle") }
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let turningPoint = changed.turningPoint {
                Text(verbatim: AnalysisText.turningPoint(turningPoint, official: official.turningPoint))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if changed.turningPoint == nil, let equityChange {
                Text(verbatim: equityChange)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }
}

private extension WhatIfDecisionCard {
    /// Mesma equity que a frase do veredito usa: a realizada quando as duas análises têm, senão a crua.
    var equityChange: String? {
        if let before = official.realizedEquity, let after = changed.realizedEquity {
            return String(localized: "Equity it realizes after the flop: \(Format.percent(before)) → \(Format.percent(after))", comment: "What-if panel: official equity, then the changed one")
        }
        guard let before = official.equityVsRange, let after = changed.equityVsRange else { return nil }
        return String(localized: "Equity vs estimated range: \(Format.percent(before)) → \(Format.percent(after))", comment: "What-if panel: official equity, then the changed one")
    }
}

/// Carta que abre uma grade com o baralho. As de `unavailable` aparecem apagadas.
private struct CardPickerButton: View {
    let card: Card
    let unavailable: Set<Card>
    let onPick: (Card) -> Void
    @State private var isPresented = false

    var body: some View {
        Button { isPresented = true } label: { CardView(card: card, size: 17) }
            .buttonStyle(.plain)
            .help("Change card")
            .accessibilityLabel(Text("Change card"))
            .accessibilityValue(Text(verbatim: card.description))
            .popover(isPresented: $isPresented) {
                Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                    ForEach(Card.Suit.allCases, id: \.self) { suit in
                        GridRow {
                            ForEach(Card.Rank.allCases.reversed(), id: \.self) { rank in cell(Card(rank: rank, suit: suit)) }
                        }
                    }
                }
                .padding(12)
                .presentationCompactAdaptation(.popover)
            }
    }

    private func cell(_ option: Card) -> some View {
        let isUnavailable = unavailable.contains(option)
        return Button {
            onPick(option)
            isPresented = false
        } label: {
            Text(verbatim: "\(option.rank.symbol)\(CardView.symbol(option.suit))")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 23, height: 28)
                .background(CardView.color(option.suit), in: RoundedRectangle(cornerRadius: 4))
                .overlay {
                    if option == card { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary, lineWidth: 2) }
                }
        }
        .buttonStyle(.plain)
        .disabled(isUnavailable)
        .opacity(isUnavailable ? 0.2 : 1)
    }
}
