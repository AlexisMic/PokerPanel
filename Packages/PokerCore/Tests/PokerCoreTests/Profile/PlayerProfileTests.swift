import Foundation
import Testing
@testable import PokerCore

@Suite("Perfil do jogador")
struct PlayerProfileTests {
    /// Contadores sintéticos: VPIP/PFR em fração, AF bruto, EV em bb/100.
    static func counts(hands: Int, vpip: Double, pfr: Double, af: Double = 2.8, evPer100: Double = 0,
                       extra: [String: Int] = [:]) -> StatCounts {
        var c: [String: Int] = [
            "hands": hands,
            "vpip": Int((Double(hands) * vpip).rounded()),
            "pfr": Int((Double(hands) * pfr).rounded()),
            "af_call": 1_000,
            "af_betraise": Int((1_000 * af).rounded()),
        ]
        c.merge(extra) { _, new in new }
        return StatCounts(counts: c, sums: ["ev_net_bb": evPer100 * Double(hands) / 100, "net_bb": evPer100 * Double(hands) / 100])
    }

    @Test(arguments: [
        (0.13, 0.10, 2.5, PlayerType.nit),
        (0.23, 0.19, 2.9, .TAG),
        (0.33, 0.27, 3.3, .LAG),
        (0.40, 0.09, 1.1, .callingStation),
        (0.58, 0.42, 4.5, .maniac),
    ])
    func prototypesClassifyAsThemselves(vpip: Double, pfr: Double, af: Double, expected: PlayerType) {
        let result = PlayerClassifier.type(for: Self.counts(hands: 5_000, vpip: vpip, pfr: pfr, af: af))
        #expect(result.type == expected)
        #expect(result.confidence > 0.3)
    }

    @Test func passiveTightPlayerLandsSomewhereWithLowConfidence() {
        // VPIP 24 / PFR 12: o buraco das regras por faixa. Com centroides cai no mais próximo.
        let result = PlayerClassifier.type(for: Self.counts(hands: 5_000, vpip: 0.24, pfr: 0.12, af: 2.0))
        #expect(result.type != .unknown)
        #expect(result.runnerUp != nil)
        #expect(result.confidence < 0.5)
    }

    @Test func smallSampleIsUnknown() {
        #expect(PlayerClassifier.type(for: Self.counts(hands: 999, vpip: 0.22, pfr: 0.18)).type == .unknown)
        #expect(PlayerClassifier.experience(for: Self.counts(hands: 1_999, vpip: 0.22, pfr: 0.18)).level == .unknown)
    }

    @Test func experienceLadder() {
        func level(_ hands: Int, ev: Double, extra: [String: Int] = [:]) -> PlayerExperience {
            PlayerClassifier.experience(for: Self.counts(hands: hands, vpip: 0.24, pfr: 0.20, evPer100: ev, extra: extra)).level
        }
        #expect(level(5_000, ev: -20) == .whale)
        #expect(level(5_000, ev: -8) == .fish)
        #expect(level(5_000, ev: 1) == .normal)
        #expect(level(5_000, ev: 6) == .normal) // winrate de reg, mas amostra pequena
        #expect(level(12_000, ev: 6) == .reg)
        #expect(level(20_000, ev: 9) == .reg) // 9 ± 12,5: ainda sem confiança
        #expect(level(60_000, ev: 9) == .shark) // 9 ± 7,2
    }

    @Test func redFlagsPullTheLevelDown() {
        // fold to 3bet 80% (red acima de 70%) e WTSD 40% (red acima de 33%), com amostra.
        let flags = ["vs_3bet_opp": 500, "vs_3bet_fold": 400, "saw_flop": 2_000, "wtsd": 800, "wsd": 420]
        let assessment = PlayerClassifier.experience(for: Self.counts(hands: 12_000, vpip: 0.24, pfr: 0.20, evPer100: 6, extra: flags))
        #expect(Set(assessment.redFlags.map(\.id)) == [Stat.foldToThreeBet.id, Stat.wtsd.id])
        // Dois red flags: winrate de reg, mas fica em mediano até tirar um deles.
        #expect(assessment.level == .normal)
        #expect(assessment.toNextLevel == [.fixRedFlags(assessment.redFlags, count: 1)])
        #expect(assessment.toNextLevel[0].text.hasPrefix("Tirar 1 dos red flags"))

        // Três red flags derrubam para peixe mesmo ganhando.
        let three = flags.merging(["steal_opp": 1_000, "steal": 200]) { _, new in new }
        #expect(PlayerClassifier.experience(for: Self.counts(hands: 12_000, vpip: 0.24, pfr: 0.20, evPer100: 6, extra: three)).level == .fish)

        // Sem amostra mínima o red flag não conta.
        let thin = ["vs_3bet_opp": 50, "vs_3bet_fold": 45]
        #expect(PlayerClassifier.redFlags(in: Self.counts(hands: 12_000, vpip: 0.24, pfr: 0.20, extra: thin)).isEmpty)
    }

    @Test func nextLevelRequirements() {
        let reg = PlayerClassifier.experience(for: Self.counts(hands: 12_000, vpip: 0.24, pfr: 0.20, evPer100: 5))
        #expect(reg.level == .reg)
        #expect(reg.toNextLevel == [.moreHands(atLeast: 20_000), .evBBPer100(atLeast: 8), .confidentWinner])
        let top = PlayerClassifier.experience(for: Self.counts(hands: 60_000, vpip: 0.24, pfr: 0.20, evPer100: 10))
        #expect(top.level == .shark && top.toNextLevel.isEmpty)
    }

    @Test func measuredStdDevNarrowsTheInterval() throws {
        let counts = Self.counts(hands: 20_000, vpip: 0.24, pfr: 0.20, evPer100: 9)
        #expect(PlayerClassifier.experience(for: counts).level == .reg)
        let narrow = PlayerClassifier.experience(for: counts, stdDevPer100: 50)
        #expect(narrow.level == .shark)
        #expect(try #require(narrow.evInterval).lowerBound > 0)

        let std = try #require(PlayerProfile.stdDevPer100(perHandBB: [1, -1, 1, -1]))
        #expect(abs(std - 11.547) < 0.01)
    }

    @Test func profileOnTheSessionFixtures() throws {
        let hands = try Fixtures.files(in: "sessions").flatMap { Fixtures.parser.parse(try String(contentsOf: $0, encoding: .utf8)).hands }
        #expect(hands.count == 258)
        let counts = hands.map { HandFacts.extract(from: $0) }.merged()
        let profile = PlayerProfile(recent: counts, lifetime: counts)
        // 258 mãos: abaixo do mínimo para os dois.
        #expect(profile.recentType.type == .unknown)
        #expect(profile.lifetimeExperience.level == .unknown)
        #expect(profile.recentType.vpip != nil)
    }
}
