import Foundation

/// Estilo de jogo (taxonomia do PkrCoach). Puro: nome, descrição, cor e imagem ficam no app (localizados).
public enum PlayerType: String, CaseIterable, Identifiable, Codable, Sendable {
    case nit, TAG, LAG, callingStation, maniac, unknown

    public var id: String { rawValue }
}

/// Nível do jogador (taxonomia do PkrCoach). Nome e descrição ficam no app (localizados).
public enum PlayerExperience: String, CaseIterable, Identifiable, Codable, Sendable, Comparable {
    case unknown, whale, fish, normal, reg, shark

    public var id: String { rawValue }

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
public enum ExperienceRequirement: Hashable, Sendable, CustomStringConvertible {
    case moreHands(atLeast: Int)
    case evBBPer100(atLeast: Double)
    /// O limite inferior do intervalo de confiança do EV bb/100 precisa ficar acima de zero.
    case confidentWinner
    /// Tirar pelo menos `count` dos red flags listados.
    case fixRedFlags([Stat], count: Int)

    /// Texto técnico em inglês (ggtool, logs). A UI monta a frase localizada no app.
    public var description: String {
        switch self {
        case let .moreHands(count): "hands >= \(count)"
        case let .evBBPer100(value): "EV bb/100 >= \(value)"
        case .confidentWinner: "EV CI lower bound > 0"
        case let .fixRedFlags(stats, count): "fix \(count) of red flags [\(stats.map(\.id).joined(separator: ", "))]"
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
/// Red flags e cortes de winrate vêm da referência do limite jogado (`BenchmarkSet`); o resto é o ponto de
/// partida descrito no plano da aba Perfil e deve ser calibrado com o histórico real. Tudo é puro e testável.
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
        let af = Stat.aggressionFactor.sampleSize(in: counts) >= 100 ? Stat.aggressionFactor.value(in: counts) : nil
        return type(hands: counts["hands"], vpip: Stat.vpip.value(in: counts), pfr: Stat.pfr.value(in: counts), aggressionFactor: af)
    }

    /// - Parameters:
    ///   - vpip, pfr: frações (0.22 = 22%).
    ///   - aggressionFactor: `nil` quando a amostra é pequena demais.
    ///   - minimumHands: o Perfil usa 1.000; o retrato de uma análise (sessão) aceita menos.
    public static func type(hands: Int, vpip: Double?, pfr: Double?, aggressionFactor af: Double?,
                            minimumHands: Int = minimumHandsForType) -> TypeAssessment {
        guard hands >= minimumHands, let vpip, let pfr else {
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

    /// Winrate de `reg` (piso) e `shark` (teto) em NL10 a NL25.
    public static let standardWinRateCuts: ClosedRange<Double> = 3...8

    /// Red flags da referência com amostra suficiente (bb/100 fica de fora: o EV já entra no nível).
    public static func redFlags(in counts: StatCounts, reference: BenchmarkSet = .standard) -> [Stat] {
        Stat.v0.filter { stat in
            guard stat.id != Stat.bbPer100.id,
                  stat.sampleSize(in: counts) >= redFlagMinimumSample,
                  let value = stat.value(in: counts),
                  let benchmark = reference[stat] else { return false }
            return benchmark.verdict(for: value) == .redFlag
        }
    }

    /// - Parameter stdDevPer100: desvio padrão do resultado em bb/100 medido na amostra, se o chamador tiver.
    public static func experience(for counts: StatCounts, stdDevPer100: Double? = nil,
                                  reference: BenchmarkSet = .standard) -> ExperienceAssessment {
        let hands = counts["hands"]
        let flags = redFlags(in: counts, reference: reference)
        let cuts = reference.winRateCuts
        guard hands >= minimumHandsForExperience else {
            return ExperienceAssessment(level: .unknown, hands: hands, evBBPer100: nil, evInterval: nil, redFlags: flags,
                                        toNextLevel: [.moreHands(atLeast: minimumHandsForExperience)])
        }
        let ev = counts.sum("ev_net_bb") / Double(hands) * 100
        let margin = 1.96 * (stdDevPer100 ?? typicalStdDevPer100) / (Double(hands) / 100).squareRoot()
        let interval = (ev - margin)...(ev + margin)
        let level = level(ev: ev, lower: interval.lowerBound, redFlags: flags.count, hands: hands, cuts: cuts)
        let missing = level.next.map { requirements(for: $0, ev: ev, lower: interval.lowerBound, flags: flags, hands: hands, cuts: cuts) } ?? []
        return ExperienceAssessment(level: level, hands: hands, evBBPer100: ev, evInterval: interval, redFlags: flags, toNextLevel: missing)
    }

    /// Nível "nesta amostra" (sessão ou período curto): só EV bb/100 e red flags, sem as exigências de volume
    /// e de confiança estatística do Perfil. Descreve como o Hero jogou no recorte, não o nível real dele.
    public static func sampleLevel(evBBPer100 ev: Double, redFlags: Int,
                                   cuts: ClosedRange<Double> = standardWinRateCuts) -> PlayerExperience {
        if ev >= cuts.upperBound && redFlags == 0 { return .shark }
        if ev >= cuts.lowerBound && redFlags <= 1 { return .reg }
        if ev < -15 || redFlags >= 5 { return .whale }
        if ev < -5 || redFlags >= 3 { return .fish }
        return .normal
    }

    static func level(ev: Double, lower: Double, redFlags: Int, hands: Int, cuts: ClosedRange<Double>) -> PlayerExperience {
        if meets(.shark, ev: ev, lower: lower, redFlags: redFlags, hands: hands, cuts: cuts) { return .shark }
        if meets(.reg, ev: ev, lower: lower, redFlags: redFlags, hands: hands, cuts: cuts) { return .reg }
        // Red flags limitam o nível, mas só derrubam para peixe quando são muitos: o EV pesa mais.
        if ev < -15 || redFlags >= 5 { return .whale }
        if ev < -5 || redFlags >= 3 { return .fish }
        return .normal
    }

    private static func meets(_ level: PlayerExperience, ev: Double, lower: Double, redFlags: Int, hands: Int,
                              cuts: ClosedRange<Double>) -> Bool {
        switch level {
        case .shark: ev >= cuts.upperBound && lower > 0 && redFlags == 0 && hands >= 20_000
        case .reg: ev >= cuts.lowerBound && redFlags <= 1 && hands >= 10_000
        case .normal: ev >= -5 && redFlags <= 2
        case .fish: ev >= -15 && redFlags <= 4
        case .whale, .unknown: true
        }
    }

    private static func requirements(for target: PlayerExperience, ev: Double, lower: Double, flags: [Stat], hands: Int,
                                     cuts: ClosedRange<Double>) -> [ExperienceRequirement] {
        let (minEV, maxFlags, minHands, needsConfidence): (Double, Int, Int, Bool) = switch target {
        case .shark: (cuts.upperBound, 0, 20_000, true)
        case .reg: (cuts.lowerBound, 1, 10_000, false)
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

    public init(recent: StatCounts, lifetime: StatCounts, recentStdDevPer100: Double? = nil, lifetimeStdDevPer100: Double? = nil,
                recentReference: BenchmarkSet = .standard, lifetimeReference: BenchmarkSet = .standard) {
        recentType = PlayerClassifier.type(for: recent)
        recentExperience = PlayerClassifier.experience(for: recent, stdDevPer100: recentStdDevPer100, reference: recentReference)
        lifetimeType = PlayerClassifier.type(for: lifetime)
        lifetimeExperience = PlayerClassifier.experience(for: lifetime, stdDevPer100: lifetimeStdDevPer100, reference: lifetimeReference)
    }

    /// Desvio padrão em bb/100 a partir do resultado (EV) de cada mão em bb.
    public static func stdDevPer100(perHandBB values: [Double]) -> Double? {
        guard values.count > 1 else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + pow($1 - mean, 2) } / Double(values.count - 1)
        return variance.squareRoot() * 10 // σ por mão × √100
    }
}
