import PokerCore
import SwiftUI

/// Botão ⓘ ao lado de uma stat. Mac: tooltip ao passar o mouse e popover ao clicar. iOS: popover ao tocar.
struct StatInfoButton: View {
    let info: StatInfo
    /// Mostra a sigla junto do ícone (legenda de colunas em Posições).
    var showsLabel = false
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            if showsLabel {
                Label(info.abbreviation, systemImage: "info.circle")
            } else {
                Image(systemName: "info.circle")
            }
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .help(info.plainText)
        .accessibilityLabel(Text("About \(info.abbreviation)"))
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            StatInfoDetail(info: info)
                .padding()
                .frame(width: 320, alignment: .leading)
                .presentationCompactAdaptation(.popover)
        }
    }
}

/// Explicação completa de uma stat: usada no popover e em cada linha do glossário.
struct StatInfoDetail: View {
    let info: StatInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: info.abbreviation).font(.headline)
                Text(info.fullName).font(.subheadline).foregroundStyle(.secondary)
            }
            Text(info.summary)
            if let range = info.rangeText {
                Label("Winning \(info.referenceName) range: \(range)", systemImage: "target")
                    .font(.callout)
                    .foregroundStyle(.green)
            }
            if let redFlag = info.redFlagText {
                Label(redFlag, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            if let sample = info.sampleText {
                Label(sample, systemImage: "chart.bar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        // Todos os textos quebram linha em vez de cortar (iPhone e popover estreito).
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Todas as stats numa lista, para ler de uma vez (Ajustes → Stats).
struct StatGlossaryView: View {
    let close: () -> Void
    @State private var tier = StakeTier.low

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Stakes", selection: $tier) {
                        ForEach(StakeTier.allCases, id: \.self) { Text(verbatim: $0.displayName).tag($0) }
                    }
                    ForEach(StatInfo.catalog(reference: BenchmarkSet(tier: tier))) { info in
                        StatInfoDetail(info: info).padding(.vertical, 4)
                    }
                } footer: {
                    Text("Ranges come from typical winning 6-max regulars. They are estimates: read stats together and only after the minimum sample.")
                }
                Section("Session list icons") {
                    ForEach(ResultTier.ordered, id: \.self) { tier in
                        Label {
                            Text(verbatim: tier.label)
                        } icon: {
                            Image(systemName: tier.symbol).foregroundStyle(tier.color)
                        }
                    }
                    Label {
                        Text(verbatim: CoachAnalyzedMark.explanation)
                    } icon: {
                        Image(systemName: "sparkles").foregroundStyle(.yellow)
                    }
                }
            }
            .navigationTitle("Stat Glossary")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", action: close) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
        #endif
    }
}
