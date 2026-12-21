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
                    Label("Filters", systemImage: model.handFilter == HandFilter() ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
            }
        }
        .overlay {
            if model.handRows.isEmpty {
                ContentUnavailableView("No hands match the filter", systemImage: "suit.club")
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
                    TableColumn("Date") { Text($0.playedAt, format: .dateTime.day().month().hour().minute()).monospacedDigit() }
                        .width(min: 90, ideal: 110)
                    TableColumn("Pos") { Text($0.position?.rawValue ?? "—") }
                        .width(40)
                    TableColumn("Cards") { CardsView(cards: $0.heroCards, size: 12) }
                        .width(70)
                    TableColumn("bb") { row in
                        Text(Format.signed(row.netBB)).monospacedDigit().foregroundStyle(Color.result(row.netBB))
                    }
                    .width(60)
                    TableColumn("$") { row in
                        Text(Format.usd(row.netUSD)).monospacedDigit().foregroundStyle(Color.result(row.netUSD))
                    }
                    .width(70)
                    TableColumn("SD") { Text(verbatim: $0.wentToShowdown ? "•" : "") }
                        .width(28)
                    TableColumn("Luck (bb)") { row in
                        Text(row.isAllIn ? Format.signed(row.luckBB) : "").monospacedDigit().foregroundStyle(Color.result(row.luckBB))
                    }
                    .width(70)
                }
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
            .frame(minWidth: 560, maxHeight: .infinity)

            Group {
                if let selection {
                    // Sem .id(selection): recriar o detalhe fazia o HSplitView voltar o divisor ao lugar antigo.
                    // O replayer recarrega sozinho quando o handID muda (.task(id:)).
                    HandReplayView(handID: selection)
                } else {
                    ContentUnavailableView("Select a hand", systemImage: "suit.club")
                }
            }
            .frame(minWidth: 420, maxHeight: .infinity)
        }
        // Sem isso o HSplitView fica na altura ideal do conteúdo, centralizado no detail,
        // e a Table (sem altura ideal) colapsa até mostrar só o cabeçalho.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    #endif

    private var footer: String {
        let shown = model.handRows.count
        return shown < model.handTotal
            ? String(localized: "\(Format.integer(shown)) of \(Format.integer(model.handTotal)) hands (narrow the filter or period)")
            : String(localized: "Hands: \(Format.integer(model.handTotal))")
    }
}

struct HandFilterBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Com a lista estreita, os filtros quebram em duas linhas em vez de serem cortados.
            ViewThatFits(in: .horizontal) {
                HStack {
                    positionPicker
                    outcomePicker
                    Spacer()
                    sortPicker
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        positionPicker
                        outcomePicker
                    }
                    sortPicker
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { toggles }
                VStack(alignment: .leading, spacing: 4) { toggles }
            }
            .checkboxToggleStyle()
        }
    }

    private var positionPicker: some View {
        @Bindable var model = model
        return Picker("Position", selection: $model.handFilter.position) {
            Text("All").tag(Position?.none)
            ForEach(Position.allCases, id: \.self) { Text($0.rawValue).tag(Position?.some($0)) }
        }
        .frame(width: 150)
    }

    private var outcomePicker: some View {
        @Bindable var model = model
        return Picker("Result", selection: $model.handFilter.outcome) {
            Text("All").tag(HandFilter.Outcome.all)
            Text("Won").tag(HandFilter.Outcome.won)
            Text("Lost").tag(HandFilter.Outcome.lost)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 230)
    }

    private var sortPicker: some View {
        @Bindable var model = model
        return Picker("Sort", selection: $model.handFilter.sort) {
            Text("Newest").tag(HandFilter.Sort.newest)
            Text("Biggest wins").tag(HandFilter.Sort.biggestWin)
            Text("Biggest losses").tag(HandFilter.Sort.biggestLoss)
            Text("Unluckiest").tag(HandFilter.Sort.unluckiest)
        }
        .frame(width: 190)
    }

    @ViewBuilder
    private var toggles: some View {
        @Bindable var model = model
        Toggle("Active hands only", isOn: $model.handFilter.activeOnly)
            .help(Text("Hands where you put chips in voluntarily (call, bet or raise) or reached showdown. Posting a blind and folding doesn't count."))
        Toggle("Showdown", isOn: $model.handFilter.showdownOnly)
        Toggle("All-in before the river", isOn: $model.handFilter.allInOnly)
        Toggle("Big pots (≥ \(Int(HandFilter.bigPotBB)) bb)", isOn: $model.handFilter.bigPotsOnly)
    }
}

#if os(iOS)
/// Filtros num menu (no iPhone não cabe a barra do Mac).
struct HandFilterMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Picker("Position", selection: $model.handFilter.position) {
            Text("All positions").tag(Position?.none)
            ForEach(Position.allCases, id: \.self) { Text($0.rawValue).tag(Position?.some($0)) }
        }
        .pickerStyle(.menu)
        Picker("Result", selection: $model.handFilter.outcome) {
            Text("Won and lost").tag(HandFilter.Outcome.all)
            Text("Won").tag(HandFilter.Outcome.won)
            Text("Lost").tag(HandFilter.Outcome.lost)
        }
        .pickerStyle(.menu)
        Picker("Sort", selection: $model.handFilter.sort) {
            Text("Newest").tag(HandFilter.Sort.newest)
            Text("Biggest wins").tag(HandFilter.Sort.biggestWin)
            Text("Biggest losses").tag(HandFilter.Sort.biggestLoss)
            Text("Unluckiest").tag(HandFilter.Sort.unluckiest)
        }
        .pickerStyle(.menu)
        Section {
            Toggle("Active hands only", isOn: $model.handFilter.activeOnly)
            Toggle("Showdown", isOn: $model.handFilter.showdownOnly)
            Toggle("All-in before the river", isOn: $model.handFilter.allInOnly)
            Toggle("Big pots (≥ \(Int(HandFilter.bigPotBB)) bb)", isOn: $model.handFilter.bigPotsOnly)
        }
        if model.handFilter != HandFilter() {
            Button("Clear Filters", role: .destructive) { model.handFilter = HandFilter() }
        }
    }
}
#endif

/// Linha compacta da lista de mãos (iPhone e tela da sessão).
struct HandRowView: View {
    let row: HandRow

    var body: some View {
        HStack(spacing: 12) {
            CardsView(cards: row.heroCards, size: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.playedAt, format: .dateTime.day().month().hour().minute())
                    .font(.subheadline)
                    .monospacedDigit()
                Text([row.position?.rawValue ?? "—", row.wentToShowdown ? String(localized: "showdown") : nil, row.tableName]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: "\(Format.signed(row.netBB)) bb")
                    .monospacedDigit()
                    .foregroundStyle(Color.result(row.netBB))
                if row.isAllIn {
                    Text("luck \(Format.signed(row.luckBB))")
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
