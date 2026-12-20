import PokerCore
import SwiftUI
import UniformTypeIdentifiers

enum SidebarItem: String, CaseIterable, Identifiable {
    case dashboard, positions, hands, sessions, coach
    var id: Self { self }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .positions: "Por posição"
        case .hands: "Mãos"
        case .sessions: "Sessões"
        case .coach: "Coach"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: "gauge.with.dots.needle.33percent"
        case .positions: "circle.grid.3x3"
        case .hands: "suit.spade"
        case .sessions: "list.bullet.rectangle"
        case .coach: "sparkles"
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: SidebarItem? = .dashboard
    @State private var isDropTargeted = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $selection) { item in
                Label(item.title, systemImage: item.systemImage)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
            .safeAreaInset(edge: .bottom) {
                Text("\(Format.integer(model.totalHands)) mãos no banco")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding()
            }
        } detail: {
            Group {
                if model.totalHands == 0 && !model.isImporting {
                    EmptyLibraryView()
                } else {
                    switch selection ?? .dashboard {
                    case .dashboard: DashboardView()
                    case .positions: PositionsView()
                    case .hands: HandsView()
                    case .sessions: SessionsView()
                    case .coach: CoachView()
                    }
                }
            }
            .navigationTitle(selection?.title ?? "PokerPanel")
            .navigationSubtitle(model.period.title)
        }
        .toolbar {
            ToolbarItem {
                PeriodPicker()
            }
            ToolbarItem {
                Button("Importar", systemImage: "square.and.arrow.down") { model.isPickingFiles = true }
                    .disabled(model.isImporting)
                    .help("Importar arquivos .txt ou uma pasta do PokerCraft")
            }
        }
        .fileImporter(
            isPresented: $model.isPickingFiles,
            allowedContentTypes: [.plainText, .folder],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case let .success(urls): Task { await model.importFiles(urls) }
            case let .failure(error): model.errorMessage = error.localizedDescription
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            Task { await model.importFiles(urls) }
            return !urls.isEmpty
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.tint, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            if let count = model.recalculating {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("Atualizando estatísticas de \(Format.integer(count)) mãos…")
                    Text("Acontece uma vez quando uma definição de stat muda.").font(.caption).foregroundStyle(.secondary)
                }
                .padding(24)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .overlay(alignment: .bottom) {
            if let progress = model.importProgress {
                ImportProgressView(progress: progress)
                    .padding()
            }
        }
        .sheet(isPresented: Binding(get: { model.lastReport != nil }, set: { if !$0 { model.lastReport = nil } })) {
            if let report = model.lastReport {
                ImportReportView(report: report)
            }
        }
        .alert("Erro", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .frame(minWidth: 860, minHeight: 560)
    }
}

struct PeriodPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Picker("Período", selection: $model.period) {
            ForEach(ReportPeriod.presets) { Text($0.title).tag($0) }
            if !model.months.isEmpty {
                Divider()
                ForEach(model.months) { Text($0.title).tag($0) }
            }
        }
        .pickerStyle(.menu)
        .frame(minWidth: 160)
    }
}

struct ImportCommand: View {
    let model: AppModel

    var body: some View {
        Button("Importar mãos…") { model.isPickingFiles = true }
            .keyboardShortcut("i", modifiers: .command)
            .disabled(model.isImporting)
    }
}

struct EmptyLibraryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView {
            Label("Nenhuma mão importada", systemImage: "tray.and.arrow.down")
        } description: {
            Text("Arraste os .txt do PokerCraft ou a pasta de históricos para esta janela.")
        } actions: {
            Button("Importar…") { model.isPickingFiles = true }
                .buttonStyle(.borderedProminent)
        }
    }
}
