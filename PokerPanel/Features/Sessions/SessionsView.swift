import PokerCore
import SwiftUI

struct SessionsView: View {
    @Environment(AppModel.self) private var model
    @State private var openReport: CoachReport?

    var body: some View {
        List(model.sessions) { session in
            SessionRow(session: session, analyzed: model.report(for: session) != nil)
                .contextMenu { actions(for: session) }
                #if os(iOS)
                .swipeActions { actions(for: session) }
                #endif
        }
        .overlay {
            if model.sessions.isEmpty {
                ContentUnavailableView("No sessions in this period", systemImage: "calendar")
            }
        }
        .sheet(item: $openReport) { report in
            ReportSheet(report: report) { openReport = nil }
        }
    }

    @ViewBuilder
    private func actions(for session: SessionSummary) -> some View {
        if let report = model.report(for: session) {
            Button("Open Analysis", systemImage: "text.bubble") { openReport = report }
        }
        if model.hasAPIKey {
            Button(model.report(for: session) == nil ? "Analyze Session" : "Analyze Again", systemImage: "sparkles") {
                Task {
                    await model.analyzeSession(session)
                    openReport = model.report(for: session)
                }
            }
            .disabled(model.isAdvising || session.handCount == 0)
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
                Text("\(session.handCount) hands · \(session.tables.count) tables · \(duration)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(Format.usd(net))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.result(net))
            // Coluna fixa na borda direita (seta + ✨ com vaga reservada), alinhada entre as linhas
            // mesmo quando o valor muda de largura.
            SessionResultBadge(netUSD: net, netBB: session.netBB, showsAmount: false, analyzed: analyzed)
                .font(.title3)
                .frame(width: 22)
            Image(systemName: "sparkles")
                .foregroundStyle(.yellow)
                .frame(width: 18)
                .opacity(analyzed ? 1 : 0)
                .help(analyzed ? String(localized: "Analyzed by the coach") : "")
                .accessibilityHidden(!analyzed)
                .accessibilityLabel(Text("Analyzed by the coach"))
        }
        .padding(.vertical, 4)
    }

    private var duration: String {
        Self.duration(session)
    }

    static func duration(_ session: SessionSummary) -> String {
        Duration.seconds(session.end.timeIntervalSince(session.start))
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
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
