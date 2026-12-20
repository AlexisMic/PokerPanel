import Foundation
import Testing
@testable import PokerCore

/// Retrato do Hero dentro de uma análise (sessão ou período), calculado a partir do export.
@Suite("Perfil na análise")
struct SampleProfileTests {
    static func export(hands: Int, vpip: Double, pfr: Double, evPer100: Double, extra: [String: Int] = [:]) -> CoachExport {
        let counts = PlayerProfileTests.counts(hands: hands, vpip: vpip, pfr: pfr, evPer100: evPer100, extra: extra)
        return CoachExport(snapshot: DashboardSnapshot(counts: counts), sessions: 1, period: "S", start: .distantPast,
                           end: .distantPast, keyHands: [])
    }

    @Test func sessionOf300HandsGetsTypeAndLevel() throws {
        // No Perfil, 300 mãos dariam "indefinido" (mínimos de 1.000 e 2.000).
        let sample = try #require(Self.export(hands: 300, vpip: 0.23, pfr: 0.19, evPer100: 12).sampleProfile)
        #expect(sample.type.type == .TAG)
        #expect(sample.hands == 300)
        #expect(sample.level == .shark)
    }

    @Test func belowSessionMinimumThereIsNoProfile() {
        #expect(Self.export(hands: 99, vpip: 0.23, pfr: 0.19, evPer100: 0).sampleProfile == nil)
    }

    @Test(arguments: [
        (12.0, 0, PlayerExperience.shark),
        (5.0, 0, .reg),
        (5.0, 2, .normal),
        (0.0, 0, .normal),
        (-8.0, 0, .fish),
        (0.0, 3, .fish),
        (-20.0, 0, .whale),
        (10.0, 5, .whale),
    ])
    func sampleLevelIgnoresVolume(ev: Double, flags: Int, expected: PlayerExperience) {
        #expect(PlayerClassifier.sampleLevel(evBBPer100: ev, redFlags: flags) == expected)
    }

    @Test func fixtureExportHasConsistentProfile() throws {
        let export = CoachTests.export(keyHands: [])
        let sample = try #require(export.sampleProfile)
        #expect(sample.hands == export.results.hands)
        #expect(sample.type.type != .unknown)
        #expect(sample.level != .unknown)
    }
}
