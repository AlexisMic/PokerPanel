import Charts
import PokerCore
import SwiftUI

struct PositionsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let positions = model.snapshot.positions
        VStack(alignment: .leading, spacing: 16) {
            Chart(positions) { row in
                BarMark(
                    x: .value("Posição", row.position.rawValue),
                    y: .value("bb", row.netBB)
                )
                .foregroundStyle(Color.result(row.netBB))
                .annotation(position: row.netBB >= 0 ? .top : .bottom) {
                    Text(Format.signed(row.netBB, digits: 0)).font(.caption2).monospacedDigit()
                }
            }
            .chartXScale(domain: Position.allCases.map(\.rawValue))
            .chartYAxisLabel("Resultado (bb)")
            .frame(height: 220)

            Table(positions) {
                TableColumn("Posição") { Text($0.position.rawValue).bold() }
                    .width(70)
                TableColumn("Mãos") { Text(Format.integer($0.hands)).monospacedDigit() }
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
        }
        .padding(20)
    }
}
