import Foundation

/// Agrupa mãos em sessões: mãos de qualquer mesa com intervalo de até `maxGap` entre uma e outra
/// ficam na mesma sessão (você joga multimesa; sessão por mesa fragmentaria demais).
public enum SessionGrouping {
    public static let defaultMaxGap: TimeInterval = 30 * 60

    public struct Group<ID: Hashable & Sendable>: Hashable, Sendable {
        public let start: Date
        public let end: Date
        public let handIDs: [ID]
    }

    /// - Parameter hands: pares (id, data) em qualquer ordem.
    public static func group<ID: Hashable & Sendable>(
        _ hands: [(id: ID, playedAt: Date)], maxGap: TimeInterval = defaultMaxGap
    ) -> [Group<ID>] {
        let sorted = hands.sorted { $0.playedAt < $1.playedAt }
        var groups: [Group<ID>] = []
        var current: [(id: ID, playedAt: Date)] = []
        for hand in sorted {
            if let last = current.last, hand.playedAt.timeIntervalSince(last.playedAt) > maxGap {
                groups.append(Group(start: current[0].playedAt, end: last.playedAt, handIDs: current.map(\.id)))
                current.removeAll()
            }
            current.append(hand)
        }
        if let last = current.last {
            groups.append(Group(start: current[0].playedAt, end: last.playedAt, handIDs: current.map(\.id)))
        }
        return groups
    }
}
