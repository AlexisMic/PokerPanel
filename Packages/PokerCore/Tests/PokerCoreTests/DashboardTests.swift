import Foundation
import Testing
@testable import PokerCore

@Suite("Dashboard")
struct DashboardTests {
    static let counts: StatCounts = HandFactsTests.hands.values.map { HandFacts.extract(from: $0) }.merged()

    @Test func totaisBatemComAsMaos() {
        let snapshot = DashboardSnapshot(counts: Self.counts)
        let hands = Array(HandFactsTests.hands.values)
        #expect(snapshot.hands == 258)
        let netCents = hands.map { Int($0.heroNet.value) }.reduce(0, +)
        #expect(abs(snapshot.netUSD * 100 - Double(netCents)) < 0.5)
        #expect(snapshot.rakeUSD >= 0)
        #expect(snapshot.readings.map(\.id) == Stat.v0.map(\.id))
    }

    @Test func posicoesSomamOTotal() throws {
        let snapshot = DashboardSnapshot(counts: Self.counts)
        #expect(snapshot.positions.map(\.position) == Position.allCases.filter { p in snapshot.positions.contains { $0.position == p } })
        #expect(snapshot.positions.map(\.hands).reduce(0, +) == snapshot.hands)
        #expect(abs(snapshot.positions.map(\.netBB).reduce(0, +) - snapshot.netBB) < 1e-6)
        let bb = try #require(snapshot.positions.first { $0.position == .bb })
        #expect(bb.rfi == nil)
        let btn = try #require(snapshot.positions.first { $0.position == .btn })
        #expect(btn.rfi != nil)
        #expect((btn.vpip ?? 0) >= (btn.pfr ?? 0))
    }

    @Test func amostraPequenaEhSinalizada() throws {
        let snapshot = DashboardSnapshot(counts: Self.counts)
        let vpip = try #require(snapshot.reading(.vpip))
        #expect(vpip.sample == 258)
        #expect(!vpip.hasEnoughSample)
        #expect(vpip.verdict != nil)
        #expect(snapshot.vpipPfrGap != nil)
    }

    @Test func vazioNaoQuebra() {
        let snapshot = DashboardSnapshot.empty
        #expect(snapshot.hands == 0)
        #expect(snapshot.bbPer100 == nil)
        #expect(snapshot.positions.isEmpty)
        #expect(snapshot.readings.allSatisfy { $0.value == nil && $0.verdict == nil })
    }

    @Test(arguments: [
        (0.25, Benchmark.Verdict.inRange), (0.19, .outOfRange), (0.17, .redFlag), (0.31, .redFlag), (0.28, .outOfRange),
    ])
    func vereditoDoVPIP(value: Double, expected: Benchmark.Verdict) throws {
        #expect(try #require(Benchmark.nl10[Stat.vpip.id]).verdict(for: value) == expected)
    }
}
