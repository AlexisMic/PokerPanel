import Charts
import PokerCore
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Aba Perfil: tipo e nível do Hero (últimas 10 mil mãos, com o histórico ao lado), o que falta para subir,
/// as sugestões principais do coach e a evolução mensal. Não segue o filtro de período.
struct ProfileView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            if let data = model.profileData {
                VStack(alignment: .leading, spacing: 24) {
                    ProfileHeader(type: data.profile.recentType, experience: data.profile.recentExperience)
                    ProfileComparison(profile: data.profile)
                    NextLevelSection(type: data.profile.recentType, experience: data.profile.recentExperience)
                    SuggestionsSection(suggestions: model.coachSuggestions)
                    if data.months.count > 1 {
                        EvolutionChart(months: data.months)
                    }
                }
                .padding(20)
                .frame(maxWidth: 900, alignment: .leading)
            } else {
                ProgressView().padding(40)
            }
        }
    }
}

// MARK: Identidade visual dos tipos (do PkrCoach)

extension PlayerType {
    var color: Color {
        switch self {
        case .nit: .green
        case .TAG: .yellow
        case .LAG: .orange
        case .callingStation: .blue
        case .maniac: .red
        case .unknown: .gray
        }
    }

    /// Fallback se um asset `player_*` faltar no catálogo.
    var symbol: String {
        switch self {
        case .nit: "tortoise.fill"
        case .TAG: "scope"
        case .LAG: "flame.fill"
        case .callingStation: "phone.fill"
        case .maniac: "bolt.fill"
        case .unknown: "questionmark"
        }
    }

    var assetName: String {
        switch self {
        case .nit: "player_nit"
        case .TAG: "player_tag"
        case .LAG: "player_lag"
        case .callingStation: "player_calling_station"
        case .maniac: "player_maniac"
        case .unknown: "player_unknown"
        }
    }

    var hasAsset: Bool {
        #if os(macOS)
        NSImage(named: assetName) != nil
        #else
        UIImage(named: assetName) != nil
        #endif
    }
}

/// Avatar no estilo do `PlayerView` do PkrCoach: borda na cor do tipo e emoji do nível.
struct PlayerAvatar: View {
    let type: PlayerType
    let experience: PlayerExperience
    var size: CGFloat = 96

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if type.hasAsset {
                    Image(type.assetName).resizable().scaledToFill()
                } else {
                    Image(systemName: type.symbol)
                        .font(.system(size: size * 0.4, weight: .semibold))
                        .foregroundStyle(type.color)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(type.color.opacity(0.15))
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(type.color, lineWidth: 4))

            Text(experience.icon)
                .font(.system(size: size * 0.28))
                .padding(4)
                .background(.background, in: Circle())
                .overlay(Circle().strokeBorder(.quaternary))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(type.localizedName), \(experience.localizedName)"))
    }
}

// MARK: Seções

private struct ProfileHeader: View {
    let type: TypeAssessment
    let experience: ExperienceAssessment

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            PlayerAvatar(type: type.type, experience: experience.level)
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: "\(type.type.localizedName) · \(experience.level.localizedName)")
                    .font(.largeTitle.bold())
                Text("Last \(Format.integer(type.hands)) hands")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let runnerUp = type.runnerUp, type.type != .unknown {
                    Label {
                        Text("\(confidenceLabel) confidence, leaning toward \(runnerUp.localizedName)")
                    } icon: {
                        Image(systemName: "scope")
                    }
                    .font(.callout)
                }
                Text(verbatim: type.type.localizedSummary).font(.callout)
                Text(verbatim: experience.level.localizedSummary).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var confidenceLabel: String {
        switch type.confidence {
        case 0.4...: String(localized: "High", comment: "Profile: classification confidence")
        case 0.15...: String(localized: "Medium", comment: "Profile: classification confidence")
        default: String(localized: "Low", comment: "Profile: classification confidence")
        }
    }
}

private struct ProfileComparison: View {
    let profile: PlayerProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Current vs. lifetime").font(.title3.bold())
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                GridRow {
                    Text(verbatim: "")
                    Text("Last \(Format.integer(profile.recentType.hands))").font(.caption.bold())
                    Text("Lifetime (\(Format.integer(profile.lifetimeType.hands)))").font(.caption.bold())
                }
                Divider().gridCellColumns(3)
                row("Type", profile.recentType.type.localizedName, profile.lifetimeType.type.localizedName)
                row("Level", "\(profile.recentExperience.level.icon) \(profile.recentExperience.level.localizedName)",
                    "\(profile.lifetimeExperience.level.icon) \(profile.lifetimeExperience.level.localizedName)")
                row("VPIP", Format.percent(profile.recentType.vpip), Format.percent(profile.lifetimeType.vpip))
                row("PFR", Format.percent(profile.recentType.pfr), Format.percent(profile.lifetimeType.pfr))
                row("AF", af(profile.recentType.aggressionFactor), af(profile.lifetimeType.aggressionFactor))
                row("EV bb/100", ev(profile.recentExperience), ev(profile.lifetimeExperience))
            }
            Text("Type and level come from the last \(Format.integer(PlayerProfile.recentWindow)) hands. The EV range is a 95 percent confidence interval, so it is wide with few hands.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func row(_ title: LocalizedStringKey, _ recent: String, _ lifetime: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(verbatim: recent).monospacedDigit()
            Text(verbatim: lifetime).monospacedDigit()
        }
    }

    private func af(_ value: Double?) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "—"
    }

    private func ev(_ assessment: ExperienceAssessment) -> String {
        guard let value = assessment.evBBPer100 else { return "—" }
        let main = Format.signed(value, digits: 1)
        guard let interval = assessment.evInterval else { return main }
        return "\(main)  [\(Format.signed(interval.lowerBound, digits: 1)); \(Format.signed(interval.upperBound, digits: 1))]"
    }
}

private struct NextLevelSection: View {
    let type: TypeAssessment
    let experience: ExperienceAssessment

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let next = experience.level.next {
                Text("To reach \(next.icon) \(next.localizedName)").font(.title3.bold())
            } else {
                Text("Next level").font(.title3.bold())
            }
            if experience.toNextLevel.isEmpty {
                Group {
                    if experience.level == .shark {
                        Text("You are at the top level. Keep the sample growing.")
                    } else {
                        Text("Nothing pending.")
                    }
                }
                .foregroundStyle(.secondary)
            } else {
                ForEach(experience.toNextLevel, id: \.self) { requirement in
                    Label {
                        Text(verbatim: requirement.localizedText)
                    } icon: {
                        Image(systemName: "arrow.up.circle").foregroundStyle(.tint)
                    }
                }
            }
            if !experience.redFlags.isEmpty {
                Text("Red flags: \(experience.redFlags.map(\.name).formatted(.list(type: .and)))")
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            if let prototype = PlayerClassifier.prototypes.first(where: { $0.type == type.type }) {
                Text("\(type.type.localizedName) reference: VPIP \(Format.percent(prototype.vpip)), PFR \(Format.percent(prototype.pfr)), AF \(prototype.af.formatted(.number.precision(.fractionLength(1))))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct SuggestionsSection: View {
    let suggestions: CoachSuggestions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Top suggestions").font(.title3.bold())
            if let latest = suggestions.latest {
                Text("From the analysis of \(latest.createdAt, format: .dateTime.day().month().year()) (\(latest.periodLabel))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if (suggestions.topLeaks + suggestions.recurring.map(\.item)).contains(where: { $0.progress != nil }) {
                    Text("Progress compares the stat at the time of the analysis with your last \(Format.integer(PlayerProfile.recentWindow)) hands.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(suggestions.topLeaks) { item in
                    LeakCard(item: item, note: nil)
                }
                if !suggestions.plan.isEmpty {
                    Text("Plan for the next session").font(.headline)
                    ForEach(Array(suggestions.plan.enumerated()), id: \.offset) { index, item in
                        Text(verbatim: "\(index + 1). \(item)")
                    }
                }
                if !suggestions.recurring.isEmpty {
                    Text("Recurring leaks").font(.headline).padding(.top, 6)
                    ForEach(suggestions.recurring) { item in
                        LeakCard(item: item.item, note: "In \(item.occurrences) of the last \(CoachSuggestions.window) analyses")
                    }
                }
            } else {
                Text("No coach analyses yet. Generate the first one in the Coach tab.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct LeakCard: View {
    let item: CoachSuggestions.Item
    let note: LocalizedStringKey?
    private var leak: CoachAdvice.Leak { item.leak }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: "P\(leak.priority)")
                    .font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(leak.priority == 1 ? Color.red : leak.priority == 2 ? Color.orange : Color.yellow, in: Capsule())
                    .foregroundStyle(.white)
                Text(verbatim: leak.title).font(.headline)
            }
            if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
            if let progress = item.progress {
                ProgressLine(progress: progress)
            }
            Text(verbatim: leak.fix)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// "Fold to 3bet: 72,0% → 70,0%  [Melhorando]".
private struct ProgressLine: View {
    let progress: LeakProgress

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: "\(progress.key.metricName): \(progress.key.formatted(progress.then)) → \(progress.key.formatted(progress.now))")
                .font(.callout.monospacedDigit())
            Label(progress.trend.localizedName, systemImage: symbol)
                .font(.caption.bold())
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(color.opacity(0.18), in: Capsule())
                .foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch progress.trend {
        case .resolved, .improved: .green
        case .unchanged: .secondary
        case .worsened: .red
        }
    }

    private var symbol: String {
        switch progress.trend {
        case .resolved: "checkmark.circle.fill"
        case .improved: "chart.line.uptrend.xyaxis"
        case .unchanged: "equal"
        case .worsened: "chart.line.downtrend.xyaxis"
        }
    }
}

private struct EvolutionChart: View {
    let months: [ProfileData.Month]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Monthly evolution").font(.title3.bold())
            Text("Bar = EV bb/100 for the month; color = type for the month (gray below \(Format.integer(PlayerClassifier.minimumHandsForType)) hands).")
                .font(.caption)
                .foregroundStyle(.secondary)
            Chart(months) { month in
                BarMark(x: .value("Month", date(month)), y: .value("EV bb/100", month.evBBPer100 ?? 0))
                    .foregroundStyle(month.type.color.gradient)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .month, count: max(1, months.count / 8))) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits)) } }
            .frame(height: 200)
            HStack(spacing: 12) {
                ForEach(PlayerType.allCases) { type in
                    Label {
                        Text(verbatim: type.localizedName)
                    } icon: {
                        Circle().fill(type.color).frame(width: 8, height: 8)
                    }
                    .font(.caption)
                }
            }
        }
    }

    private func date(_ month: ProfileData.Month) -> Date {
        guard case let .month(year, value) = month.period else { return .distantPast }
        return Calendar.current.date(from: DateComponents(year: year, month: value)) ?? .distantPast
    }
}
