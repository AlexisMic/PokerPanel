import PokerCore
import SwiftUI

struct HandsView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: HandRow.ID?

    var body: some View {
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
            .toggleStyle(.checkbox)
        }
    }
}
