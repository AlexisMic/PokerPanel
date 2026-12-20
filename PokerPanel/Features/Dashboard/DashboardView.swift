import Charts
import PokerCore
import SwiftUI

struct DashboardView: View {
    @Environment(AppModel.self) private var model
    private static let sessionLimit = 10

    var body: some View {
        let snapshot = model.snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SummaryTiles(snapshot: snapshot)

                if model.curve.points.count > 1 {
                    ResultCurveChart(curve: model.curve, allInHands: snapshot.allInHands)
                }

                if let gap = snapshot.vpipPfrGap, gap > 6 {
                    Label("Gap VPIP − PFR de \(Format.decimal(gap)) pontos: acima de 6 indica calls passivos demais.",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Estatísticas").font(.title3.bold())
                    Text("Faixa = winning NL10. Valores atenuados ainda não têm a amostra mínima.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                        ForEach(snapshot.readings) { StatCard(reading: $0) }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Sessões").font(.title3.bold())
                    if model.sessions.isEmpty {
                        Text("Nenhuma sessão no período.").foregroundStyle(.secondary)
                    } else {
                        ForEach(model.sessions.prefix(Self.sessionLimit)) { session in
                            SessionRow(session: session)
                            Divider()
                        }
                        if model.sessions.count > Self.sessionLimit {
                            Text("Mais \(model.sessions.count - Self.sessionLimit) sessões na aba Sessões.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(20)
        }
        .overlay(alignment: .topTrailing) {
            if model.isLoading { ProgressView().controlSize(.small).padding() }
        }
    }
}

struct SummaryTiles: View {
    let snapshot: DashboardSnapshot

    var body: some View {
        #if os(macOS)
        HStack(spacing: 12) { tiles }
        #else
        // No iPhone os 7 blocos não cabem numa linha.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 12)], spacing: 12) { tiles }
        #endif
    }

    @ViewBuilder
    private var tiles: some View {
        Tile(title: "Mãos", value: Format.integer(snapshot.hands))
        Tile(title: "Resultado", value: Format.usd(snapshot.netUSD), color: .result(snapshot.netUSD))
        Tile(title: "Big blinds", value: Format.signed(snapshot.netBB), color: .result(snapshot.netBB))
        Tile(title: "bb/100", value: Format.signed(snapshot.bbPer100, digits: 2), color: .result(snapshot.bbPer100 ?? 0))
        Tile(title: "Ajustado EV", value: Format.usd(snapshot.evNetUSD), color: .result(snapshot.evNetUSD))
        Tile(title: "EV bb/100", value: Format.signed(snapshot.evBBPer100, digits: 2), color: .result(snapshot.evBBPer100 ?? 0))
        Tile(title: "Rake pago", value: snapshot.rakeUSD.formatted(.currency(code: "USD")))
    }
}

struct Tile: View {
    let title: String
    let value: String
    var color: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.semibold)).monospacedDigit().foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct StatCard: View {
    let reading: StatReading

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(reading.stat.name).font(.headline)
                Spacer()
                Circle()
                    .fill(Color.verdict(reading.verdict))
                    .frame(width: 8, height: 8)
                    .help(verdictHelp)
            }
            Text(Format.reading(reading))
                .font(.title.weight(.semibold))
                .monospacedDigit()
            if let target = Format.target(reading) {
                Text("Faixa: \(target)").font(.caption).foregroundStyle(.secondary)
            }
            Text("Amostra: \(Format.integer(reading.sample)) de \(Format.integer(reading.stat.minimumSample))")
                .font(.caption2)
                .foregroundStyle(reading.hasEnoughSample ? Color.secondary : Color.orange)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .opacity(reading.hasEnoughSample || reading.value == nil ? 1 : 0.65)
        .accessibilityElement(children: .combine)
    }

    private var verdictHelp: String {
        switch reading.verdict {
        case .inRange: "Dentro da faixa"
        case .outOfRange: "Fora da faixa"
        case .redFlag: "Red flag"
        case nil: "Sem dados"
        }
    }
}

struct ResultCurveChart: View {
    let curve: ResultCurve
    let allInHands: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Resultado acumulado").font(.title3.bold())
                Spacer()
                Text("\(Format.integer(allInHands)) all-ins antes do river")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Chart {
                ForEach(curve.points) { point in
                    LineMark(x: .value("Mão", point.hand), y: .value("bb", point.netBB), series: .value("Curva", "Real"))
                        .foregroundStyle(by: .value("Curva", "Real"))
                    LineMark(x: .value("Mão", point.hand), y: .value("bb", point.evNetBB), series: .value("Curva", "Ajustado EV"))
                        .foregroundStyle(by: .value("Curva", "Ajustado EV"))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
                RuleMark(y: .value("Zero", 0)).foregroundStyle(.secondary.opacity(0.4))
            }
            .chartForegroundStyleScale(["Real": Color.accentColor, "Ajustado EV": Color.orange])
            .chartXAxisLabel("Mãos")
            .chartYAxisLabel("bb")
            .frame(height: 220)
        }
    }
}
