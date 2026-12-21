import PokerCore
import SwiftUI

/// Selo de resultado da sessão: seta para cima (verde) ou para baixo (vermelho), com bounce ao
/// aparecer, e opcionalmente o valor. `analyzed` só muda o texto de ajuda/acessibilidade.
struct SessionResultBadge: View {
    let netUSD: Double
    var showsAmount = true
    var analyzed = true

    @State private var bounceTrigger = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .symbolEffect(netUSD < 0 ? .bounce.down : .bounce.up, value: bounceTrigger)
            if showsAmount {
                Text(Format.usd(netUSD)).monospacedDigit()
            }
        }
        .foregroundStyle(Color.result(netUSD))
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
