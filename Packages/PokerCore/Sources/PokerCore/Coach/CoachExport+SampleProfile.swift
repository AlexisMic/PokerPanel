import Foundation

extension CoachExport {
    /// Tipo e nível do Hero **no recorte analisado** (sessão ou período), calculados a partir do próprio export.
    /// Funciona também com relatórios antigos, já que só usa `stats` e `results`.
    public struct SampleProfile: Hashable, Sendable {
        public let type: TypeAssessment
        public let level: PlayerExperience
        public let hands: Int
        public let redFlags: Int
    }

    /// Mesmo mínimo da análise de sessão: abaixo disso o retrato não diz nada.
    public static let minimumHandsForSampleProfile = SessionCoachPolicy.minimumHands
    /// Oportunidades mínimas para um red flag contar no retrato (o Perfil usa 300).
    public static let sampleRedFlagMinimum = 30

    public var sampleProfile: SampleProfile? {
        let hands = results.hands
        guard hands >= Self.minimumHandsForSampleProfile else { return nil }
        func line(_ stat: Stat) -> StatLine? { stats.first { $0.id == stat.id } }
        let vpip = line(.vpip)?.value.map { $0 / 100 }
        let pfr = line(.pfr)?.value.map { $0 / 100 }
        let af = line(.aggressionFactor).flatMap { $0.sample >= 100 ? $0.value : nil }
        let type = PlayerClassifier.type(hands: hands, vpip: vpip, pfr: pfr, aggressionFactor: af,
                                         minimumHands: Self.minimumHandsForSampleProfile)
        let redFlags = stats.filter {
            $0.id != Stat.bbPer100.id && $0.verdict == "red_flag" && $0.sample >= Self.sampleRedFlagMinimum
        }.count
        let cuts = line(.bbPer100)?.targetRange ?? PlayerClassifier.standardWinRateCuts
        let level = (results.evBBPer100 ?? results.bbPer100).map {
            PlayerClassifier.sampleLevel(evBBPer100: $0, redFlags: redFlags, cuts: cuts)
        } ?? .unknown
        return SampleProfile(type: type, level: level, hands: hands, redFlags: redFlags)
    }
}
