import Foundation
import Testing
@testable import PokerCore

@Suite("Leaks do coach (fase 3)")
struct LeakKeyTests {
    @Test func taxonomiaIdaEVolta() throws {
        // 14 stats (sem bb/100) × alto/baixo + gap + other.
        #expect(LeakKey.all.count == 14 * 2 + 2)
        #expect(Set(LeakKey.all.map(\.rawValue)).count == LeakKey.all.count)
        for key in LeakKey.all { #expect(LeakKey(rawValue: key.rawValue) == key) }
        #expect(LeakKey(rawValue: "fold_to_3bet_high") == .stat(.foldToThreeBet, .high))
        #expect(LeakKey(rawValue: "bb100_low") == nil)

        let data = try JSONEncoder().encode([LeakKey.stat(.wtsd, .high), .vpipPfrGap])
        #expect(String(decoding: data, as: UTF8.self) == #"["wtsd_high","vpip_pfr_gap_high"]"#)
        // Chave que não existe mais vira `other` em vez de quebrar o relatório salvo.
        #expect(try JSONDecoder().decode([LeakKey].self, from: Data(#"["xyz_high"]"#.utf8)) == [.other])
    }

    @Test func schemaListaAsChaves() throws {
        let schema = try #require(try JSONSerialization.jsonObject(with: Data(CoachAdvice.jsonSchema.utf8)) as? [String: Any])
        let leak = try #require(((schema["properties"] as? [String: Any])?["leaks"] as? [String: Any])?["items"] as? [String: Any])
        #expect((leak["required"] as? [String])?.contains("leakKey") == true)
        let values = try #require(((leak["properties"] as? [String: Any])?["leakKey"] as? [String: Any])?["enum"] as? [String])
        #expect(values == LeakKey.all.map(\.rawValue))
        #expect(CoachPrompt.system.contains("leakKey"))
    }

    @Test func relatorioAntigoSemLeakKeyContinuaLegivel() throws {
        let old = try JSONDecoder().decode(CoachAdvice.self, from: Data(CoachTests.sampleAdvice.utf8))
        #expect(old.leaks.first?.leakKey == nil)
        let new = CoachTests.sampleAdvice.replacingOccurrences(of: #""priority":1"#, with: #""leakKey":"fold_to_3bet_high","priority":1"#)
        let advice = try JSONDecoder().decode(CoachAdvice.self, from: Data(new.utf8))
        #expect(advice.leaks.first?.leakKey == .stat(.foldToThreeBet, .high))
    }

    private static func counts(_ values: [String: Int]) -> StatCounts { StatCounts(counts: values, sums: [:]) }

    @Test func progressoDoLeak() throws {
        let key = LeakKey.stat(.foldToThreeBet, .high) // alvo 52-65%
        func trend(then: Double, fold: Int) -> LeakProgress.Trend? {
            LeakProgress.evaluate(key: key, then: then, current: Self.counts(["vs_3bet_opp": 1_000, "vs_3bet_fold": fold]))?.trend
        }
        #expect(trend(then: 0.75, fold: 700) == .improved)
        #expect(trend(then: 0.75, fold: 600) == .resolved)
        #expect(trend(then: 0.70, fold: 755) == .worsened)
        #expect(trend(then: 0.70, fold: 705) == .unchanged) // meio ponto não conta
        // Passar para o outro lado da faixa também tira o leak "alto".
        #expect(trend(then: 0.75, fold: 400) == .resolved)

        let progress = try #require(LeakProgress.evaluate(key: key, then: 0.75, current: Self.counts(["vs_3bet_opp": 1_000, "vs_3bet_fold": 700])))
        #expect(progress.sample == 1_000)
        #expect(abs(progress.now - 0.70) < 1e-9)

        // AF baixo (alvo 2,5-3,5): tolerância de 0,1.
        let af = LeakKey.stat(.aggressionFactor, .low)
        #expect(LeakProgress.evaluate(key: af, then: 1.8, current: Self.counts(["af_call": 100, "af_betraise": 215]))?.trend == .improved)
        #expect(LeakProgress.evaluate(key: af, then: 1.8, current: Self.counts(["af_call": 100, "af_betraise": 185]))?.trend == .unchanged)

        // Gap VPIP-PFR: 30-20 = 10 pontos, alvo até 6.
        let gap = LeakProgress.evaluate(key: .vpipPfrGap, then: 0.12, current: Self.counts(["hands": 1_000, "vpip": 300, "pfr": 200]))
        #expect(gap?.trend == .improved)
        #expect(gap?.sample == 1_000)

        #expect(LeakProgress.evaluate(key: .other, then: 1, current: Self.counts(["hands": 10])) == nil)
        #expect(LeakProgress.evaluate(key: key, then: nil, current: Self.counts(["vs_3bet_opp": 10])) == nil)
        #expect(LeakProgress.evaluate(key: key, then: 0.7, current: Self.counts([:])) == nil)
    }

    @Test func exportLevaPerfilELeaksAnteriores() throws {
        let base = CoachTests.export(keyHands: [])
        #expect(base.profile == nil && base.previousLeaks == nil)
        #expect(!base.jsonString().contains("previousLeaks"))
        #expect(CoachExport.schemaVersion == 3)

        // Valor de volta na escala de fração.
        let vpipLine = try #require(base.stats.first { $0.id == "vpip" }?.value)
        #expect(abs((base.value(for: .stat(.vpip, .high)) ?? -1) - vpipLine / 100) < 1e-9)
        #expect(base.value(for: .other) == nil)

        // Leak que o verificador confirma neste export (stat do lado errado da faixa): os incertos não entram.
        func advice(_ key: LeakKey) throws -> CoachAdvice {
            let json = CoachTests.sampleAdvice.replacingOccurrences(of: #""priority":1"#, with: #""leakKey":"\#(key.rawValue)","priority":1"#)
            return try JSONDecoder().decode(CoachAdvice.self, from: Data(json.utf8))
        }
        let key = try #require(LeakKey.all.first { key in
            guard case .stat = key, let advice = try? advice(key) else { return false }
            return CoachVerifier.verify(advice, export: base).leakChecks.first?.isUncertain == false
        })
        guard case let .stat(stat, _) = key else { Issue.record("chave sem stat"); return }
        let previous = CoachExport.PreviousLeak.from(advice: try advice(key), export: base, date: Date(timeIntervalSince1970: 1_797_000_000))
        #expect(previous.count == 1)
        #expect(previous.first?.leakKey == key.rawValue)
        #expect(previous.first?.valueThen == base.stats.first { $0.id == stat.id }?.value)
        #expect(previous.first?.date == "2026-12-11")
        // Relatório antigo (sem leakKey) não entra.
        let old = try JSONDecoder().decode(CoachAdvice.self, from: Data(CoachTests.sampleAdvice.utf8))
        #expect(CoachExport.PreviousLeak.from(advice: old, export: base, date: .now).isEmpty)

        let counts = PlayerProfileTests.counts(hands: 12_000, vpip: 0.24, pfr: 0.20, evPer100: 6)
        let profile = PlayerProfile(recent: counts, lifetime: counts)
        let counts258 = CoachTests.hands.map { HandFacts.extract(from: $0) }.merged()
        let export = CoachExport(snapshot: DashboardSnapshot(counts: counts258), sessions: 3, period: "P",
                                 start: .distantPast, end: .distantPast, keyHands: [], profile: profile, previousLeaks: previous)
        let line = try #require(export.profile)
        #expect(line.type == "TAG" && line.level == "reg" && line.hands == 12_000)
        #expect(line.evInterval?.count == 2)
        let json = export.jsonString()
        #expect(json.contains(#""previousLeaks""#) && json.contains(#""level":"reg""#))
        #expect(try JSONDecoder().decode(CoachExport.self, from: Data(json.utf8)) == export)
    }
}
