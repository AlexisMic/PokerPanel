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

    /// Fallback enquanto os assets `player_*` do PkrCoach não estão no catálogo.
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
        .accessibilityLabel(Text("\(type.name), \(experience.name)"))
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
                Text("\(type.type.name) · \(experience.level.name)")
                    .font(.largeTitle.bold())
                Text("Últimas \(Format.integer(type.hands)) mãos")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let runnerUp = type.runnerUp, type.type != .unknown {
                    Label {
                        Text("Confiança \(confidenceLabel), puxando para \(runnerUp.name)")
                    } icon: {
                        Image(systemName: "scope")
                    }
                    .font(.callout)
                }
                Text(verbatim: type.type.summary).font(.callout)
                Text(verbatim: experience.level.summary).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var confidenceLabel: String {
        switch type.confidence {
        case 0.4...: String(localized: "alta")
        case 0.15...: String(localized: "média")
        default: String(localized: "baixa")
        }
    }
}

private struct ProfileComparison: View {
    let profile: PlayerProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Atual × histórico").font(.title3.bold())
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                GridRow {
                    Text("")
                    Text("Últimas \(Format.integer(profile.recentType.hands))").font(.caption.bold())
                    Text("Histórico (\(Format.integer(profile.lifetimeType.hands)))").font(.caption.bold())
                }
                Divider().gridCellColumns(3)
                row("Tipo", profile.recentType.type.name, profile.lifetimeType.type.name)
                row("Nível", "\(profile.recentExperience.level.icon) \(profile.recentExperience.level.name)",
                    "\(profile.lifetimeExperience.level.icon) \(profile.lifetimeExperience.level.name)")
                row("VPIP", Format.percent(profile.recentType.vpip), Format.percent(profile.lifetimeType.vpip))
                row("PFR", Format.percent(profile.recentType.pfr), Format.percent(profile.lifetimeType.pfr))
                row("AF", af(profile.recentType.aggressionFactor), af(profile.lifetimeType.aggressionFactor))
                row("EV bb/100", ev(profile.recentExperience), ev(profile.lifetimeExperience))
            }
            Text("O tipo e o nível vêm das últimas \(Format.integer(PlayerProfile.recentWindow)) mãos. O intervalo do EV é de 95%: com poucas mãos ele é largo.")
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
                Text("Para chegar a \(next.icon) \(next.name)").font(.title3.bold())
            } else {
                Text("Próximo nível").font(.title3.bold())
            }
            if experience.toNextLevel.isEmpty {
                Text(experience.level == .shark ? "Você está no nível mais alto. Mantenha a amostra crescendo." : "Nada pendente.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(experience.toNextLevel, id: \.self) { requirement in
                    Label {
                        Text(verbatim: requirement.text)
                    } icon: {
                        Image(systemName: "arrow.up.circle").foregroundStyle(.tint)
                    }
                }
            }
            if !experience.redFlags.isEmpty {
                Text("Red flags: \(experience.redFlags.map(\.name).joined(separator: ", "))")
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            if let prototype = PlayerClassifier.prototypes.first(where: { $0.type == type.type }) {
                Text("Referência de \(type.type.name): VPIP \(Format.percent(prototype.vpip)), PFR \(Format.percent(prototype.pfr)), AF \(prototype.af.formatted(.number.precision(.fractionLength(1))))")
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
            Text("Sugestões principais").font(.title3.bold())
            if let latest = suggestions.latest {
                Text("Da análise de \(latest.createdAt, format: .dateTime.day().month().year()) (\(latest.periodLabel))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(suggestions.topLeaks) { leak in
                    LeakCard(leak: leak, note: nil)
                }
                if !suggestions.plan.isEmpty {
                    Text("Plano para a próxima sessão").font(.headline)
                    ForEach(Array(suggestions.plan.enumerated()), id: \.offset) { index, item in
                        Text(verbatim: "\(index + 1). \(item)")
                    }
                }
                if !suggestions.recurring.isEmpty {
                    Text("Leaks que se repetem").font(.headline).padding(.top, 6)
                    ForEach(suggestions.recurring) { item in
                        LeakCard(leak: item.leak, note: "Em \(item.occurrences) das últimas \(CoachSuggestions.window) análises")
                    }
                }
            } else {
                Text("Ainda não há análises do coach. Gere a primeira na aba Coach.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct LeakCard: View {
    let leak: CoachAdvice.Leak
    let note: LocalizedStringKey?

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
            Text(verbatim: leak.fix)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct EvolutionChart: View {
    let months: [ProfileData.Month]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Evolução mensal").font(.title3.bold())
            Text("Barra = EV bb/100 do mês; cor = tipo do mês (cinza com menos de \(Format.integer(PlayerClassifier.minimumHandsForType)) mãos).")
                .font(.caption)
                .foregroundStyle(.secondary)
            Chart(months) { month in
                BarMark(x: .value("Mês", date(month)), y: .value("EV bb/100", month.evBBPer100 ?? 0))
                    .foregroundStyle(month.type.color.gradient)
            }
            .chartXAxis { AxisMarks(values: .stride(by: .month, count: max(1, months.count / 8))) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits)) } }
            .frame(height: 200)
            HStack(spacing: 12) {
                ForEach(PlayerType.allCases) { type in
                    Label {
                        Text(verbatim: type.name)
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
