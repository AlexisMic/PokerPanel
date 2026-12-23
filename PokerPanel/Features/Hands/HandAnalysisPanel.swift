import PokerCore
import SwiftUI

/// Painel com a análise de cada decisão do Hero, agrupada por street.
struct HandAnalysisPanel: View {
    let analysis: HandAnalysis?
    let coachNote: CoachNoteState?
    let amount: ReplayAmount
    /// Decisão do passo atual do replayer.
    let currentDecision: Int?
    let onSelect: (HandAnalysis.Decision) -> Void

    /// ID de rolagem do cartão da decisão (para o replayer rolar até a decisão atual).
    static func scrollID(_ decision: Int) -> String { "decision-\(decision)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Analysis").font(.title3.bold())
                Text("Every action gets a verdict, and bets and raises get another one for the size. Postflop heads-up: GTO solver on the estimated ranges of both players. Preflop: reference ranges. Preflop sizes and three or more players: approximate reference.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let coachNote {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Coach", systemImage: "sparkles").font(.caption.bold()).foregroundStyle(.yellow)
                    switch coachNote {
                    case let .current(note):
                        Text(verbatim: note.note).font(.callout).fixedSize(horizontal: false, vertical: true)
                    case .outdated:
                        Text("The coach's note on this hand came from an older version and may contradict the verdicts below. Analyze the session again to get a new one.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.yellow.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            if let analysis {
                if analysis.decisions.isEmpty {
                    Text("Hero made no decision in this hand (walk or no cards).")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                ForEach(analysis.streets) { context in
                    let decisions = analysis.decisions(on: context.street)
                    if !decisions.isEmpty {
                        StreetSection(context: context, decisions: decisions, amount: amount,
                                      currentDecision: currentDecision, onSelect: onSelect)
                    }
                }
                ResultSection(decisions: analysis.decisions.filter { $0.equityVsShown != nil })
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Solving the hand…").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct StreetSection: View {
    let context: HandAnalysis.StreetContext
    let decisions: [HandAnalysis.Decision]
    let amount: ReplayAmount
    let currentDecision: Int?
    let onSelect: (HandAnalysis.Decision) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(ReplayText.streetName(context.street)).font(.headline)
                ForEach(Array(context.board.enumerated()), id: \.offset) { PlayingCardView(card: $0.element, width: 18) }
                Spacer()
            }
            Text(summary)
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(decisions) { decision in
                DecisionCard(decision: decision, amount: amount, isCurrent: decision.id == currentDecision)
                    .id(HandAnalysisPanel.scrollID(decision.id))
                    .contentShape(Rectangle())
                    .onTapGesture { onSelect(decision) }
            }
        }
    }

    private var summary: String {
        var parts = [String(localized: "Pot \(amount(context.pot))")]
        if let spr = context.spr { parts.append(String(localized: "SPR \(Format.decimal(spr))")) }
        parts.append(String(localized: "\(context.opponents) opponents", comment: "Number of opponents still in the hand"))
        return parts.joined(separator: " · ")
    }
}

/// Equity contra as cartas mostradas, depois de todos os vereditos: é resultado, não base da avaliação.
private struct ResultSection: View {
    let decisions: [HandAnalysis.Decision]

    var body: some View {
        if !decisions.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Result").font(.headline)
                Text("Hero's equity against the cards shown at showdown. It doesn't count in the verdicts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: byStreet).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Uma vez por street: a equity contra cartas fixas só muda com o board.
    private var byStreet: String {
        var seen = Set<Street>()
        return decisions.filter { seen.insert($0.street).inserted }
            .map { "\(ReplayText.streetName($0.street)) \(Format.percent($0.equityVsShown))" }
            .joined(separator: " · ")
    }
}

private struct DecisionCard: View {
    let decision: HandAnalysis.Decision
    let amount: ReplayAmount
    let isCurrent: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: amount.label(decision.action)).font(.callout.bold())
                if let role = AnalysisText.roleOf(decision) {
                    Text(AnalysisText.role(role))
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
            }
            VerdictChips(decision: decision)
            if let reason = AnalysisText.reason(decision) {
                Text(reason).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if let sizing = decision.sizing {
                Text(verbatim: AnalysisText.reason(sizing, bigBlind: bigBlind, amount: amount))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let gto = decision.gto {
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
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(facts.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: "• \(line)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let check = AnalysisText.preflopCheck(decision) {
                PreflopRangeGrid(check: check)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isCurrent ? AnalysisText.color(decision.visualVerdict).opacity(0.12) : Color.secondary.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            if isCurrent {
                RoundedRectangle(cornerRadius: 8).strokeBorder(AnalysisText.color(decision.visualVerdict).opacity(0.7), lineWidth: 1.5)
            }
        }
    }
}

private extension DecisionCard {
    var bigBlind: Cents { amount.bigBlind }

    var facts: [String] {
        // No all-in por stack curto a fração do pote não explica o tamanho.
        let notes = decision.notes.filter { note in
            if case .betSize = note { decision.sizing?.basis != .allIn } else { true }
        }
        return [decision.basis.flatMap(AnalysisText.basis)].compactMap(\.self) + notes.compactMap(AnalysisText.fact)
    }
}

/// Selos com o veredito da ação e, em bets e raises, o do tamanho.
struct VerdictChips: View {
    let decision: HandAnalysis.Decision

    /// Ação e tamanho lado a lado, ou um embaixo do outro no painel estreito.
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { chips }
            VStack(alignment: .leading, spacing: 4) { chips }
        }
    }

    @ViewBuilder
    private var chips: some View {
        if let verdict = AnalysisText.verdict(of: decision) {
            chip(String(localized: "Action: \(verdict)", comment: "Verdict on the action itself, e.g. Action: Good"), decision.actionVisualVerdict)
        }
        if let sizing = decision.sizing {
            chip(String(localized: "Size: \(AnalysisText.verdict(of: sizing))", comment: "Verdict on the bet size, e.g. Size: Too big"),
                 sizing.visualVerdict)
        }
    }

    private func chip(_ text: String, _ verdict: HandAnalysis.Verdict?) -> some View {
        let color = AnalysisText.color(verdict)
        return Label { Text(verbatim: text) } icon: { Image(systemName: AnalysisText.symbol(verdict)) }
            .font(.caption.bold())
            .lineLimit(1)
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }
}

/// Grade 13×13 com o range de referência do spot e a mão do Hero destacada.
struct PreflopRangeGrid: View {
    let check: PreflopCheck

    private enum Cell { case raise, raiseMixed, call, callMixed, fold }

    private var cells: (HoleCardClass) -> Cell {
        switch check.spot {
        case .rfi:
            let range = PreflopRanges.rfi(check.position)
            return { c in
                range?.core.contains(c) == true ? .raise : range?.borderline.contains(c) == true ? .raiseMixed : .fold
            }
        case .vsOpen:
            let ranges = check.opener.flatMap { PreflopRanges.vsOpen(hero: check.position, opener: $0) }
            return { c in
                guard let ranges else { return .fold }
                if ranges.threeBet.core.contains(c) { return .raise }
                if ranges.call.core.contains(c) { return .call }
                if ranges.threeBet.borderline.contains(c) { return .raiseMixed }
                if ranges.call.borderline.contains(c) { return .callMixed }
                return .fold
            }
        }
    }

    private static let ranks = Card.Rank.allCases.reversed() as [Card.Rank]

    var body: some View {
        let classify = cells
        VStack(alignment: .leading, spacing: 4) {
            Grid(horizontalSpacing: 1, verticalSpacing: 1) {
                ForEach(Self.ranks, id: \.self) { row in
                    GridRow {
                        ForEach(Self.ranks, id: \.self) { column in
                            // Acima da diagonal suited (rank da linha maior), abaixo offsuit.
                            let holeClass = HoleCardClass(high: row, low: column, suited: row > column)
                            cell(holeClass, classify(holeClass))
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                legend(check.spot == .rfi ? String(localized: "Raise") : String(localized: "3-bet"), color(.raise))
                if check.spot == .vsOpen { legend(String(localized: "Call"), color(.call)) }
                legend(String(localized: "Mixed"), color(.raiseMixed))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    private func cell(_ holeClass: HoleCardClass, _ kind: Cell) -> some View {
        let isHero = holeClass.description == check.hand
        return Text(verbatim: holeClass.description)
            .font(.system(size: 7, weight: isHero ? .heavy : .medium, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 16)
            .background(color(kind))
            .foregroundStyle(kind == .fold ? Color.secondary : Color.white)
            .overlay {
                if isHero { Rectangle().strokeBorder(Color.primary, lineWidth: 2) }
            }
    }

    private func color(_ kind: Cell) -> Color {
        switch kind {
        case .raise: .red.opacity(0.8)
        case .raiseMixed: .orange.opacity(0.6)
        case .call: .green.opacity(0.75)
        case .callMixed: .green.opacity(0.4)
        case .fold: .secondary.opacity(0.12)
        }
    }

    private func legend(_ text: String, _ color: Color) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
            Text(verbatim: text)
        }
    }
}
