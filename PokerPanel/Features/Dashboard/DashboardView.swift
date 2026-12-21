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
                if let session = model.sessionOffer {
                    SessionOfferBanner(session: session)
                }
                SummaryTiles(snapshot: snapshot)

                if model.curve.points.count > 1 {
                    ResultCurveChart(curve: model.curve, allInHands: snapshot.allInHands)
                }

                if snapshot.stakeResults.count > 1 {
                    StakeBreakdown(results: snapshot.stakeResults) { model.stakeFilter = $0 }
                }

                if let gap = snapshot.vpipPfrGap, gap > 6 {
                    Label("VPIP − PFR gap of \(Format.decimal(gap)) points: above 6 means too many passive calls.",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Stats").font(.title3.bold())
                    ReferenceCaption(snapshot: snapshot)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                        ForEach(snapshot.readings) { StatCard(reading: $0, reference: snapshot.reference) }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Sessions").font(.title3.bold())
                    if model.sessions.isEmpty {
                        Text("No sessions in this period.").foregroundStyle(.secondary)
                    } else {
                        ForEach(model.sessions.prefix(Self.sessionLimit)) { session in
                            NavigationLink(value: SessionLink(session: session)) {
                                SessionRow(session: session, analyzed: model.report(for: session) != nil)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Open the session")
                            Divider()
                        }
                        if model.sessions.count > Self.sessionLimit {
                            Text("\(model.sessions.count - Self.sessionLimit) more sessions in the Sessions tab.")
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

/// De onde vêm as faixas das stats: os limites da tabela, a mistura e o aviso de mesas maiores que 6-max.
struct ReferenceCaption: View {
    let snapshot: DashboardSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Range = winning \(snapshot.reference.displayName) player. Dimmed values don't have the minimum sample yet.")
            if snapshot.reference.isBlended {
                Text("You played more than one level: each range is weighted by how often the stat came up at each one.")
            }
            if snapshot.fullRingHands > 0 {
                Text("Hands with 7 or more players: \(Format.integer(snapshot.fullRingHands)). The ranges are for 6-max.")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// Resultado de cada limite, julgado pela própria tabela. No total, dois desvios opostos podem se cancelar;
/// aqui eles aparecem. Tocar num limite aplica o filtro.
struct StakeBreakdown: View {
    let results: [StakeResult]
    let select: (Stake) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("By stakes").font(.title3.bold())
            ForEach(results) { result in
                Button {
                    select(result.stake)
                } label: {
                    row(result).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Show only \(result.stake.name)")
                Divider()
            }
        }
    }

    private func row(_ result: StakeResult) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: result.stake.name).font(.headline)
                Text("Hands: \(Format.integer(result.hands))").font(.caption).foregroundStyle(.secondary)
                if !result.redFlags.isEmpty {
                    Text("Red flags: \(result.redFlags.map(\.name).formatted(.list(type: .and)))")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.usd(result.netUSD)).font(.headline).foregroundStyle(Color.result(result.netUSD))
                Text(verbatim: "\(Format.signed(result.bbPer100, digits: 2)) bb/100 · EV \(Format.signed(result.evBBPer100, digits: 2))")
                    .multilineTextAlignment(.trailing)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
        }
        .padding(.vertical, 2)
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
        Tile(title: "Hands", value: Format.integer(snapshot.hands))
        Tile(title: "Result", value: Format.usd(snapshot.netUSD), color: .result(snapshot.netUSD))
        Tile(title: "Big blinds", value: Format.signed(snapshot.netBB), color: .result(snapshot.netBB))
        Tile(title: "bb/100", value: Format.signed(snapshot.bbPer100, digits: 2), color: .result(snapshot.bbPer100 ?? 0),
             info: StatInfo.info(for: .bbPer100, reference: snapshot.reference))
        Tile(title: "EV-adjusted", value: Format.usd(snapshot.evNetUSD), color: .result(snapshot.evNetUSD))
        Tile(title: "EV bb/100", value: Format.signed(snapshot.evBBPer100, digits: 2), color: .result(snapshot.evBBPer100 ?? 0),
             info: StatInfo.evBBPer100(reference: snapshot.reference))
        Tile(title: "Rake paid", value: snapshot.rakeUSD.formatted(.currency(code: "USD")))
    }
}

struct Tile: View {
    let title: LocalizedStringKey
    let value: String
    var color: Color = .primary
    var info: StatInfo?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                if let info { StatInfoButton(info: info).font(.caption) }
            }
            Text(value).font(.title2.weight(.semibold)).monospacedDigit().foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct StatCard: View {
    let reading: StatReading
    let reference: BenchmarkSet

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(reading.stat.name).font(.headline)
                StatInfoButton(info: StatInfo.info(for: reading.stat, reference: reference))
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
                Text("Range: \(target)").font(.caption).foregroundStyle(.secondary)
            }
            Text("Sample: \(Format.integer(reading.sample)) of \(Format.integer(reading.stat.minimumSample))")
                .font(.caption2)
                .foregroundStyle(reading.hasEnoughSample ? Color.secondary : Color.orange)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .opacity(reading.hasEnoughSample || reading.value == nil ? 1 : 0.65)
        .accessibilityElement(children: .contain)
    }

    private var verdictHelp: String {
        switch reading.verdict {
        case .inRange: String(localized: "In range")
        case .outOfRange: String(localized: "Out of range")
        case .redFlag: String(localized: "Red flag")
        case nil: String(localized: "No data")
        }
    }
}

struct ResultCurveChart: View {
    let curve: ResultCurve
    let allInHands: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Cumulative result").font(.title3.bold())
                Spacer()
                Text("\(allInHands) all-ins before the river")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            let real = String(localized: "Actual")
            let ev = String(localized: "EV-adjusted")
            let series = String(localized: "Curve")
            Chart {
                ForEach(curve.points) { point in
                    LineMark(x: .value("Hand", point.hand), y: .value("bb", point.netBB), series: .value(series, real))
                        .foregroundStyle(by: .value(series, real))
                    LineMark(x: .value("Hand", point.hand), y: .value("bb", point.evNetBB), series: .value(series, ev))
                        .foregroundStyle(by: .value(series, ev))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
                RuleMark(y: .value("Zero", 0)).foregroundStyle(.secondary.opacity(0.4))
            }
            .chartForegroundStyleScale([real: Color.accentColor, ev: Color.orange])
            .chartXAxisLabel("Hands")
            .chartYAxisLabel("bb")
            .frame(height: 220)
        }
    }
}
