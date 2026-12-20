import Foundation

/// Estilo de jogo (taxonomia do PkrCoach). Puro: cor e imagem ficam numa extension da UI.
public enum PlayerType: String, CaseIterable, Identifiable, Codable, Sendable {
    case nit, TAG, LAG, callingStation, maniac, unknown

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .nit: "Nit"
        case .TAG: "TAG"
        case .LAG: "LAG"
        case .callingStation: "Calling station"
        case .maniac: "Maníaco"
        case .unknown: "Indefinido"
        }
    }

    public var summary: String {
        switch self {
        case .nit:
            "Tight e conservador. Joga poucas mãos e raramente aumenta. Previsível e fácil de explorar, mas perde fichas devagar."
        case .TAG:
            "Tight-agressivo. Joga menos mãos, mas aposta e aumenta com agressividade quando entra. O estilo mais lucrativo e consistente em stakes baixos."
        case .LAG:
            "Loose-agressivo. Joga muitas mãos e pressiona bastante. Pode ser muito eficaz, mas exige técnica para não sangrar fichas."
        case .callingStation:
            "Loose-passivo. Entra em mãos demais e paga mais do que aumenta. Difícil de blefar, mas perde no longo prazo pagando para ver cartas."
        case .maniac:
            "Extremamente loose e agressivo: joga quase tudo e aumenta sem parar. Ganha potes grandes, mas o estilo não se sustenta."
        case .unknown:
            "Ainda não há mãos suficientes para classificar."
        }
    }
}

/// Nível do jogador (taxonomia do PkrCoach).
public enum PlayerExperience: String, CaseIterable, Identifiable, Codable, Sendable, Comparable {
    case unknown, whale, fish, normal, reg, shark

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .whale: "Baleia"
        case .fish: "Peixe"
        case .normal: "Mediano"
        case .reg: "Regular"
        case .shark: "Tubarão"
        case .unknown: "Indefinido"
        }
    }

    public var icon: String {
        switch self {
        case .whale: "🐳"
        case .fish: "🎣"
        case .normal: "👱‍♂️"
        case .reg: "😎"
        case .shark: "🦈"
        case .unknown: "🤷‍♂️"
        }
    }

    public var summary: String {
        switch self {
        case .whale: "Muito inexperiente: decisões ruins com frequência e fácil de explorar."
        case .fish: "Inexperiente: erra com frequência e em geral perde dinheiro."
        case .normal: "Entende o básico do jogo e das estratégias, sem vantagem clara."
        case .reg: "Sólido: domina as estratégias e joga bem com consistência."
        case .shark: "Avançado: vence com consistência e explora jogadores mais fracos."
        case .unknown: "Ainda não há mãos suficientes para avaliar."
        }
    }

    /// Ordem de força (`unknown` fica de fora da escada).
    private var rank: Int {
        switch self {
        case .unknown: -1
        case .whale: 0
        case .fish: 1
        case .normal: 2
        case .reg: 3
        case .shark: 4
        }
    }

    public static func < (lhs: PlayerExperience, rhs: PlayerExperience) -> Bool { lhs.rank < rhs.rank }

    public var next: PlayerExperience? {
        switch self {
        case .whale: .fish
        case .fish: .normal
        case .normal: .reg
        case .reg: .shark
        case .shark, .unknown: nil
        }
    }
}

/// Resultado da classificação de estilo.
public struct TypeAssessment: Hashable, Sendable {
    public let type: PlayerType
    /// Segundo estilo mais próximo ("TAG puxando para LAG"). `nil` quando `unknown`.
    public let runnerUp: PlayerType?
    /// 0 = exatamente entre dois estilos; 1 = em cima do protótipo.
    public let confidence: Double
    public let hands: Int
    public let vpip: Double?
    public let pfr: Double?
    public let aggressionFactor: Double?
}

/// O que falta para o próximo nível.
public enum ExperienceRequirement: Hashable, Sendable {
    case moreHands(atLeast: Int)
    case evBBPer100(atLeast: Double)
    /// O limite inferior do intervalo de confiança do EV bb/100 precisa ficar acima de zero.
    case confidentWinner
    /// Tirar pelo menos `count` dos red flags listados.
    case fixRedFlags([Stat], count: Int)

    public var text: String {
        switch self {
        case let .moreHands(count): "Chegar a \(count.formatted()) mãos na janela"
        case let .evBBPer100(value): "EV bb/100 de pelo menos \(value.formatted(.number.precision(.fractionLength(0...1))))"
        case .confidentWinner: "Winrate positivo com confiança estatística (mais amostra ou winrate maior)"
        case let .fixRedFlags(stats, count) where count >= stats.count:
            stats.count == 1 ? "Tirar o red flag de \(stats[0].name)" : "Tirar os red flags de \(stats.map(\.name).joined(separator: ", "))"
        case let .fixRedFlags(stats, count):
            "Tirar \(count) dos red flags (\(stats.map(\.name).joined(separator: ", ")))"
        }
    }
}

public struct ExperienceAssessment: Hashable, Sendable {
    public let level: PlayerExperience
    public let hands: Int
    public let evBBPer100: Double?
    /// Intervalo de ~95% do EV bb/100.
    public let evInterval: ClosedRange<Double>?
    public let redFlags: [Stat]
    /// Vazio no topo (`shark`) ou sem amostra.
    public let toNextLevel: [ExperienceRequirement]
}

/// Classificação determinística do Hero a partir dos `StatCounts` de uma janela de mãos.
///
/// Os limites são o ponto de partida para NL10 6-max descrito no plano da aba Perfil e devem ser calibrados
/// com o histórico real. Tudo é puro e testável.
public enum PlayerClassifier {
    // MARK: Estilo

    /// Protótipos (VPIP, PFR em fração; AF bruto).
    public static let prototypes: [(type: PlayerType, vpip: Double, pfr: Double, af: Double)] = [
        (.nit, 0.13, 0.10, 2.5),
        (.TAG, 0.22, 0.18, 2.8),
        (.LAG, 0.32, 0.26, 3.2),
        (.callingStation, 0.38, 0.10, 1.2),
        (.maniac, 0.55, 0.40, 4.0),
    ]
    /// Dispersão típica de cada eixo, para as distâncias ficarem comparáveis.
    static let scale = (vpip: 0.08, pfr: 0.07, af: 0.8)
    public static let minimumHandsForType = 1_000

    public static func type(for counts: StatCounts) -> TypeAssessment {
        let hands = counts["hands"]
        let vpip = Stat.vpip.value(in: counts)
        let pfr = Stat.pfr.value(in: counts)
        let af = Stat.aggressionFactor.sampleSize(in: counts) >= 100 ? Stat.aggressionFactor.value(in: counts) : nil
        guard hands >= minimumHandsForType, let vpip, let pfr else {
            return TypeAssessment(type: .unknown, runnerUp: nil, confidence: 0, hands: hands, vpip: vpip, pfr: pfr, aggressionFactor: af)
        }
        let ranked = prototypes.map { prototype -> (PlayerType, Double) in
            var d = pow((vpip - prototype.vpip) / scale.vpip, 2) + pow((pfr - prototype.pfr) / scale.pfr, 2)
            if let af { d += pow((min(af, 8) - prototype.af) / scale.af, 2) }
            return (prototype.type, d.squareRoot())
        }
        .sorted { $0.1 < $1.1 }
        let (best, d1) = ranked[0]
        let (second, d2) = ranked[1]
        let confidence = d1 + d2 > 0 ? (d2 - d1) / (d2 + d1) : 1
        return TypeAssessment(type: best, runnerUp: second, confidence: confidence, hands: hands, vpip: vpip, pfr: pfr, aggressionFactor: af)
    }

    // MARK: Nível

    public static let minimumHandsForExperience = 2_000
    /// Desvio padrão típico de NL 6-max em bb/100, usado quando o chamador não mede o da amostra.
    public static let typicalStdDevPer100 = 90.0
    /// Oportunidades mínimas para um red flag contar no nível (os mínimos do dashboard são bem maiores).
    public static let redFlagMinimumSample = 300

    /// Red flags do benchmark NL10 com amostra suficiente (bb/100 fica de fora: o EV já entra no nível).
    public static func redFlags(in counts: StatCounts, benchmarks: [String: Benchmark] = Benchmark.nl10) -> [Stat] {
        Stat.v0.filter { stat in
            guard stat.id != Stat.bbPer100.id,
                  stat.sampleSize(in: counts) >= redFlagMinimumSample,
                  let value = stat.value(in: counts),
                  let benchmark = benchmarks[stat.id] else { return false }
            return benchmark.verdict(for: value) == .redFlag
        }
    }

    /// - Parameter stdDevPer100: desvio padrão do resultado em bb/100 medido na amostra, se o chamador tiver.
    public static func experience(for counts: StatCounts, stdDevPer100: Double? = nil) -> ExperienceAssessment {
        let hands = counts["hands"]
        let flags = redFlags(in: counts)
        guard hands >= minimumHandsForExperience else {
            return ExperienceAssessment(level: .unknown, hands: hands, evBBPer100: nil, evInterval: nil, redFlags: flags,
                                        toNextLevel: [.moreHands(atLeast: minimumHandsForExperience)])
        }
        let ev = counts.sum("ev_net_bb") / Double(hands) * 100
        let margin = 1.96 * (stdDevPer100 ?? typicalStdDevPer100) / (Double(hands) / 100).squareRoot()
        let interval = (ev - margin)...(ev + margin)
        let level = level(ev: ev, lower: interval.lowerBound, redFlags: flags.count, hands: hands)
        let missing = level.next.map { requirements(for: $0, ev: ev, lower: interval.lowerBound, flags: flags, hands: hands) } ?? []
        return ExperienceAssessment(level: level, hands: hands, evBBPer100: ev, evInterval: interval, redFlags: flags, toNextLevel: missing)
    }

    static func level(ev: Double, lower: Double, redFlags: Int, hands: Int) -> PlayerExperience {
        if meets(.shark, ev: ev, lower: lower, redFlags: redFlags, hands: hands) { return .shark }
        if meets(.reg, ev: ev, lower: lower, redFlags: redFlags, hands: hands) { return .reg }
        // Red flags limitam o nível, mas só derrubam para peixe quando são muitos: o EV pesa mais.
        if ev < -15 || redFlags >= 5 { return .whale }
        if ev < -5 || redFlags >= 3 { return .fish }
        return .normal
    }

    private static func meets(_ level: PlayerExperience, ev: Double, lower: Double, redFlags: Int, hands: Int) -> Bool {
        switch level {
        case .shark: ev >= 8 && lower > 0 && redFlags == 0 && hands >= 20_000
        case .reg: ev >= 3 && redFlags <= 1 && hands >= 10_000
        case .normal: ev >= -5 && redFlags <= 2
        case .fish: ev >= -15 && redFlags <= 4
        case .whale, .unknown: true
        }
    }

    private static func requirements(for target: PlayerExperience, ev: Double, lower: Double, flags: [Stat], hands: Int) -> [ExperienceRequirement] {
        let (minEV, maxFlags, minHands, needsConfidence): (Double, Int, Int, Bool) = switch target {
        case .shark: (8, 0, 20_000, true)
        case .reg: (3, 1, 10_000, false)
        case .normal: (-5, 2, 0, false)
        case .fish: (-15, 4, 0, false)
        case .whale, .unknown: (-.infinity, .max, 0, false)
        }
        var missing: [ExperienceRequirement] = []
        if hands < minHands { missing.append(.moreHands(atLeast: minHands)) }
        if ev < minEV { missing.append(.evBBPer100(atLeast: minEV)) }
        if needsConfidence && lower <= 0 { missing.append(.confidentWinner) }
        if flags.count > maxFlags { missing.append(.fixRedFlags(flags, count: flags.count - maxFlags)) }
        return missing
    }
}

/// Perfil do Hero: janela atual (últimas N mãos) e histórico inteiro.
public struct PlayerProfile: Hashable, Sendable {
    /// Tamanho da janela "atual".
    public static let recentWindow = 10_000

    public let recentType: TypeAssessment
    public let recentExperience: ExperienceAssessment
    public let lifetimeType: TypeAssessment
    public let lifetimeExperience: ExperienceAssessment

    public init(recent: StatCounts, lifetime: StatCounts, recentStdDevPer100: Double? = nil, lifetimeStdDevPer100: Double? = nil) {
        recentType = PlayerClassifier.type(for: recent)
        recentExperience = PlayerClassifier.experience(for: recent, stdDevPer100: recentStdDevPer100)
        lifetimeType = PlayerClassifier.type(for: lifetime)
        lifetimeExperience = PlayerClassifier.experience(for: lifetime, stdDevPer100: lifetimeStdDevPer100)
    }

    /// Desvio padrão em bb/100 a partir do resultado (EV) de cada mão em bb.
    public static func stdDevPer100(perHandBB values: [Double]) -> Double? {
        guard values.count > 1 else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + pow($1 - mean, 2) } / Double(values.count - 1)
        return variance.squareRoot() * 10 // σ por mão × √100
    }
}
