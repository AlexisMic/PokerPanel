import PokerCore
import SwiftUI

/// Selo de sessão analisada: nota de dinheiro com seta para cima (dourado) ou para baixo (vermelho)
/// pelo resultado e, opcionalmente, o valor.
struct SessionResultBadge: View {
    let netUSD: Double
    var showsAmount = true

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "banknote.fill")
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: badge)
                        .font(.system(size: 9, weight: .black))
                        .padding(2)
                        .background(.background, in: Circle())
                        .offset(x: 4, y: 4)
                }
                .padding(.trailing, 4)
            if showsAmount {
                Text(Format.usd(netUSD)).monospacedDigit()
            }
        }
        .foregroundStyle(color)
        .help(helpText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(helpText), \(Format.usd(netUSD))"))
    }

    private var badge: String {
        netUSD > 0 ? "arrow.up" : netUSD < 0 ? "arrow.down" : "equal"
    }

    private var color: Color {
        netUSD > 0 ? .winGold : netUSD < 0 ? .red : .secondary
    }

    private var helpText: String {
        netUSD > 0
            ? String(localized: "Winning session, analyzed by the coach")
            : netUSD < 0
                ? String(localized: "Losing session, analyzed by the coach")
                : String(localized: "Break-even session, analyzed by the coach")
    }
}

extension Color {
    /// Dourado do selo de sessão vencedora; escuro o bastante para contraste em fundo claro.
    static let winGold = Color(red: 0.82, green: 0.62, blue: 0.10)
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
