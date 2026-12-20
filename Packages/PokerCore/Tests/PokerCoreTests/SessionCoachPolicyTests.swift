import Foundation
import Testing
@testable import PokerCore

@Suite("Análise por sessão")
struct SessionCoachPolicyTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func session(_ key: String, endedMinutesAgo minutes: Double, hands: Int = 300) -> SessionCoachPolicy.Candidate {
        .init(key: key, end: now.addingTimeInterval(-minutes * 60), hands: hands)
    }

    @Test func ofereceSoAUltimaSessaoEncerrada() {
        let old = session("A", endedMinutesAgo: 600), last = session("B", endedMinutesAgo: 45)
        #expect(SessionCoachPolicy.sessionToOffer([old, last], analyzed: [], dismissed: [], now: now) == last)
        // Ainda jogando (última mão há 10 min): nada, e a anterior não entra no lugar.
        let playing = session("C", endedMinutesAgo: 10)
        #expect(SessionCoachPolicy.sessionToOffer([old, last, playing], analyzed: [], dismissed: [], now: now) == last)
        #expect(!SessionCoachPolicy.isClosed(end: playing.end, now: now))
    }

    @Test func regrasDeCorte() {
        let last = session("B", endedMinutesAgo: 45)
        #expect(SessionCoachPolicy.sessionToOffer([last], analyzed: ["B"], dismissed: [], now: now) == nil)
        #expect(SessionCoachPolicy.sessionToOffer([last], analyzed: [], dismissed: ["B"], now: now) == nil)
        // Analisada a última, a anterior não volta.
        #expect(SessionCoachPolicy.sessionToOffer([session("A", endedMinutesAgo: 300), last], analyzed: ["B"], dismissed: [], now: now) == nil)
        #expect(SessionCoachPolicy.sessionToOffer([session("S", endedMinutesAgo: 45, hands: 99)], analyzed: [], dismissed: [], now: now) == nil)
        #expect(SessionCoachPolicy.sessionToOffer([session("S", endedMinutesAgo: 45, hands: 100)], analyzed: [], dismissed: [], now: now) != nil)
        // Histórico antigo importado agora: nada a oferecer.
        #expect(SessionCoachPolicy.sessionToOffer([session("O", endedMinutesAgo: 49 * 60)], analyzed: [], dismissed: [], now: now) == nil)
        #expect(SessionCoachPolicy.sessionToOffer([], analyzed: [], dismissed: [], now: now) == nil)
        #expect(SessionCoachPolicy.shouldAutoAnalyze(autoRunsToday: 2))
        #expect(!SessionCoachPolicy.shouldAutoAnalyze(autoRunsToday: 3))
    }

    @Test func escopoDaSessaoNoExport() throws {
        let scope = CoachExport.Scope.session(start: now, end: now.addingTimeInterval(100 * 60), hands: 400, tables: 3)
        #expect(scope.kind == "session" && scope.durationMinutes == 100 && scope.tables == 3 && scope.handsPerHour == 240)
        let base = CoachTests.export(keyHands: [])
        #expect(base.scope == nil && !base.isSession)
        let counts = CoachTests.hands.map { HandFacts.extract(from: $0) }.merged()
        let export = CoachExport(snapshot: DashboardSnapshot(counts: counts), sessions: 1, period: "Sessão", start: now, end: now,
                                 keyHands: [], scope: scope)
        #expect(export.isSession)
        let json = export.jsonString()
        #expect(json.contains(#""kind":"session""#))
        #expect(try JSONDecoder().decode(CoachExport.self, from: Data(json.utf8)) == export)
        #expect(CoachPrompt.system.contains("scope.kind"))
    }
}
