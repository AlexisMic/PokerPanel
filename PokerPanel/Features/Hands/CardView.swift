import PokerCore
import SwiftUI

/// Carta com baralho de 4 cores.
struct CardView: View {
    let card: Card?
    var size: CGFloat = 15

    var body: some View {
        Group {
            if let card {
                Text(verbatim: "\(String(card.rank.symbol))\(Self.symbol(card.suit))")
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .foregroundStyle(.white)
                    .background(Self.color(card.suit), in: RoundedRectangle(cornerRadius: 4))
            } else {
                Text(verbatim: "??")
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .foregroundStyle(.clear)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            }
        }
        .font(.system(size: size, weight: .bold, design: .rounded))
        .monospaced()
    }

    static func symbol(_ suit: Card.Suit) -> String {
        switch suit {
        case .clubs: "♣"
        case .diamonds: "♦"
        case .hearts: "♥"
        case .spades: "♠"
        }
    }

    static func color(_ suit: Card.Suit) -> Color {
        switch suit {
        case .clubs: .green
        case .diamonds: .blue
        case .hearts: .red
        case .spades: .gray
        }
    }
}

struct CardsView: View {
    let cards: [Card]
    var size: CGFloat = 15

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(cards.enumerated()), id: \.offset) { CardView(card: $0.element, size: size) }
        }
    }
}
