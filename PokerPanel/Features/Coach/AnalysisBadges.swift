import PokerCore
import SwiftUI

/// Selo de resultado da sessão: seta para cima (verde) ou para baixo (vermelho), com bounce ao
/// aparecer, e opcionalmente o valor. O tom da seta segue a faixa do resultado em bb
/// (`ResultTier`); o valor em dólar mantém a cor normal. O tooltip mostra os bb e a faixa.
struct SessionResultBadge: View {
    let netUSD: Double
    let netBB: Double
    var showsAmount = true

    @State private var bounceTrigger = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: tier.symbol)
                .symbolEffect(netBB < 0 ? .bounce.down : .bounce.up, value: bounceTrigger)
                .foregroundStyle(tier.color)
            if showsAmount {
                Text(Format.usd(netUSD)).monospacedDigit()
                    .foregroundStyle(Color.result(netUSD))
            }
        }
        .onAppear { bounceTrigger.toggle() }
        .help(helpText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(helpText), \(Format.usd(netUSD))"))
    }

    private var tier: ResultTier { ResultTier(netBB: netBB) }

    /// "+142,0 bb · Ganho grande, acima de 100 bb".
    private var helpText: String {
        "\(Format.signed(netBB)) bb · \(tier.label)"
    }
}

/// ✨ da lista de sessões: marca as sessões já analisadas pelo coach.
struct CoachAnalyzedMark: View {
    let analyzed: Bool

    var body: some View {
        Image(systemName: "sparkles")
            .foregroundStyle(.yellow)
            .opacity(analyzed ? 1 : 0)
            .help(analyzed ? Self.explanation : "")
            .accessibilityHidden(!analyzed)
            .accessibilityLabel(Text("Analyzed by the AI coach"))
    }

    static var explanation: String {
        String(localized: "Analyzed by the AI coach. Right-click the session and choose Open Analysis to read the report.")
    }
}

/// Faixa do resultado da sessão em bb: três tons de verde (ganho) e de vermelho (perda).
/// Cortes em 20bb e 100bb: no NL10, ±20bb numa sessão é praticamente zero a zero.
enum ResultTier: Equatable {
    case bigWin, win, smallWin, breakEven, smallLoss, loss, bigLoss

    /// Do maior ganho à maior perda, para o glossário.
    static let ordered: [ResultTier] = [.bigWin, .win, .smallWin, .breakEven, .smallLoss, .loss, .bigLoss]

    static let smallCutBB = 20.0
    static let bigCutBB = 100.0

    init(netBB: Double) {
        let magnitude = abs(netBB)
        if netBB > 0 {
            self = magnitude > Self.bigCutBB ? .bigWin : magnitude >= Self.smallCutBB ? .win : .smallWin
        } else if netBB < 0 {
            self = magnitude > Self.bigCutBB ? .bigLoss : magnitude >= Self.smallCutBB ? .loss : .smallLoss
        } else {
            self = .breakEven
        }
    }

    var symbol: String {
        switch self {
        case .bigWin, .win, .smallWin: "arrowshape.up.fill"
        case .breakEven: "equal.circle.fill"
        case .smallLoss, .loss, .bigLoss: "arrowshape.down.fill"
        }
    }

    /// Texto da faixa, para tooltip e glossário.
    var label: String {
        switch self {
        case .bigWin: String(localized: "Big win, over 100 bb")
        case .win: String(localized: "Win, 20 to 100 bb")
        case .smallWin: String(localized: "Small win, under 20 bb")
        case .breakEven: String(localized: "Break-even")
        case .smallLoss: String(localized: "Small loss, under 20 bb")
        case .loss: String(localized: "Loss, 20 to 100 bb")
        case .bigLoss: String(localized: "Big loss, over 100 bb")
        }
    }

    /// Mesma cor de cada lado variando a intensidade por opacidade, que funciona em modo claro e escuro.
    var color: Color {
        switch self {
        case .bigWin: .green
        case .win: .green.opacity(0.75)
        case .smallWin: .green.opacity(0.45)
        case .breakEven: .secondary
        case .smallLoss: .red.opacity(0.45)
        case .loss: .red.opacity(0.75)
        case .bigLoss: .red
        }
    }
}

/// Avatar e nível do Hero no recorte da análise (sessão ou período), no topo do relatório.
struct AnalysisProfileCard: View {
    let export: CoachExport

    var body: some View {
        if let sample = export.sampleProfile {
            HStack(alignment: .center, spacing: 14) {
                PlayerAvatar(type: sample.type.type, experience: sample.level, size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: "\(sample.type.type.localizedName) · \(sample.level.localizedName)")
                        .font(.headline)
                    Text(export.isSession ? "How you played in this session" : "How you played in this period")
                        .font(.subheadline)
                    Text(details(sample))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func details(_ sample: CoachExport.SampleProfile) -> String {
        var parts = [String(localized: "\(Format.integer(sample.hands)) hands")]
        if let vpip = sample.type.vpip, let pfr = sample.type.pfr {
            parts.append("VPIP \(Self.percent(vpip)) / PFR \(Self.percent(pfr))")
        }
        if let ev = export.results.evBBPer100 {
            parts.append(String(localized: "EV \(ev.formatted(.number.precision(.fractionLength(1)))) bb/100"))
        }
        parts.append(String(localized: "Small sample: your real level is on the Profile tab"))
        return parts.joined(separator: " · ")
    }

    private static func percent(_ value: Double) -> String {
        (value * 100).formatted(.number.precision(.fractionLength(0))) + "%"
    }
}
