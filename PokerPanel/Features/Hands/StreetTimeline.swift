import PokerCore
import SwiftUI

/// Linha do tempo: uma linha por street com as ações em chips. No replayer, clicar leva ao passo; no arquivo
/// compartilhado não há passo atual nem ação (`stepIndex` e `onSelect` nil).
struct StreetTimeline: View {
    let replay: HandReplay
    let amount: ReplayAmount
    var stepIndex: Int?
    let verdicts: [Int: HandAnalysis.Verdict]
    var onSelect: ((Int) -> Void)?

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
                                CardsView(cards: board, size: 9).fixedSize()
                            }
                        }
                        .frame(width: 116, alignment: .leading)
                        FlowLayout(spacing: 4) {
                            ForEach(steps) { step in
                                if let onSelect {
                                    Button { onSelect(step.index) } label: { chip(step) }
                                        .buttonStyle(.plain)
                                } else {
                                    chip(step)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func chip(_ step: HandReplay.Step) -> some View {
        if case let .action(action) = step.event {
            let isHero = action.player == ParsedHand.heroName
            let position = replay.steps[0].players.first { $0.name == action.player }?.position?.rawValue ?? "—"
            let current = step.index == stepIndex
            HStack(spacing: 3) {
                if isHero, let verdict = verdicts[step.index] {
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
    }
}

extension HandReplay {
    /// Índices dos passos com ação do Hero, na ordem (o n-ésimo corresponde à decisão n da análise).
    var heroSteps: [Int] {
        steps.filter { step in
            if case let .action(action) = step.event { action.player == ParsedHand.heroName } else { false }
        }
        .map(\.index)
    }

    /// Veredito de cada passo do Hero.
    func heroVerdicts(_ analysis: HandAnalysis) -> [Int: HandAnalysis.Verdict] {
        var result: [Int: HandAnalysis.Verdict] = [:]
        for (step, decision) in zip(heroSteps, analysis.decisions) {
            if let verdict = decision.visualVerdict { result[step] = verdict }
        }
        return result
    }
}
