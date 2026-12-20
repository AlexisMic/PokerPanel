import PokerCore
import SwiftUI

struct CoachView: View {
    @Environment(AppModel.self) private var model
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif
    @State private var selection: CoachReport.ID?
    @State private var replayHandID: String?
    @State private var copied = false

    var body: some View {
        Group {
            #if os(macOS)
            splitBody
            #else
            listBody
            #endif
        }
        .task { model.loadCoachReports() }
        .sheet(item: Binding(get: { replayHandID.map(IdentifiedID.init) }, set: { replayHandID = $0?.id })) { item in
            #if os(macOS)
            VStack(spacing: 0) {
                HandReplayView(handID: item.id)
                HStack { Spacer(); Button("Fechar") { replayHandID = nil }.keyboardShortcut(.cancelAction) }.padding()
            }
            .frame(minWidth: 520, minHeight: 560)
            #else
            NavigationStack {
                HandReplayView(handID: item.id)
                    .navigationTitle("Replayer")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Fechar") { replayHandID = nil } }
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
            Section("Análises") {
                ForEach(model.coachReports) { report in
                    NavigationLink(value: report.id) { CoachReportRow(report: report) }
                        .swipeActions {
                            Button("Apagar", role: .destructive) { model.deleteReport(report) }
                        }
                }
                if model.coachReports.isEmpty {
                    Text("Nenhuma análise ainda. Escolha o período e gere a primeira.")
                        .foregroundStyle(.secondary)
                }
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
                Divider()
                List(model.coachReports, selection: $selection) { report in
                    CoachReportRow(report: report)
                        .contextMenu {
                            Button("Apagar", role: .destructive) { model.deleteReport(report) }
                        }
                }
                .overlay {
                    if model.coachReports.isEmpty {
                        ContentUnavailableView("Nenhuma análise ainda", systemImage: "sparkles",
                                               description: Text("Escolha o período na barra e gere a primeira."))
                    }
                }
            }
            .frame(minWidth: 240, idealWidth: 260, maxWidth: 320, maxHeight: .infinity)

            Group {
                if let report = model.coachReports.first(where: { $0.id == selection }) ?? (selection == nil ? model.coachReports.first : nil) {
                    CoachReportView(report: report) { replayHandID = $0 }
                } else {
                    ContentUnavailableView("Selecione uma análise", systemImage: "text.bubble")
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    #endif

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Período: \(model.period.title)").font(.subheadline)
            if model.hasAPIKey {
                Button {
                    Task { await model.requestAdvice() }
                } label: {
                    Label("Analisar período", systemImage: "sparkles").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isAdvising || model.snapshot.hands == 0)
            } else {
                Button("Configurar chave da API…") { showSettings() }
                    .buttonStyle(.borderedProminent)
                Text("Falta só a chave para o coach funcionar.").font(.caption).foregroundStyle(.secondary)
            }
            if let chars = model.coachProgress {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(chars == 0 ? "Montando dados e pensando…" : "Recebendo resposta (\(Format.integer(chars)) caracteres)…")
                        .font(.caption)
                }
            }
            Button(copied ? "JSON copiado" : "Copiar JSON do período", systemImage: copied ? "checkmark" : "doc.on.doc") {
                Task {
                    guard let export = try? await model.buildCoachExport() else { return }
                    Pasteboard.copy(CoachPrompt.userMessage(exportJSON: export.jsonString()))
                    copied = true
                    try? await Task.sleep(for: .seconds(2))
                    copied = false
                }
            }
            .help("Copia os dados do período para colar em qualquer chat, sem usar a API.")
        }
    }
}

struct CoachReportRow: View {
    let report: CoachReport

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(report.periodLabel).font(.headline)
            Text(report.createdAt, format: .dateTime.day().month().hour().minute())
                .font(.caption).foregroundStyle(.secondary)
            Text("\(Format.integer(report.export.results.hands)) mãos · US$ \(String(format: "%.3f", report.costUSD))")
                .font(.caption2).foregroundStyle(.secondary)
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
        let advice = report.advice
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(report.periodLabel).font(.title2.bold())
                    Text(advice.summary)
                    Label(advice.sampleWarning, systemImage: "chart.bar.doc.horizontal")
                        .font(.callout).foregroundStyle(.secondary)
                    Label(advice.resultVsLuck, systemImage: "dice").font(.callout).foregroundStyle(.secondary)
                }

                section("Leaks") {
                    ForEach(advice.leaks.sorted { $0.priority < $1.priority }) { leak in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("P\(leak.priority)")
                                    .font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(leak.priority == 1 ? Color.red : leak.priority == 2 ? Color.orange : Color.yellow,
                                                in: Capsule())
                                    .foregroundStyle(.white)
                                Text(leak.title).font(.headline)
                            }
                            Text(leak.evidence).font(.callout).foregroundStyle(.secondary)
                            Text(leak.fix)
                            handLinks(leak.handIDs)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    }
                }

                if !advice.strengths.isEmpty {
                    section("Pontos fortes") {
                        ForEach(advice.strengths, id: \.self) { Label($0, systemImage: "checkmark.circle").foregroundStyle(.green) }
                    }
                }

                if !advice.handNotes.isEmpty {
                    section("Mãos comentadas") {
                        ForEach(advice.handNotes) { note in
                            HStack(alignment: .top) {
                                Button(note.handID) { openHand(note.handID) }.linkButtonStyle()
                                Text(Self.verdictLabel(note.verdict))
                                    .font(.caption.bold())
                                    .foregroundStyle(Self.verdictColor(note.verdict))
                                    .frame(width: 70, alignment: .leading)
                                Text(note.note)
                            }
                        }
                    }
                }

                section("Plano para a próxima sessão") {
                    ForEach(Array(advice.nextSessionPlan.enumerated()), id: \.offset) { index, item in
                        Text("\(index + 1). \(item)")
                    }
                }
            }
            .padding(20)
            .textSelection(.enabled)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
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
        case "good": "Boa"
        case "mistake": "Erro"
        case "cooler": "Cooler"
        case "variance": "Variância"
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
