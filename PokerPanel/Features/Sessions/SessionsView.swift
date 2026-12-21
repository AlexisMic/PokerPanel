import PokerCore
import SwiftUI

struct SessionsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List(model.sessions) { session in
            NavigationLink(value: SessionLink(session: session)) {
                SessionRow(session: session, analyzed: model.report(for: session) != nil)
            }
        }
        .overlay {
            if model.sessions.isEmpty {
                ContentUnavailableView("No sessions in this period", systemImage: "calendar")
            }
        }
    }
}

/// Relatório do coach num sheet, com o replayer das mãos citadas.
struct ReportSheet: View {
    let report: CoachReport
    let close: () -> Void
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            CoachReportView(report: report) { path.append($0) }
                .navigationDestination(for: String.self) { HandReplayView(handID: $0) }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Close", action: close) }
                }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 620)
        #endif
    }
}

struct SessionRow: View {
    let session: SessionSummary
    var analyzed = false

    var body: some View {
        let net = Double(session.netCents) / 100
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.start, format: .dateTime.weekday(.abbreviated).day().month().year().hour().minute())
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                SessionInfoLine(session: session)
                    .font(.caption)
            }
            Spacer()
            Text(Format.usd(net))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.result(net))
            // Coluna fixa na borda direita (seta + ✨ com vaga reservada), alinhada entre as linhas
            // mesmo quando o valor muda de largura.
            SessionResultBadge(netUSD: net, netBB: session.netBB, showsAmount: false)
                .font(.title3)
                .frame(width: 22)
            CoachAnalyzedMark(analyzed: analyzed)
                .frame(width: 18)
        }
        .padding(.vertical, 4)
    }

    static func duration(_ session: SessionSummary) -> String {
        Duration.seconds(session.end.timeIntervalSince(session.start))
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

/// Limites, mãos, mesas e duração. Sem largura para uma linha só, o texto vai para baixo da etiqueta.
struct SessionInfoLine: View {
    let session: SessionSummary

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                StakeTag(stakes: session.stakes)
                info
            }
            VStack(alignment: .leading, spacing: 2) {
                StakeTag(stakes: session.stakes)
                info
            }
        }
    }

    private var info: some View {
        Text("\(session.handCount) hands · \(session.tables.count) tables · \(SessionRow.duration(session))")
            .foregroundStyle(.secondary)
    }
}

/// Limites da sessão: "NL10" ou "NL10 + NL25". Herda a fonte de onde está.
struct StakeTag: View {
    let stakes: [Stake]

    var body: some View {
        Text(verbatim: stakes.map(\.name).joined(separator: " + "))
            .fontWeight(.medium)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
    }
}

/// Faixa no topo do Dashboard quando uma sessão acaba de terminar (só no Mac).
struct SessionOfferBanner: View {
    @Environment(AppModel.self) private var model
    let session: SessionSummary
    @State private var openReport: CoachReport?

    var body: some View {
        let net = Double(session.netCents) / 100
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "sparkles").font(.title2).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text("New session: analyze it with the coach?").font(.headline)
                Text("\(SessionRow.duration(session)) · \(session.handCount) hands · \(Format.usd(net))")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.isAdvising {
                ProgressView().controlSize(.small)
            } else {
                Button("Not Now") { model.dismissSessionOffer() }
                Button {
                    Task {
                        await model.analyzeSession(session)
                        openReport = model.report(for: session)
                    }
                } label: {
                    Text("Analyze (~US$0.07)")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(12)
        .background(.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .sheet(item: $openReport) { report in
            ReportSheet(report: report) { openReport = nil }
        }
    }
}
