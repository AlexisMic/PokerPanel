import Foundation
import PokerCore

/// Explicação de uma stat para a UI: nome completo, o que mede e a faixa de referência 6-max do limite jogado.
/// Catálogo único usado no ⓘ das stats, no glossário dos Ajustes e em qualquer exportação (PDF).
/// O PokerCore fica sem texto de UI: a faixa e o mínimo de amostra vêm de `BenchmarkSet` e `Stat`,
/// os mesmos números que o dashboard e o coach usam.
struct StatInfo: Identifiable, Sendable {
    /// Em que a amostra mínima é contada (o denominador da stat).
    enum SampleUnit: Sendable {
        case hands, opportunities, showdowns, calls
    }

    let id: String
    /// Sigla como aparece na tela (jargão, igual nos dois idiomas).
    let abbreviation: String
    let fullName: LocalizedStringResource
    let summary: LocalizedStringResource
    let kind: Stat.Kind
    private(set) var benchmark: Benchmark?
    /// Limites da faixa ("NL10–NL25").
    private(set) var referenceName: String
    let minimumSample: Int?
    let sampleUnit: SampleUnit

    init(id: String, abbreviation: String, fullName: LocalizedStringResource, summary: LocalizedStringResource,
         kind: Stat.Kind, minimumSample: Int?, sampleUnit: SampleUnit) {
        self.id = id
        self.abbreviation = abbreviation
        self.fullName = fullName
        self.summary = summary
        self.kind = kind
        benchmark = BenchmarkSet.standard.benchmarks[id]
        referenceName = BenchmarkSet.standard.displayName
        self.minimumSample = minimumSample
        self.sampleUnit = sampleUnit
    }

    init(_ stat: Stat, fullName: LocalizedStringResource, summary: LocalizedStringResource,
         sampleUnit: SampleUnit = .opportunities) {
        self.init(id: stat.id, abbreviation: stat.name, fullName: fullName, summary: summary, kind: stat.kind,
                  minimumSample: stat.minimumSample, sampleUnit: sampleUnit)
    }
}

// MARK: - Textos prontos

extension StatInfo {
    var localizedFullName: String { String(localized: fullName) }
    var localizedSummary: String { String(localized: summary) }

    /// "21% a 27%" na faixa de quem ganha no limite.
    var rangeText: String? {
        benchmark.map { Format.range($0.target, kind: kind) }
    }

    /// Cortes de red flag da mesma tabela.
    var redFlagText: String? {
        let below = benchmark?.redBelow.map { Format.threshold($0, kind: kind) }
        let above = benchmark?.redAbove.map { Format.threshold($0, kind: kind) }
        switch (below, above) {
        case let (below?, above?): return String(localized: "Red flag below \(below) or above \(above)")
        case let (below?, nil): return String(localized: "Red flag below \(below)")
        case let (nil, above?): return String(localized: "Red flag above \(above)")
        case (nil, nil): return nil
        }
    }

    var sampleText: String? {
        guard let minimumSample else { return nil }
        let count = Format.integer(minimumSample)
        return switch sampleUnit {
        case .hands: String(localized: "Reliable after \(count) hands")
        case .opportunities: String(localized: "Reliable after \(count) opportunities")
        case .showdowns: String(localized: "Reliable after \(count) showdowns")
        case .calls: String(localized: "Reliable after \(count) postflop calls")
        }
    }

    /// Tudo em texto corrido: tooltip no Mac, acessibilidade e exportações.
    var plainText: String {
        var parts = ["\(abbreviation) · \(localizedFullName).", localizedSummary]
        if let rangeText { parts.append(String(localized: "Winning \(referenceName) range: \(rangeText)") + ".") }
        if let redFlagText { parts.append(redFlagText + ".") }
        return parts.joined(separator: " ")
    }
}

// MARK: - Catálogo

extension StatInfo {
    /// Ordem do glossário: a do dashboard, depois as stats que só aparecem em Posições e no resumo.
    static let catalog: [StatInfo] = catalog(reference: .standard)

    static func catalog(reference: BenchmarkSet) -> [StatInfo] {
        (Stat.v0 + [.rfi]).map { info(for: $0, reference: reference) } + [evBBPer100(reference: reference)]
    }

    /// Explicação com a faixa da referência dada (limite do recorte na tela).
    static func info(for stat: Stat, reference: BenchmarkSet) -> StatInfo {
        text(for: stat).with(benchmark: reference[stat], reference: reference)
    }

    private func with(benchmark: Benchmark?, reference: BenchmarkSet) -> StatInfo {
        var copy = self
        copy.benchmark = benchmark
        copy.referenceName = reference.displayName
        return copy
    }

    private static func text(for stat: Stat) -> StatInfo {
        switch stat.id {
        case Stat.vpip.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Voluntarily Put $ In Pot"),
                     summary: LocalizedStringResource("Share of hands where you put money in the pot by choice preflop (call or raise). Posting the blinds doesn't count."),
                     sampleUnit: .hands)
        case Stat.pfr.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Preflop Raise"),
                     summary: LocalizedStringResource("Share of hands where you raised preflop. Close to VPIP means an aggressive style; a gap above 6 points means too many calls."),
                     sampleUnit: .hands)
        case Stat.rfi.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Raise First In"),
                     summary: LocalizedStringResource("Share of unopened pots (everyone folded to you) that you open with a raise. It should widen from UTG to the button."))
        case Stat.threeBet.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Three-bet"),
                     summary: LocalizedStringResource("Share of times you re-raise when facing a single open raise preflop."))
        case Stat.foldToThreeBet.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Fold to Three-bet"),
                     summary: LocalizedStringResource("Share of times you fold after opening and getting re-raised. Too high and opponents can 3-bet you light for profit."))
        case Stat.fourBet.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Four-bet"),
                     summary: LocalizedStringResource("Share of times you re-raise when facing a 3-bet, whether you opened the pot or not."))
        case Stat.steal.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Steal Attempt"),
                     summary: LocalizedStringResource("Share of times you open-raise from the cutoff, button or small blind when everyone before you folded."))
        case Stat.bbFoldVsSteal.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Big Blind Fold vs Steal"),
                     summary: LocalizedStringResource("Share of times you fold the big blind to a single open from the cutoff, button or small blind. High means you give up your blind too easily."))
        case Stat.cbetFlop.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Continuation Bet on the Flop"),
                     summary: LocalizedStringResource("Share of times you bet the flop after making the last raise preflop, when nobody bet before you."))
        case Stat.cbetTurn.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Continuation Bet on the Turn"),
                     summary: LocalizedStringResource("Share of times you bet the turn again after a flop c-bet, when nobody bet before you."))
        case Stat.cbetRiver.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Continuation Bet on the River"),
                     summary: LocalizedStringResource("Share of times you bet the river after betting the flop and the turn, when nobody bet before you."))
        case Stat.foldToCbetFlop.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Fold to Continuation Bet on the Flop"),
                     summary: LocalizedStringResource("Share of times you fold when the preflop raiser bets the flop into you. High means you give up too many pots."))
        case Stat.wtsd.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Went to Showdown"),
                     summary: LocalizedStringResource("Of the flops you saw, the share that reached showdown. High means calling too much; low means folding too much."),
                     sampleUnit: .hands)
        case Stat.wsd.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Won $ at Showdown"),
                     summary: LocalizedStringResource("Share of showdowns where you won money. Read it with WTSD: high WTSD with low W$SD means paying off too often."),
                     sampleUnit: .showdowns)
        case Stat.aggressionFactor.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Aggression Factor"),
                     summary: LocalizedStringResource("Postflop bets and raises divided by calls. Above 1 means you bet and raise more than you call."),
                     sampleUnit: .calls)
        case Stat.bbPer100.id:
            StatInfo(stat,
                     fullName: LocalizedStringResource("Big Blinds Won per 100 Hands"),
                     summary: LocalizedStringResource("Your win rate: big blinds won or lost every 100 hands. It swings a lot, so it needs a big sample."),
                     sampleUnit: .hands)
        default:
            // Stat nova sem texto ainda: o teste de catálogo pega isso antes de chegar ao usuário.
            StatInfo(id: stat.id, abbreviation: stat.name, fullName: LocalizedStringResource(stringLiteral: stat.name),
                     summary: LocalizedStringResource(stringLiteral: stat.name), kind: stat.kind, minimumSample: stat.minimumSample,
                     sampleUnit: .opportunities)
        }
    }

    /// Tile "EV bb/100" do resumo (não é uma `Stat`: vem do all-in EV).
    static func evBBPer100(reference: BenchmarkSet) -> StatInfo {
        evText.with(benchmark: reference[.bbPer100], reference: reference)
    }

    private static let evText = StatInfo(
        id: "ev_bb100",
        abbreviation: "EV bb/100",
        fullName: LocalizedStringResource("All-in EV-Adjusted Win Rate"),
        summary: LocalizedStringResource("bb/100 counting all-ins before the river by your equity instead of the actual runout. It shows how you played without the luck of those boards."),
        kind: .per100,
        minimumSample: Stat.bbPer100.minimumSample,
        sampleUnit: .hands
    )

    static func info(id: String) -> StatInfo? { catalog.first { $0.id == id } }
}

// MARK: - Limites

extension StakeTier {
    /// Limites da faixa, iguais nos dois idiomas.
    var displayName: String {
        switch self {
        case .micro: "NL2–NL5"
        case .low: "NL10–NL25"
        case .mid: "NL50–NL100"
        case .high: "NL200+"
        }
    }
}

extension BenchmarkSet {
    /// "NL10–NL25" ou, na mistura, "NL10–NL25 + NL50–NL100".
    var displayName: String { tiers.map(\.displayName).joined(separator: " + ") }
}
