import PokerCore
import SwiftUI

/// Destino de navegação da tela da sessão (Dashboard e aba Sessões).
struct SessionLink: Hashable {
    let session: SessionSummary
}

/// Tela da sessão: resultado e stats, análise do coach (ou o botão para analisar) e as mãos da sessão,
/// com as citadas pelo coach marcadas. Clicar numa mão abre o replayer.
struct SessionDetailView: View {
    @Environment(AppModel.self) private var model
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif
    let initial: SessionSummary
    @State private var data: SessionDetailData?
    @State private var replayHandID: String?
    @State private var handScope: HandScope = .all
    @State private var showsStats = false

    enum HandScope: Hashable { case all, cited }

    /// Valores atuais: mãos importadas depois mudam a sessão, mas a chave (primeira mão) é a mesma.
    private var session: SessionSummary { model.sessions.first { $0.key == initial.key } ?? initial }
    private var report: CoachReport? { model.report(for: session) }

    var body: some View {
        let session = session
        let report = report
        let cited = report.map(Self.citedHands) ?? [:]
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header(session)
                coachSection(session, report: report)
                handsSection(cited: cited)
            }
            .padding(20)
        }
        .navigationTitle(AppModel.sessionLabel(session))
        .navigationDestination(item: $replayHandID) { id in
            HandReplayView(handID: id)
                .navigationTitle("Replayer")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
        }
        // Recarrega quando chegam mãos novas para a sessão.
        .task(id: session.handCount) { data = await model.sessionDetail(for: session) }
    }

    // MARK: Cabeçalho

    private func header(_ session: SessionSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.start, format: .dateTime.weekday(.wide).day().month(.wide).year())
                    .font(.title2.bold())
                Text(verbatim: "\(session.start.formatted(date: .omitted, time: .shortened)) – \(session.end.formatted(date: .omitted, time: .shortened))")
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    StakeTag(stakes: session.stakes)
                    Text("\(session.handCount) hands · \(session.tables.count) tables · \(SessionRow.duration(session))")
                        .foregroundStyle(.secondary)
                }
                .font(.callout)
            }
            if let snapshot = data?.snapshot {
                SessionTiles(snapshot: snapshot)
                DisclosureGroup("Session stats", isExpanded: $showsStats) {
                    Text("Few hands per session: most stats won't reach the minimum sample. Use them as a hint, not a verdict.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ReferenceCaption(snapshot: snapshot)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                        ForEach(snapshot.readings) { StatCard(reading: $0, reference: snapshot.reference) }
                    }
                    .padding(.top, 4)
                }
                .font(.headline)
            }
        }
    }

    // MARK: Coach

    private func coachSection(_ session: SessionSummary, report: CoachReport?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label("Coach analysis", systemImage: "sparkles")
                    .font(.title3.bold())
                if let report {
                    Text(report.createdAt, format: .dateTime.day().month().hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                analyzeButton(session, report: report)
            }
            if let chars = model.coachProgress {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(chars == 0 ? "Preparing data and thinking…" : "Receiving response (\(Format.integer(chars)) characters)…")
                        .font(.caption)
                }
            }
            if let report {
                CoachReportContent(report: report, openHand: { replayHandID = $0 }, showsTitle: false)
                    .textSelection(.enabled)
            } else if model.hasAPIKey {
                Text("This session hasn't been analyzed yet. The coach reviews your stats, positions and key hands of the session.")
                    .foregroundStyle(.secondary)
            } else {
                Text("The coach only needs the API key to work.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func analyzeButton(_ session: SessionSummary, report: CoachReport?) -> some View {
        if !model.hasAPIKey {
            Button("Set Up API Key…") { showSettings() }
        } else if report == nil {
            Button("Analyze Session", systemImage: "sparkles") { analyze(session) }
                .buttonStyle(.borderedProminent)
                .disabled(model.isAdvising || session.handCount == 0)
        } else {
            let reason = model.reanalysisReason(for: session)
            Button(Self.reanalyzeTitle(reason), systemImage: "arrow.clockwise") { analyze(session) }
                .disabled(reason == nil || model.isAdvising)
                .help(Self.reanalyzeHelp(reason))
        }
    }

    private func analyze(_ session: SessionSummary) {
        Task { await model.analyzeSession(session) }
    }

    private func showSettings() {
        #if os(macOS)
        openSettings()
        #else
        model.isShowingSettings = true
        #endif
    }

    static func reanalyzeTitle(_ reason: SessionReanalysis.Reason?) -> String {
        switch reason {
        case nil: String(localized: "Analyze Again")
        case let .newHands(count): String(localized: "Analyze Again · \(count) new hands")
        case .coachUpdated: String(localized: "Analyze Again · coach updated")
        }
    }

    static func reanalyzeHelp(_ reason: SessionReanalysis.Reason?) -> String {
        switch reason {
        case nil: String(localized: "Up to date: no new hands and no coach updates since this analysis.")
        case .newHands: String(localized: "Hands were imported for this session after the analysis.")
        case .coachUpdated: String(localized: "The coach was updated (prompt or ranges) after this analysis.")
        }
    }

    // MARK: Mãos

    /// Mãos citadas no relatório (só IDs que existem no export): veredito da nota, ou `nil` se só aparece num leak.
    static func citedHands(_ report: CoachReport) -> [String: String?] {
        let verification = CoachVerifier.verify(report.advice, export: report.export)
        var cited: [String: String?] = [:]
        for id in verification.leakChecks.flatMap(\.validHandIDs) { cited[id] = .some(nil) }
        for note in verification.validHandNotes { cited[note.handID] = .some(note.verdict) }
        return cited
    }

    private func handsSection(cited: [String: String?]) -> some View {
        let all = data?.hands ?? []
        let citedRows = all.filter { cited[$0.id] != nil }
        let scope: HandScope = citedRows.isEmpty ? .all : handScope
        let rows = scope == .cited ? citedRows : all
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Hands").font(.title3.bold())
                Spacer()
                if !citedRows.isEmpty {
                    Picker("Show", selection: $handScope) {
                        Text("All (\(all.count))").tag(HandScope.all)
                        Text("Cited by the coach (\(citedRows.count))").tag(HandScope.cited)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
            }
            if data == nil {
                ProgressView().frame(maxWidth: .infinity)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in
                        Button {
                            replayHandID = row.id
                        } label: {
                            HStack(spacing: 8) {
                                HandRowView(row: row)
                                CoachHandMark(verdict: cited[row.id])
                                    .frame(width: 84, alignment: .trailing)
                            }
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                }
            }
        }
    }
}

/// Resultado da sessão em blocos, como no Dashboard.
private struct SessionTiles: View {
    let snapshot: DashboardSnapshot

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 12)], spacing: 12) {
            Tile(title: "Result", value: Format.usd(snapshot.netUSD), color: .result(snapshot.netUSD))
            Tile(title: "Big blinds", value: Format.signed(snapshot.netBB), color: .result(snapshot.netBB))
            Tile(title: "bb/100", value: Format.signed(snapshot.bbPer100, digits: 2), color: .result(snapshot.bbPer100 ?? 0),
                 info: StatInfo.info(for: .bbPer100, reference: snapshot.reference))
            Tile(title: "EV bb/100", value: Format.signed(snapshot.evBBPer100, digits: 2), color: .result(snapshot.evBBPer100 ?? 0),
                 info: StatInfo.evBBPer100(reference: snapshot.reference))
            Tile(title: "Rake paid", value: snapshot.rakeUSD.formatted(.currency(code: "USD")))
        }
    }
}

/// Marca das mãos citadas pelo coach na lista da sessão: ✨ e, se houver nota, o veredito.
struct CoachHandMark: View {
    /// `nil` = não citada; `.some(nil)` = citada num leak, sem nota; `.some(v)` = nota com veredito.
    let verdict: String??

    var body: some View {
        if let verdict {
            HStack(spacing: 4) {
                if let verdict {
                    Text(CoachReportContent.verdictLabel(verdict))
                        .font(.caption.bold())
                        .foregroundStyle(CoachReportContent.verdictColor(verdict))
                }
                Image(systemName: "sparkles").foregroundStyle(.yellow)
            }
            .help("Cited by the coach")
            .accessibilityElement(children: .combine)
        }
    }
}
