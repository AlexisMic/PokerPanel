import PokerCore
import SwiftUI

struct HandsView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: HandRow.ID?

    var body: some View {
        #if os(macOS)
        splitBody
        #else
        listBody
        #endif
    }

    #if os(iOS)
    private var listBody: some View {
        List(model.handRows) { row in
            NavigationLink(value: HandLink(id: row.id)) {
                HandRowView(row: row)
            }
        }
        .listStyle(.plain)
        .navigationDestination(for: HandLink.self) { link in
            HandReplayView(handID: link.id)
                .navigationTitle("Replayer")
                .navigationBarTitleDisplayMode(.inline)
        }
        .safeAreaInset(edge: .bottom) {
            Text(footer)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(6)
                .frame(maxWidth: .infinity)
                .background(.bar)
        }
        .toolbar {
            ToolbarItem(placement: .bottomBar) {
                Menu {
                    HandFilterMenu()
                } label: {
                    Label("Filtros", systemImage: model.handFilter == HandFilter() ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
            }
        }
        .overlay {
            if model.handRows.isEmpty {
                ContentUnavailableView("Nenhuma mão no filtro", systemImage: "suit.club")
            }
        }
    }
    #endif

    #if os(macOS)
    private var splitBody: some View {
        HSplitView {
            VStack(spacing: 0) {
                HandFilterBar()
                    .padding(10)
                Divider()
                Table(model.handRows, selection: $selection) {
                    TableColumn("Data") { Text($0.playedAt, format: .dateTime.day().month().hour().minute()).monospacedDigit() }
                        .width(min: 90, ideal: 110)
                    TableColumn("Pos") { Text($0.position?.rawValue ?? "—") }
                        .width(40)
                    TableColumn("Cartas") { CardsView(cards: $0.heroCards, size: 12) }
                        .width(70)
                    TableColumn("bb") { row in
                        Text(Format.signed(row.netBB)).monospacedDigit().foregroundStyle(Color.result(row.netBB))
                    }
                    .width(60)
                    TableColumn("$") { row in
                        Text(Format.usd(row.netUSD)).monospacedDigit().foregroundStyle(Color.result(row.netUSD))
                    }
                    .width(70)
                    TableColumn("SD") { Text($0.wentToShowdown ? "•" : "") }
                        .width(28)
                    TableColumn("Sorte (bb)") { row in
                        Text(row.isAllIn ? Format.signed(row.luckBB) : "").monospacedDigit().foregroundStyle(Color.result(row.luckBB))
                    }
                    .width(70)
                }
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
            .frame(minWidth: 460, maxHeight: .infinity)

            Group {
                if let selection {
                    HandReplayView(handID: selection)
                        .id(selection)
                } else {
                    ContentUnavailableView("Selecione uma mão", systemImage: "suit.club")
                }
            }
            .frame(minWidth: 380, maxHeight: .infinity)
        }
        // Sem isso o HSplitView fica na altura ideal do conteúdo, centralizado no detail,
        // e a Table (sem altura ideal) colapsa até mostrar só o cabeçalho.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    #endif

    private var footer: String {
        let shown = model.handRows.count
        return shown < model.handTotal
            ? "\(Format.integer(shown)) de \(Format.integer(model.handTotal)) mãos (refine o filtro ou o período)"
            : "\(Format.integer(model.handTotal)) mãos"
    }
}

struct HandFilterBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Posição", selection: $model.handFilter.position) {
                    Text("Todas").tag(Position?.none)
                    ForEach(Position.allCases, id: \.self) { Text($0.rawValue).tag(Position?.some($0)) }
                }
                .frame(width: 150)
                Picker("Resultado", selection: $model.handFilter.outcome) {
                    Text("Todas").tag(HandFilter.Outcome.all)
                    Text("Ganhas").tag(HandFilter.Outcome.won)
                    Text("Perdidas").tag(HandFilter.Outcome.lost)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 230)
                Spacer()
                Picker("Ordem", selection: $model.handFilter.sort) {
                    Text("Mais recentes").tag(HandFilter.Sort.newest)
                    Text("Maiores ganhos").tag(HandFilter.Sort.biggestWin)
                    Text("Maiores perdas").tag(HandFilter.Sort.biggestLoss)
                    Text("Mais azaradas").tag(HandFilter.Sort.unluckiest)
                }
                .frame(width: 190)
            }
            HStack(spacing: 16) {
                Toggle("Showdown", isOn: $model.handFilter.showdownOnly)
                Toggle("All-in antes do river", isOn: $model.handFilter.allInOnly)
                Toggle("Potes grandes (≥ \(Int(HandFilter.bigPotBB)) bb)", isOn: $model.handFilter.bigPotsOnly)
            }
            .checkboxToggleStyle()
        }
    }
}

#if os(iOS)
/// Filtros num menu (no iPhone não cabe a barra do Mac).
struct HandFilterMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Picker("Posição", selection: $model.handFilter.position) {
            Text("Todas as posições").tag(Position?.none)
            ForEach(Position.allCases, id: \.self) { Text($0.rawValue).tag(Position?.some($0)) }
        }
        .pickerStyle(.menu)
        Picker("Resultado", selection: $model.handFilter.outcome) {
            Text("Ganhas e perdidas").tag(HandFilter.Outcome.all)
            Text("Ganhas").tag(HandFilter.Outcome.won)
            Text("Perdidas").tag(HandFilter.Outcome.lost)
        }
        .pickerStyle(.menu)
        Picker("Ordem", selection: $model.handFilter.sort) {
            Text("Mais recentes").tag(HandFilter.Sort.newest)
            Text("Maiores ganhos").tag(HandFilter.Sort.biggestWin)
            Text("Maiores perdas").tag(HandFilter.Sort.biggestLoss)
            Text("Mais azaradas").tag(HandFilter.Sort.unluckiest)
        }
        .pickerStyle(.menu)
        Section {
            Toggle("Showdown", isOn: $model.handFilter.showdownOnly)
            Toggle("All-in antes do river", isOn: $model.handFilter.allInOnly)
            Toggle("Potes grandes (≥ \(Int(HandFilter.bigPotBB)) bb)", isOn: $model.handFilter.bigPotsOnly)
        }
        if model.handFilter != HandFilter() {
            Button("Limpar filtros", role: .destructive) { model.handFilter = HandFilter() }
        }
    }
}

/// Linha compacta da lista de mãos (iPhone).
struct HandRowView: View {
    let row: HandRow

    var body: some View {
        HStack(spacing: 12) {
            CardsView(cards: row.heroCards, size: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.playedAt, format: .dateTime.day().month().hour().minute())
                    .font(.subheadline)
                    .monospacedDigit()
                Text([row.position?.rawValue ?? "—", row.wentToShowdown ? "showdown" : nil, row.tableName]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Format.signed(row.netBB)) bb")
                    .monospacedDigit()
                    .foregroundStyle(Color.result(row.netBB))
                if row.isAllIn {
                    Text("sorte \(Format.signed(row.luckBB))")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(Color.result(row.luckBB))
                } else {
                    Text(Format.usd(row.netUSD))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
#endif
