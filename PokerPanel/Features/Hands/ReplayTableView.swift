import PokerCore
import SwiftUI

/// Como mostrar valores no replayer: em big blinds (padrão) ou em dólar.
struct ReplayAmount: Equatable {
    let bigBlind: Cents
    let inBB: Bool

    func callAsFunction(_ cents: Cents) -> String {
        guard inBB, bigBlind.value > 0 else { return Format.money(cents) }
        let bb = Double(cents.value) / Double(bigBlind.value)
        return String(localized: "\(bb.formatted(.number.precision(.fractionLength(0...1)))) bb",
                      comment: "Amount in big blinds, e.g. 2.5 bb")
    }

    /// Valor que a ação colocou na street (raise: o total).
    func of(_ action: Action) -> String {
        self(action.kind == .raise ? (action.toAmount ?? action.amount) : action.amount)
    }

    /// Rótulo curto da ação: "Raise 2.5 bb", "Call 1 bb", "Fold".
    func label(_ action: Action) -> String {
        let value = of(action)
        if action.isAllIn, action.kind != .fold, action.kind != .check {
            return String(localized: "All-in \(value)", comment: "Short replayer action label")
        }
        return switch action.kind {
        case .fold: String(localized: "Fold", comment: "Short replayer action label")
        case .check: String(localized: "Check", comment: "Short replayer action label")
        case .call: String(localized: "Call \(value)", comment: "Short replayer action label")
        case .bet: String(localized: "Bet \(value)", comment: "Short replayer action label")
        case .raise: String(localized: "Raise \(value)", comment: "Short replayer action label")
        }
    }
}

/// Mesa oval com os assentos em volta, Hero embaixo, board e pote no centro e as apostas na frente de cada um.
struct ReplayTableView: View {
    let step: HandReplay.Step
    let amount: ReplayAmount
    /// Veredito da decisão do Hero neste passo, para colorir o destaque.
    var heroVerdict: HandAnalysis.Verdict?
    /// Nos arquivos compartilhados os oponentes aparecem só pela posição.
    var showsOpponentNames = true

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let felt = CGRect(x: 0, y: 0, width: size.width, height: size.height).insetBy(dx: size.width * 0.09, dy: size.height * 0.13)
            let center = CGPoint(x: felt.midX, y: felt.midY)
            let seats = orderedPlayers
            let cardWidth = max(26, min(46, size.width / 15))

            ZStack {
                TableFelt()
                    .frame(width: felt.width, height: felt.height)
                    .position(center)

                VStack(spacing: 8) {
                    boards(cardWidth: cardWidth)
                    Text("Pot \(amount(step.pot))")
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.35), in: Capsule())
                        .foregroundStyle(.white)
                }
                .position(center)

                ForEach(Array(seats.enumerated()), id: \.element.id) { slot, player in
                    let angle = Self.angle(slot: slot, count: seats.count)
                    if player.position == .btn {
                        DealerButton()
                            .position(point(on: felt, angle: angle + 0.42, scale: 0.74))
                    }
                    SeatView(player: player, amount: amount, showsName: player.isHero || showsOpponentNames, cardWidth: player.isHero ? cardWidth * 0.95 : cardWidth * 0.55,
                             actionLabel: actionLabel(for: player),
                             highlight: player.isActor ? (player.isHero && heroVerdict != nil ? AnalysisText.color(heroVerdict) : .accentColor) : nil)
                        .position(point(on: felt, angle: angle, scale: 1))
                    // Fichas por cima dos assentos (zIndex), mais perto do centro; a do Hero fica à direita das
                    // cartas dele. Um ForEach só: dois ForEach irmãos com os mesmos IDs no ZStack entram em loop.
                    if player.committed.value > 0 {
                        BetChip(text: amount(player.committed))
                            .position(player.isHero
                                      ? point(on: felt, angle: angle - 0.5, scale: 0.8)
                                      : point(on: felt, angle: angle, scale: 0.52))
                            .zIndex(10)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Hero sempre no slot 0 (embaixo); os outros em ordem de assento, no sentido horário.
    private var orderedPlayers: [HandReplay.PlayerState] {
        let players = step.players.sorted { $0.seat < $1.seat }
        guard let hero = players.firstIndex(where: \.isHero) else { return players }
        return Array(players[hero...] + players[..<hero])
    }

    /// Ângulo do slot: 0 embaixo, seguindo no sentido horário (para a esquerda da tela primeiro).
    static func angle(slot: Int, count: Int) -> Double {
        .pi / 2 + 2 * .pi * Double(slot) / Double(max(count, 1))
    }

    private func point(on rect: CGRect, angle: Double, scale: Double) -> CGPoint {
        CGPoint(x: rect.midX + cos(angle) * rect.width / 2 * scale,
                y: rect.midY + sin(angle) * rect.height / 2 * scale)
    }

    private func actionLabel(for player: HandReplay.PlayerState) -> String? {
        guard player.isActor, case let .action(action) = step.event else { return nil }
        return amount.label(action)
    }

    @ViewBuilder
    private func boards(cardWidth: CGFloat) -> some View {
        let boards = step.boards.filter { !$0.isEmpty }
        if boards.isEmpty {
            HStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { _ in CardSlot(width: cardWidth) }
            }
        } else {
            VStack(spacing: 4) {
                ForEach(Array(boards.enumerated()), id: \.offset) { _, board in
                    HStack(spacing: 4) {
                        ForEach(0..<5, id: \.self) { i in
                            if i < board.count {
                                PlayingCardView(card: board[i], width: boards.count > 1 ? cardWidth * 0.8 : cardWidth)
                            } else {
                                CardSlot(width: boards.count > 1 ? cardWidth * 0.8 : cardWidth)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct TableFelt: View {
    var body: some View {
        Capsule()
            .fill(
                RadialGradient(colors: [Color(red: 0.13, green: 0.47, blue: 0.29), Color(red: 0.05, green: 0.28, blue: 0.17)],
                               center: .center, startRadius: 10, endRadius: 360)
            )
            .overlay(Capsule().strokeBorder(Color(red: 0.32, green: 0.2, blue: 0.12), lineWidth: 10))
            .overlay(Capsule().inset(by: 10).strokeBorder(.white.opacity(0.08), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
    }
}

private struct SeatView: View {
    let player: HandReplay.PlayerState
    let amount: ReplayAmount
    let showsName: Bool
    let cardWidth: CGFloat
    let actionLabel: String?
    let highlight: Color?

    var body: some View {
        // Verso das cartas: metade atrás da placa. Cartas abertas: rank e naipe sempre visíveis.
        VStack(spacing: showsFaces ? -cardWidth * 0.12 : -cardWidth * 0.5) {
            cards
                .zIndex(showsFaces ? 2 : 0)
            VStack(spacing: 1) {
                HStack(spacing: 4) {
                    if let position = player.position {
                        Text(verbatim: position.rawValue)
                            .font(.caption2.weight(.heavy))
                            .padding(.horizontal, 4)
                            .background(player.isHero ? Color.accentColor : Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 3))
                    }
                    if showsName {
                        Text(verbatim: player.isHero ? "Hero" : String(player.name.prefix(8)))
                            .font(.caption.weight(player.isHero ? .bold : .regular))
                            .lineLimit(1)
                    }
                }
                Text(verbatim: amount(player.stack))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.85))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(minWidth: 84)
            .background(Color(white: 0.12).opacity(0.92), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                if let highlight {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(highlight, lineWidth: 2.5)
                }
            }
            .shadow(color: (highlight ?? .clear).opacity(0.6), radius: 6)
            .zIndex(1)
            .overlay(alignment: .bottom) {
                if let actionLabel {
                    Text(verbatim: actionLabel)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(highlight ?? .accentColor, in: Capsule())
                        .foregroundStyle(.white)
                        .offset(y: 20)
                        .fixedSize()
                }
            }
        }
        .opacity(player.folded ? 0.6 : 1)
        .saturation(player.folded ? 0 : 1)
        .animation(.easeOut(duration: 0.15), value: player.isActor)
    }

    private var showsFaces: Bool { player.isHero || (!player.folded && player.cards.count == 2) }

    @ViewBuilder
    private var cards: some View {
        if player.folded {
            Color.clear.frame(width: cardWidth, height: cardWidth * 1.4)
        } else if player.cards.count == 2 {
            HStack(spacing: -cardWidth * 0.25) {
                ForEach(Array(player.cards.enumerated()), id: \.offset) { PlayingCardView(card: $0.element, width: cardWidth) }
            }
        } else {
            HStack(spacing: -cardWidth * 0.55) {
                CardBack(width: cardWidth)
                CardBack(width: cardWidth)
            }
        }
    }
}

private struct BetChip: View {
    let text: String
    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(Color.orange.gradient)
                .overlay(Circle().strokeBorder(.white.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [2, 2])))
                .frame(width: 12, height: 12)
            Text(verbatim: text)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.black.opacity(0.35), in: Capsule())
        .fixedSize()
    }
}

private struct DealerButton: View {
    var body: some View {
        Text(verbatim: "D")
            .font(.caption2.weight(.black))
            .foregroundStyle(.black)
            .frame(width: 18, height: 18)
            .background(.white, in: Circle())
            .shadow(radius: 1)
    }
}

/// Carta grande para a mesa: fundo branco, rank e naipe na cor do naipe (deck de 4 cores do app).
struct PlayingCardView: View {
    let card: Card
    var width: CGFloat = 34

    var body: some View {
        VStack(spacing: -width * 0.08) {
            Text(verbatim: String(card.rank.symbol))
                .font(.system(size: width * 0.5, weight: .bold, design: .rounded))
            Text(verbatim: CardView.symbol(card.suit))
                .font(.system(size: width * 0.42))
        }
        .foregroundStyle(CardView.color(card.suit))
        .frame(width: width, height: width * 1.4)
        .background(.white, in: RoundedRectangle(cornerRadius: width * 0.14))
        .overlay(RoundedRectangle(cornerRadius: width * 0.14).strokeBorder(.black.opacity(0.15), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
        .accessibilityLabel(Text(verbatim: card.description))
    }
}

private struct CardBack: View {
    let width: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: width * 0.14)
            .fill(LinearGradient(colors: [Color(red: 0.62, green: 0.12, blue: 0.16), Color(red: 0.4, green: 0.05, blue: 0.09)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: width * 0.1).inset(by: width * 0.08).strokeBorder(.white.opacity(0.5), lineWidth: 1))
            .frame(width: width, height: width * 1.4)
            .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
    }
}

private struct CardSlot: View {
    let width: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: width * 0.14)
            .strokeBorder(.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .frame(width: width, height: width * 1.4)
    }
}
