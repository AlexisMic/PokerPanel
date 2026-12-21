import Foundation
import PokerCore

/// Linha da lista de mãos: só valores, segura para cruzar actors.
struct HandRow: Sendable, Identifiable, Hashable {
    let id: String
    let playedAt: Date
    let position: Position?
    let heroCards: [Card]
    let netCents: Int
    let bigBlindCents: Int
    let wentToShowdown: Bool
    let tableName: String
    let isAllIn: Bool
    /// Real − EV, em bb (só all-ins).
    let luckBB: Double
    /// Spot da primeira decisão pré-flop quando ela foge do range de referência (fatos v3).
    var preflopDeviationSpot: String? = nil
    /// Hero participou da mão (`HandFacts.isActive`). Só preenchido quando os fatos são decodificados.
    var isActive = false

    var netBB: Double { bigBlindCents > 0 ? Double(netCents) / Double(bigBlindCents) : 0 }
    var netUSD: Double { Double(netCents) / 100 }

    init(id: String, playedAt: Date, position: Position?, heroCards: [Card], netCents: Int, bigBlindCents: Int,
         wentToShowdown: Bool, tableName: String, isAllIn: Bool, luckBB: Double) {
        self.id = id
        self.playedAt = playedAt
        self.position = position
        self.heroCards = heroCards
        self.netCents = netCents
        self.bigBlindCents = bigBlindCents
        self.wentToShowdown = wentToShowdown
        self.tableName = tableName
        self.isAllIn = isAllIn
        self.luckBB = luckBB
    }

    init(record: HandRecord, includeFacts: Bool = true) {
        let facts = includeFacts ? FactsCodec.decode(record.facts) : .empty
        self.init(
            id: record.handID, playedAt: record.playedAt, position: record.heroPosition,
            heroCards: record.heroCards.split(separator: " ").compactMap { Card($0) },
            netCents: record.heroNetCents, bigBlindCents: record.bigBlindCents,
            wentToShowdown: record.wentToShowdown, tableName: record.tableName,
            isAllIn: facts["allin_hands"] > 0, luckBB: facts.sum("allin_luck_bb")
        )
        preflopDeviationSpot = PreflopSpotCounts.deviationSpot(in: facts)
        isActive = HandFacts.isActive(facts)
    }
}

/// Filtro da lista de mãos. Puro, para testar sem banco.
struct HandFilter: Sendable, Hashable {
    enum Outcome: String, CaseIterable, Sendable { case all, won, lost }
    enum Sort: String, CaseIterable, Sendable { case newest, biggestWin, biggestLoss, unluckiest }

    var position: Position?
    var outcome: Outcome = .all
    /// Esconde mãos em que o Hero só postou blind e foldou (ou nem entrou no pote).
    var activeOnly = false
    var showdownOnly = false
    var allInOnly = false
    /// |resultado| ≥ `bigPotBB`.
    var bigPotsOnly = false
    var sort: Sort = .newest

    static let bigPotBB = 20.0

    /// Filtro ou ordem que dependem dos fatos (JSON) de cada mão, não só das colunas.
    var needsFacts: Bool { allInOnly || activeOnly || sort == .unluckiest }

    func matches(_ row: HandRow) -> Bool {
        if let position, row.position != position { return false }
        switch outcome {
        case .all: break
        case .won: if row.netCents <= 0 { return false }
        case .lost: if row.netCents >= 0 { return false }
        }
        if activeOnly && !row.isActive { return false }
        if showdownOnly && !row.wentToShowdown { return false }
        if allInOnly && !row.isAllIn { return false }
        if bigPotsOnly && abs(row.netBB) < Self.bigPotBB { return false }
        return true
    }
}
