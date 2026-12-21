import PokerCore
import SwiftUI

struct CoachView: View {
    @Environment(AppModel.self) private var model
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif
    @State private var selection: CoachReport.ID?
    @State private var replayHandID: String?
    @State private var filter: ReportFilter = .all

    enum ReportFilter: String, CaseIterable, Identifiable {
        case all, sessions, periods
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: String(localized: "All", comment: "Coach reports filter")
            case .sessions: String(localized: "Sessions", comment: "Coach reports filter")
            case .periods: String(localized: "Periods", comment: "Coach reports filter")
            }
        }
    }

    private var reports: [CoachReport] {
        switch filter {
        case .all: model.coachReports
        case .sessions: model.coachReports.filter { $0.sessionKey != nil }
        case .periods: model.coachReports.filter { $0.sessionKey == nil }
        }
    }

    private var filterPicker: some View {
        Picker("Show", selection: $filter) {
            ForEach(ReportFilter.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    var body: some View {
        Group {
            #if os(macOS)
            splitBody
            #else
            listBody
            #endif
        }
        .task { await model.loadCoachReports() }
        .sheet(item: Binding(get: { replayHandID.map(IdentifiedID.init) }, set: { replayHandID = $0?.id })) { item in
            #if os(macOS)
            VStack(spacing: 0) {
                HandReplayView(handID: item.id)
                HStack { Spacer(); Button("Close") { replayHandID = nil }.keyboardShortcut(.cancelAction) }.padding()
            }
            .frame(minWidth: 560, idealWidth: 1000, minHeight: 600, idealHeight: 760)
            #else
            NavigationStack {
                HandReplayView(handID: item.id)
                    .navigationTitle("Replayer")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Close") { replayHandID = nil } }
                    }
            }
            #endif
        }
    }

    #if os(iOS)
    private var listBody: some View {
        List {
            // Sem `.borderless`, um toque na linha dispara todos os botões dela.
            Section { actions.buttonStyle(.borderless) }
            Section {
                filterPicker
                ForEach(reports) { report in
                    NavigationLink(value: report.id) { CoachReportRow(report: report) }
                        .swipeActions {
                            Button("Delete", role: .destructive) { model.deleteReport(report) }
                        }
                }
                if model.coachReports.isEmpty {
                    Text("No analyses yet. Pick a period and run the first one.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Analyses")
            }
        }
        .navigationDestination(for: CoachReport.ID.self) { id in
            if let report = model.coachReports.first(where: { $0.id == id }) {
                CoachReportView(report: report) { replayHandID = $0 }
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
    #endif

    private func showSettings() {
        #if os(macOS)
        openSettings()
        #else
        model.isShowingSettings = true
        #endif
    }

    #if os(macOS)
    private var splitBody: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 0) {
                actions.padding(12)
                filterPicker.padding(.horizontal, 12).padding(.bottom, 8)
                Divider()
                List(reports, selection: $selection) { report in
                    CoachReportRow(report: report)
                        .contextMenu {
                            Button("Delete", role: .destructive) { model.deleteReport(report) }
                        }
                }
                .overlay {
                    if model.coachReports.isEmpty {
                        ContentUnavailableView("No analyses yet", systemImage: "sparkles",
                                               description: Text("Pick a period in the toolbar and run the first one."))
                    }
                }
            }
            .frame(minWidth: 240, idealWidth: 260, maxWidth: 320, maxHeight: .infinity)

            Group {
                if let report = reports.first(where: { $0.id == selection }) ?? (selection == nil ? reports.first : nil) {
                    CoachReportView(report: report) { replayHandID = $0 }
                } else {
                    ContentUnavailableView("Select an analysis", systemImage: "text.bubble")
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    #endif

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Period: \(model.periodTitle)").font(.subheadline)
            if model.hasAPIKey {
                Button {
                    Task { await model.requestAdvice() }
                } label: {
                    Label("Analyze Period", systemImage: "sparkles").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isAdvising || model.snapshot.hands == 0)
            } else {
                Button("Set Up API Key…") { showSettings() }
                    .buttonStyle(.borderedProminent)
                Text("The coach only needs the API key to work.").font(.caption).foregroundStyle(.secondary)
            }
            if let chars = model.coachProgress {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(chars == 0 ? "Preparing data and thinking…" : "Receiving response (\(Format.integer(chars)) characters)…")
                        .font(.caption)
                }
            }
        }
    }
}

struct CoachReportRow: View {
    let report: CoachReport

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Label(report.periodLabel, systemImage: report.sessionKey == nil ? "calendar" : "suit.spade")
                    .font(.headline)
                Text(report.createdAt, format: .dateTime.day().month().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
                Text("\(report.export.results.hands) hands · US$\(String(format: "%.3f", report.costUSD))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if report.sessionKey != nil {
                Spacer(minLength: 4)
                SessionResultBadge(netUSD: report.export.results.netUSD, netBB: report.export.results.netBB)
                    .font(.callout.weight(.semibold))
            }
        }
    }
}

private struct IdentifiedID: Identifiable {
    let id: String
}

struct CoachReportView: View {
    let report: CoachReport
    let openHand: (String) -> Void

    var body: some View {
        ScrollView {
            CoachReportContent(report: report, openHand: openHand)
                .padding(20)
                .textSelection(.enabled)
        }
    }
}

/// Corpo do relatório, sem rolagem própria: vai no `CoachReportView` e na tela da sessão.
struct CoachReportContent: View {
    let report: CoachReport
    let openHand: (String) -> Void
    /// A tela da sessão já mostra a data no topo: lá o cabeçalho fica só com o compartilhar.
    var showsTitle = true

    var body: some View {
        let advice = report.advice
        let verification = CoachVerifier.verify(advice, export: report.export)
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    if showsTitle {
                        Text(report.periodLabel).font(.title2.bold())
                    }
                    Spacer()
                    ShareLink(item: CoachReportShare(report: report), preview: SharePreview(report.periodLabel)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .help("Share this analysis as a PDF")
                }
                AnalysisProfileCard(export: report.export)
                Text(advice.summary)
                Label(advice.sampleWarning, systemImage: "chart.bar.doc.horizontal")
                    .font(.callout).foregroundStyle(.secondary)
                Label(advice.resultVsLuck, systemImage: "dice").font(.callout).foregroundStyle(.secondary)
            }

            section("Leaks") {
                // Confirmados primeiro, por prioridade; os incertos (contraditos pelos números) vão para o fim.
                let leaks = zip(advice.leaks, verification.leakChecks).sorted {
                    ($0.1.isUncertain ? 1 : 0, $0.0.priority) < ($1.1.isUncertain ? 1 : 0, $1.0.priority)
                }
                ForEach(Array(leaks.enumerated()), id: \.offset) { _, pair in
                    leakCard(pair.0, check: pair.1)
                }
            }

            if !advice.strengths.isEmpty {
                section("Strengths") {
                    ForEach(advice.strengths, id: \.self) { Label($0, systemImage: "checkmark.circle").foregroundStyle(.green) }
                }
            }

            if !verification.validHandNotes.isEmpty {
                section("Hand notes") {
                    ForEach(verification.validHandNotes) { note in
                        let contradicted = verification.contradictedNoteIDs.contains(note.handID)
                        HStack(alignment: .top) {
                            Button(note.handID) { openHand(note.handID) }.linkButtonStyle()
                            Text(Self.verdictLabel(note.verdict))
                                .font(.caption.bold())
                                .foregroundStyle(Self.verdictColor(note.verdict))
                                .frame(width: 70, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(note.note)
                                if contradicted {
                                    Label("Uncertain: this contradicts the reference range for the preflop decision.",
                                          systemImage: "questionmark.diamond")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .opacity(contradicted ? 0.7 : 1)
                    }
                }
            }

            section("Plan for the next session") {
                ForEach(Array(advice.nextSessionPlan.enumerated()), id: \.offset) { index, item in
                    Text(verbatim: "\(index + 1). \(item)")
                }
            }
        }
    }

    private func leakCard(_ leak: CoachAdvice.Leak, check: CoachVerification.LeakCheck) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: "P\(leak.priority)")
                    .font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(check.isUncertain ? Color.gray
                                : leak.priority == 1 ? Color.red : leak.priority == 2 ? Color.orange : Color.yellow,
                                in: Capsule())
                    .foregroundStyle(.white)
                Text(leak.title).font(.headline)
                if check.isUncertain {
                    Spacer(minLength: 4)
                    Label("Uncertain", systemImage: "questionmark.diamond")
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                }
            }
            if check.isUncertain {
                ForEach(check.issues, id: \.self) { issue in
                    Text(verbatim: issue.text(check)).font(.caption).foregroundStyle(.orange)
                }
            }
            Group {
                Text(leak.evidence).font(.callout).foregroundStyle(.secondary)
                Text(leak.fix)
            }
            .opacity(check.isUncertain ? 0.7 : 1)
            if let low = check.lowSample {
                Label("Small sample: \(Format.integer(low.sample)) of the \(Format.integer(low.minimum)) needed",
                      systemImage: "chart.bar.doc.horizontal")
                    .font(.caption).foregroundStyle(.secondary)
            }
            handLinks(check.validHandIDs)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title3.bold())
            content()
        }
    }

    private func handLinks(_ ids: [String]) -> some View {
        HStack {
            ForEach(ids, id: \.self) { id in
                Button(id) { openHand(id) }.linkButtonStyle().font(.caption)
            }
        }
    }

    static func verdictLabel(_ verdict: String) -> String {
        switch verdict {
        case "good": String(localized: "Good", comment: "Coach verdict on a hand")
        case "mistake": String(localized: "Mistake", comment: "Coach verdict on a hand")
        case "cooler": String(localized: "Cooler", comment: "Coach verdict on a hand")
        case "variance": String(localized: "Variance", comment: "Coach verdict on a hand")
        default: verdict
        }
    }

    static func verdictColor(_ verdict: String) -> Color {
        switch verdict {
        case "good": .green
        case "mistake": .red
        case "cooler": .purple
        default: .secondary
        }
    }
}
