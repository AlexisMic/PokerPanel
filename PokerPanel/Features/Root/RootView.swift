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
    @State private var tab: SidebarItem = .dashboard
    @State private var isDropTargeted = false

    var body: some View {
        @Bindable var model = model
        navigation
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
            #if os(iOS)
            .sheet(isPresented: $model.isShowingSettings) {
                NavigationStack {
                    SettingsView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("OK") { model.isShowingSettings = false }
                            }
                        }
                }
            }
            #endif
            .alert("Erro", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
            .macFrame(minWidth: 860, minHeight: 560)
    }

    /// macOS: sidebar + detail. iOS: `TabView` adaptável (tab bar no iPhone, sidebar no iPad),
    /// cada aba com a própria pilha de navegação para o replayer e os relatórios do coach.
    @ViewBuilder
    private var navigation: some View {
        #if os(macOS)
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $selection) { item in
                Label(item.title, systemImage: item.systemImage)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(Format.integer(model.totalHands)) mãos no banco")
                    if model.autoImportFolder != nil, let status = model.autoImportStatus {
                        Label(status, systemImage: "eye")
                            .lineLimit(2)
                            .help("Importação automática ligada. Configure em Ajustes.")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
        } detail: {
            section(selection ?? .dashboard)
                .navigationTitle(selection?.title ?? "PokerPanel")
                .navigationSubtitle(model.period.title)
        }
        .toolbar { mainToolbar }
        #else
        TabView(selection: $tab) {
            ForEach(SidebarItem.allCases) { item in
                Tab(item.title, systemImage: item.systemImage, value: item) {
                    NavigationStack {
                        section(item)
                            .navigationTitle(item.title)
                            .toolbar { mainToolbar }
                    }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        #endif
    }

    @ViewBuilder
    private func section(_ item: SidebarItem) -> some View {
        if model.totalHands == 0 && !model.isImporting {
            EmptyLibraryView()
        } else {
            switch item {
            case .dashboard: DashboardView()
            case .positions: PositionsView()
            case .hands: HandsView()
            case .sessions: SessionsView()
            case .coach: CoachView()
            }
        }
    }

    @ToolbarContentBuilder
    private var mainToolbar: some ToolbarContent {
        ToolbarItem {
            PeriodPicker()
        }
        ToolbarItem {
            Button("Importar", systemImage: "square.and.arrow.down") { model.isPickingFiles = true }
                .disabled(model.isImporting)
                .help("Importar arquivos .txt ou uma pasta do PokerCraft")
        }
        #if os(iOS)
        ToolbarItem {
            Button("Ajustes", systemImage: "gearshape") { model.isShowingSettings = true }
        }
        #endif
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
        #if os(macOS)
        .frame(minWidth: 160)
        #endif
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
            #if os(macOS)
            Text("Arraste os .txt do PokerCraft ou a pasta de históricos para esta janela.")
            #else
            Text("Importe os .txt do PokerCraft ou a pasta de históricos pelo app Arquivos. Com o iCloud ligado, as mãos do Mac aparecem aqui sozinhas.")
            #endif
        } actions: {
            Button("Importar…") { model.isPickingFiles = true }
                .buttonStyle(.borderedProminent)
        }
    }
}
