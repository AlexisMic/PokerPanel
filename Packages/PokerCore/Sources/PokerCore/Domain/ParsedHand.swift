import Foundation

public struct SeatInfo: Hashable, Sendable, Codable {
    public let seat: Int
    public let player: String
    public let startingStack: Cents
    /// `false` para quem estava sentado mas não recebeu cartas.
    public let isDealtIn: Bool
    public let position: Position?
}

public struct PotSummary: Hashable, Sendable, Codable {
    public var total: Cents = .zero
    public var rake: Cents = .zero
    public var jackpot: Cents = .zero
    /// Bingo, Fortune, Tax e qualquer outro campo cobrado do pote.
    public var otherFees: [String: Cents] = [:]

    /// O que sai do pote antes de ir para os vencedores.
    public var totalFees: Cents { rake + jackpot + otherFees.values.sum() }
}

public enum CashoutEvent: Hashable, Sendable, Codable {
    case chose(player: String)
    /// Quem fez cashout e ganhou a mão paga o risco à parte (`Pays Cashout Risk`).
    case paidRisk(player: String, amount: Cents)
    /// Complemento pago pelo GG até o valor do cashout (`Receives Cashout`). Vem de fora do pote.
    case received(player: String, amount: Cents)
}

public struct ParsedHand: Hashable, Sendable, Codable, Identifiable {
    public static let heroName = "Hero"

    public let handID: String
    public let playedAt: Date
    /// Data e hora exatamente como no arquivo (`2026/12/01 19:13:36`), sem fuso.
    public let rawTimestamp: String
    public let smallBlind: Cents
    public let bigBlind: Cents
    public let tableName: String
    public let maxSeats: Int
    public let buttonSeat: Int
    public let seats: [SeatInfo]
    public let posts: [Post]
    public let streets: [StreetActions]
    /// 1 board normalmente; 2 ou 3 em run-it-twice/three times. Cada um com até 5 cartas completas.
    public let boards: [[Card]]
    /// Só muda numa hipótese (`WhatIf`).
    public internal(set) var heroCards: [Card]
    public let shownCards: [String: [Card]]
    /// Soma das linhas `X collected $Y from pot` de todas as showdowns e potes.
    public let collected: [String: Cents]
    public let uncalledReturned: [String: Cents]
    /// Total que cada jogador colocou no pote, já descontado o uncalled bet.
    public let invested: [String: Cents]
    public let cashouts: [CashoutEvent]
    /// Time bank card: positivo = recebeu, negativo = comprou. Só aparece no resumo.
    public let timeBank: [String: Cents]
    public let pot: PotSummary
    public let warnings: [ParseWarning]
    public let rawText: String

    public var id: String { handID }
    public var tableSize: Int { seats.filter(\.isDealtIn).count }
    public var runCount: Int { max(boards.count, 1) }

    public var hero: SeatInfo? { seats.first { $0.player == Self.heroName && $0.isDealtIn } }
    public var heroPosition: Position? { hero?.position }

    public func position(of player: String) -> Position? {
        seats.first { $0.player == player }?.position
    }

    public func actions(on street: Street) -> [Action] {
        streets.first { $0.street == street }?.actions ?? []
    }

    /// Resultado em dinheiro: coletado + cashout recebido + time bank - risco pago - investido.
    /// Rake e jackpot já saíram do coletado.
    public func net(for player: String) -> Cents {
        var total = (collected[player] ?? .zero) + (timeBank[player] ?? .zero) - (invested[player] ?? .zero)
        for event in cashouts {
            switch event {
            case .paidRisk(let who, let amount) where who == player: total = total - amount
            case .received(let who, let amount) where who == player: total = total + amount
            default: break
            }
        }
        return total
    }

    public var heroNet: Cents { net(for: Self.heroName) }
}
