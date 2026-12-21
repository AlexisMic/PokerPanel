import PokerCore
import SwiftUI

/// Selo de resultado da sessão: seta para cima (verde) ou para baixo (vermelho), com bounce ao
/// aparecer, e opcionalmente o valor. O tom da seta segue o tamanho do resultado em bb
/// (`ResultTier`); o valor em dólar mantém a cor normal. `analyzed` só muda o texto de ajuda.
struct SessionResultBadge: View {
    let netUSD: Double
    let netBB: Double
    var showsAmount = true
    var analyzed = true

    @State private var bounceTrigger = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .symbolEffect(netUSD < 0 ? .bounce.down : .bounce.up, value: bounceTrigger)
                .foregroundStyle(ResultTier(netBB: netBB).color)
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

    private var symbol: String {
        netUSD > 0 ? "arrowshape.up.fill" : netUSD < 0 ? "arrowshape.down.fill" : "equal.circle.fill"
    }

    private var helpText: String {
        guard analyzed else {
            return netUSD > 0
                ? String(localized: "Winning session")
                : netUSD < 0 ? String(localized: "Losing session") : String(localized: "Break-even session")
        }
        return netUSD > 0
            ? String(localized: "Winning session, analyzed by the coach")
            : netUSD < 0
                ? String(localized: "Losing session, analyzed by the coach")
                : String(localized: "Break-even session, analyzed by the coach")
    }
}

/// Faixa do resultado da sessão em bb: três tons de verde (ganho) e de vermelho (perda).
/// Cortes em 20bb e 100bb: no NL10, ±20bb numa sessão é praticamente zero a zero.
enum ResultTier: Equatable {
    case bigWin, win, smallWin, breakEven, smallLoss, loss, bigLoss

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
