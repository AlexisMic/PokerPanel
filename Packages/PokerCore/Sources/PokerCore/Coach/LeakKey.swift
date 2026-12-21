import Foundation

/// Taxonomia fixa de leaks do coach. Cada chave (exceto `other`) aponta para uma stat e para o lado em que ela
/// está errada, o que permite agregar leaks entre análises sem depender do título e medir o progresso.
///
/// Valor bruto: `<stat.id>_high`, `<stat.id>_low`, `vpip_pfr_gap_high` ou `other`.
public enum LeakKey: Hashable, Sendable, CustomStringConvertible {
    public enum Direction: String, Sendable, CaseIterable {
        /// A stat está alta demais.
        case high
        /// A stat está baixa demais.
        case low
    }

    case stat(Stat, Direction)
    /// VPIP − PFR grande: preflop passivo (limp/call demais).
    case vpipPfrGap
    /// Leak sem stat que o represente (tilt, sizing, linha específica...).
    case other

    /// Stats que podem virar leak (bb/100 é resultado, não decisão).
    public static let trackedStats: [Stat] = Stat.v0.filter { $0.id != Stat.bbPer100.id }

    /// Todas as chaves, na ordem do dashboard. É a lista `enum` do schema de resposta.
    public static let all: [LeakKey] =
        trackedStats.flatMap { stat in Direction.allCases.map { LeakKey.stat(stat, $0) } } + [.vpipPfrGap, .other]

    public var rawValue: String {
        switch self {
        case let .stat(stat, direction): "\(stat.id)_\(direction.rawValue)"
        case .vpipPfrGap: "vpip_pfr_gap_high"
        case .other: "other"
        }
    }

    public init?(rawValue: String) {
        guard let key = Self.all.first(where: { $0.rawValue == rawValue }) else { return nil }
        self = key
    }

    public var description: String { rawValue }

    /// Gap VPIP − PFR acima disso é leak passivo (mesma regra do prompt e do export).
    public static let gapTarget: ClosedRange<Double> = 0...0.06

    /// Lado errado da stat. `nil` para `other`.
    public var direction: Direction? {
        switch self {
        case let .stat(_, direction): direction
        case .vpipPfrGap: .high
        case .other: nil
        }
    }

    /// Faixa-alvo (fração para porcentagens, valor bruto para AF).
    public func target(reference: BenchmarkSet = .standard) -> ClosedRange<Double>? {
        switch self {
        case let .stat(stat, _): reference[stat]?.target
        case .vpipPfrGap: Self.gapTarget
        case .other: nil
        }
    }

    /// Valor atual da métrica do leak.
    public func value(in counts: StatCounts) -> Double? {
        switch self {
        case let .stat(stat, _):
            return stat.value(in: counts)
        case .vpipPfrGap:
            guard let vpip = Stat.vpip.value(in: counts), let pfr = Stat.pfr.value(in: counts) else { return nil }
            return vpip - pfr
        case .other:
            return nil
        }
    }

    /// Quanto a métrica precisa mudar para ser considerada diferente (1 ponto percentual; 0,1 de AF).
    var tolerance: Double {
        if case let .stat(stat, _) = self, stat.kind == .ratio { return 0.1 }
        return 0.01
    }

    /// Distância até a faixa-alvo, só do lado errado (0 = dentro da faixa ou passou para o outro lado).
    func distance(_ value: Double, target: ClosedRange<Double>) -> Double {
        switch direction {
        case .high: max(0, value - target.upperBound)
        case .low: max(0, target.lowerBound - value)
        case nil: 0
        }
    }
}

extension LeakKey: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        // Chave desconhecida (taxonomia mudou) vira `other` em vez de invalidar o relatório inteiro.
        self = LeakKey(rawValue: raw) ?? .other
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Evolução de um leak entre a análise em que apareceu e agora.
public struct LeakProgress: Hashable, Sendable {
    public enum Trend: String, Hashable, Sendable {
        /// Voltou para a faixa-alvo.
        case resolved
        case improved
        case unchanged
        case worsened
    }

    public let key: LeakKey
    /// Valor na análise (fração para porcentagens).
    public let then: Double
    public let now: Double
    /// Amostra atual da stat (denominador), para a UI atenuar números com pouca amostra.
    public let sample: Int
    public let trend: Trend

    /// `nil` quando o leak não tem stat (`other`) ou falta um dos dois valores.
    /// - Parameters:
    ///   - thenTarget: faixa em vigor na análise (`CoachExport.target(for:)`). O limite jogado pode ter mudado
    ///     desde então; sem ela, o valor antigo é medido contra a faixa de agora.
    ///   - reference: referência das mãos de agora.
    public static func evaluate(key: LeakKey, then: Double?, thenTarget: ClosedRange<Double>? = nil,
                                current counts: StatCounts, reference: BenchmarkSet = .standard) -> LeakProgress? {
        guard let then, let now = key.value(in: counts), let target = key.target(reference: reference) else { return nil }
        let sample: Int = switch key {
        case let .stat(stat, _): stat.sampleSize(in: counts)
        case .vpipPfrGap, .other: counts["hands"]
        }
        let before = key.distance(then, target: thenTarget ?? target)
        let after = key.distance(now, target: target)
        let trend: Trend
        if after == 0 {
            trend = .resolved
        } else if before - after >= key.tolerance {
            trend = .improved
        } else if after - before >= key.tolerance {
            trend = .worsened
        } else {
            trend = .unchanged
        }
        return LeakProgress(key: key, then: then, now: now, sample: sample, trend: trend)
    }
}

extension CoachExport {
    /// Faixa-alvo do leak usada neste export, na escala de `LeakKey.target` (fração para porcentagens).
    public func target(for key: LeakKey) -> ClosedRange<Double>? {
        switch key {
        case let .stat(stat, _):
            guard let range = stats.first(where: { $0.id == stat.id })?.targetRange else { return nil }
            return stat.kind == .percentage ? (range.lowerBound / 100)...(range.upperBound / 100) : range
        case .vpipPfrGap: return LeakKey.gapTarget
        case .other: return nil
        }
    }

    /// Valor da métrica do leak neste export, na mesma escala de `LeakKey.value(in:)` (fração para porcentagens).
    public func value(for key: LeakKey) -> Double? {
        func stat(_ id: String) -> Double? {
            guard let line = stats.first(where: { $0.id == id }), let value = line.value else { return nil }
            return Stat.v0.first { $0.id == id }?.kind == .percentage ? value / 100 : value
        }
        switch key {
        case let .stat(s, _): return stat(s.id)
        case .vpipPfrGap:
            guard let vpip = stat(Stat.vpip.id), let pfr = stat(Stat.pfr.id) else { return nil }
            return vpip - pfr
        case .other: return nil
        }
    }
}
