import PokerCore
import SwiftUI
import UniformTypeIdentifiers

enum SidebarItem: String, CaseIterable, Identifiable {
    case dashboard, profile, positions, hands, sessions, coach
    var id: Self { self }

    var title: String {
        switch self {
        case .dashboard: String(localized: "Dashboard")
        case .profile: String(localized: "Profile")
        case .positions: String(localized: "By position")
        case .hands: String(localized: "Hands")
        case .sessions: String(localized: "Sessions")
        case .coach: String(localized: "Coach")
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: "gauge.with.dots.needle.33percent"
        case .profile: "person.crop.circle"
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
                        Text("Updating stats for \(Format.integer(count)) hands…")
                        Text("This happens once when a stat definition changes.").font(.caption).foregroundStyle(.secondary)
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
            .sheet(item: $model.pendingConsent) { request in
                CoachConsentView(acceptTitle: "Allow and Analyze", preview: request.export,
                                 onAccept: { Task { await model.acceptCoachConsent() } },
                                 onDecline: { model.declineCoachConsent() })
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
            .alert("Error", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: model.errorMessage ?? "")
            }
            // Mínimo do Mac: sidebar (170) + lista de mãos (560) + replayer (420) cabem sem cortar nada.
            .macFrame(minWidth: 1160, minHeight: 700)
    }

    /// macOS: sidebar + detail. iOS: `TabView` adaptável (tab bar no iPhone, sidebar no iPad),
    /// cada aba com a própria pilha de navegação para o replayer, a tela da sessão e os relatórios do coach.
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
                    if model.hasLoadedLibrary {
                        Text("Hands in library: \(Format.integer(model.totalHands))")
                    } else {
                        Text("Loading library…")
                    }
                    if model.autoImportFolder != nil, let status = model.autoImportStatus {
                        Label(status, systemImage: "eye")
                            .lineLimit(2)
                            .help("Auto-import is on. Configure it in Settings.")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
        } detail: {
            // Pilha por seção (o `.id` zera ao trocar de item na barra lateral): a tela da sessão empilha aqui.
            NavigationStack {
                section(selection ?? .dashboard)
                    .navigationTitle(selection?.title ?? "PokerPanel")
                    .navigationSubtitle(model.scopeTitle)
                    .navigationDestination(for: SessionLink.self) { SessionDetailView(initial: $0.session) }
            }
            .id(selection)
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
                            .navigationDestination(for: SessionLink.self) { SessionDetailView(initial: $0.session) }
                    }
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        #endif
    }

    @ViewBuilder
    private func section(_ item: SidebarItem) -> some View {
        if !model.hasLoadedLibrary {
            LoadingLibraryView()
        } else if model.totalHands == 0 && !model.isImporting {
            EmptyLibraryView()
        } else {
            switch item {
            case .dashboard: DashboardView()
            case .profile: ProfileView()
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
        if model.stakes.count > 1 {
            ToolbarItem {
                StakePicker()
            }
        }
        ToolbarItem {
            Button("Import", systemImage: "square.and.arrow.down") { model.isPickingFiles = true }
                .disabled(model.isImporting)
                .help("Import .txt files or a PokerCraft folder")
        }
        #if os(iOS)
        ToolbarItem {
            Button("Settings", systemImage: "gearshape") { model.isShowingSettings = true }
        }
        #endif
    }
}

/// Filtro de limite, ao lado do período. Só aparece com mais de um limite na biblioteca.
struct StakePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Menu {
            Picker("Stakes", selection: $model.stakeFilter) {
                Text("All stakes").tag(Stake?.none)
                ForEach(model.stakes, id: \.self) { Text(verbatim: $0.name).tag(Stake?.some($0)) }
            }
            .pickerStyle(.inline)
        } label: {
            Label {
                if let stake = model.stakeFilter { Text(verbatim: stake.name) } else { Text("All stakes") }
            } icon: {
                Image(systemName: "dollarsign.circle")
            }
            .labelStyle(.titleAndIcon)
        }
        .help("Stakes for stats, hands, sessions and the coach. The profile always uses all of them.")
    }
}

struct PeriodPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        // Menu em vez de Picker: o Picker não aceita um botão ("Custom…") entre as opções.
        Menu {
            Picker("Period", selection: $model.period) {
                ForEach(ReportPeriod.presets) { Text($0.title).tag($0) }
                if case .custom = model.period {
                    Text(model.period.title).tag(model.period)
                }
            }
            .pickerStyle(.inline)
            Button("Custom…", systemImage: "calendar.badge.clock") { model.isPickingCustomPeriod = true }
            if !model.months.isEmpty {
                Menu("Months") {
                    Picker("Month", selection: $model.period) {
                        ForEach(model.months) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                }
            }
        } label: {
            Label(model.periodTitle, systemImage: "calendar")
                .labelStyle(.titleAndIcon)
        }
        .help("Period for stats, hands, sessions and the coach")
        .sheet(isPresented: $model.isPickingCustomPeriod) {
            CustomPeriodSheet()
        }
    }
}

/// Escolha de início e fim (dias inteiros, no fuso do app).
struct CustomPeriodSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var start = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
    @State private var end = Date.now

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Start", selection: $start, in: ...end, displayedComponents: .date)
                DatePicker("End", selection: $end, in: start...max(start, Date.now), displayedComponents: .date)
                Text(preview.title).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .navigationTitle("Custom period")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        model.period = preview
                        dismiss()
                    }
                }
            }
        }
        .macFrame(minWidth: 360, minHeight: 240)
        .onAppear {
            if case let .custom(from, to) = model.lastCustomPeriod {
                // Nunca além de hoje (o último intervalo pode ter sido escolhido antes de uma correção).
                end = min(to.date(), .now)
                start = min(from.date(), end)
            }
        }
    }

    private var preview: ReportPeriod {
        .custom(from: CalendarDay(start), to: CalendarDay(end))
    }
}

struct ImportCommand: View {
    let model: AppModel

    var body: some View {
        Button("Import Hands…") { model.isPickingFiles = true }
            .keyboardShortcut("i", modifiers: .command)
            .disabled(model.isImporting)
    }
}

/// Primeira leitura do banco (e migrações do `start()`), antes de saber se há mãos.
struct LoadingLibraryView: View {
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Loading hands…")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct EmptyLibraryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView {
            Label("No hands imported", systemImage: "tray.and.arrow.down")
        } description: {
            #if os(macOS)
            Text("Drag PokerCraft .txt files or your hand history folder into this window.")
            #else
            Text("Import PokerCraft .txt files or your hand history folder from the Files app. With iCloud on, hands from your Mac show up here automatically.")
            #endif
        } actions: {
            Button("Import…") { model.isPickingFiles = true }
                .buttonStyle(.borderedProminent)
        }
    }
}
