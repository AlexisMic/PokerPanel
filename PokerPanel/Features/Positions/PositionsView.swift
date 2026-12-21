import Charts
import PokerCore
import SwiftUI

struct PositionsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        #if os(macOS)
        content
        #else
        ScrollView { content }
        #endif
    }

    /// Legenda das siglas da tabela.
    private var columnInfos: [StatInfo] {
        [Stat.bbPer100, .vpip, .pfr, .rfi, .threeBet].map { StatInfo.info(for: $0, reference: model.snapshot.reference) }
    }

    private var content: some View {
        let positions = model.snapshot.positions
        return VStack(alignment: .leading, spacing: 16) {
            Chart(positions) { row in
                BarMark(
                    x: .value("Position", row.position.rawValue),
                    y: .value("bb", row.netBB)
                )
                .foregroundStyle(Color.result(row.netBB))
                .annotation(position: row.netBB >= 0 ? .top : .bottom) {
                    Text(Format.signed(row.netBB, digits: 0)).font(.caption2).monospacedDigit()
                }
            }
            .chartXScale(domain: Position.allCases.map(\.rawValue))
            .chartYAxisLabel("Result (bb)")
            .frame(height: 220)

            HStack(spacing: 12) {
                ForEach(columnInfos) { StatInfoButton(info: $0, showsLabel: true) }
            }
            .font(.caption)

            #if os(macOS)
            Table(positions) {
                TableColumn("Position") { Text($0.position.rawValue).bold() }
                    .width(70)
                TableColumn("Hands") { Text(Format.integer($0.hands)).monospacedDigit() }
                TableColumn("bb") { row in
                    Text(Format.signed(row.netBB)).monospacedDigit().foregroundStyle(Color.result(row.netBB))
                }
                TableColumn("bb/100") { row in
                    Text(Format.signed(row.bbPer100, digits: 2)).monospacedDigit().foregroundStyle(Color.result(row.bbPer100 ?? 0))
                }
                TableColumn("VPIP") { Text(Format.percent($0.vpip)).monospacedDigit() }
                TableColumn("PFR") { Text(Format.percent($0.pfr)).monospacedDigit() }
                TableColumn("RFI") { Text(Format.percent($0.rfi)).monospacedDigit() }
                TableColumn("3bet") { Text(Format.percent($0.threeBet)).monospacedDigit() }
            }
            #else
            // Table no iPhone mostra só a primeira coluna: aqui vira uma linha por posição.
            ForEach(positions) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(row.position.rawValue).font(.headline)
                        Text("\(row.hands) hands").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(verbatim: "\(Format.signed(row.netBB)) bb").monospacedDigit().foregroundStyle(Color.result(row.netBB))
                    }
                    Text(verbatim: "bb/100 \(Format.signed(row.bbPer100, digits: 2)) · VPIP \(Format.percent(row.vpip)) · PFR \(Format.percent(row.pfr)) · RFI \(Format.percent(row.rfi)) · 3bet \(Format.percent(row.threeBet))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Divider()
            }
            #endif
        }
        .padding(20)
    }
}
