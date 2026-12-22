import Foundation
import Testing
@testable import PokerCore

@Suite("Verificador do coach")
struct CoachVerifierTests {
    /// Export real das 258 mãos dos fixtures, com 5 mãos-chave.
    static let base = CoachTests.export(keyHands: Array(CoachTests.hands.prefix(5)))
    static var knownID: String { base.keyHands[0].id }

    /// Export real com stats e campos trocados pelo teste (via JSON, sem precisar de init memberwise).
    static func export(stats: [String: (value: Double?, sample: Int?)] = [:], session: Bool = false,
                       previous: [String] = []) throws -> CoachExport {
        var object = try #require(try JSONSerialization.jsonObject(with: Data(base.jsonString().utf8)) as? [String: Any])
        var lines = try #require(object["stats"] as? [[String: Any]])
        for index in lines.indices {
            guard let id = lines[index]["id"] as? String, let change = stats[id] else { continue }
            lines[index]["value"] = change.value ?? NSNull()
            if let sample = change.sample { lines[index]["sample"] = sample }
        }
        object["stats"] = lines
        if session {
            object["scope"] = ["kind": "session", "durationMinutes": 120, "tables": 2, "handsPerHour": 129]
        }
        if !previous.isEmpty {
            object["previousLeaks"] = previous.map {
                ["leakKey": $0, "title": "t", "priority": 1, "date": "2026-12-01", "valueThen": 30.0] as [String: Any]
            }
        }
        let data = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(CoachExport.self, from: data)
    }

    static func leak(_ key: String?, priority: Int = 1, evidence: String = "e", hands: [String] = []) -> [String: Any] {
        var leak: [String: Any] = ["title": "Leak \(key ?? "old") \(priority)", "priority": priority, "evidence": evidence,
                                   "fix": "f", "handIDs": hands]
        if let key { leak["leakKey"] = key }
        return leak
    }

    static func advice(leaks: [[String: Any]], notes: [String] = [], plan: Int = 2, luck: String = "r") throws -> CoachAdvice {
        let object: [String: Any] = [
            "summary": "s", "sampleWarning": "w", "resultVsLuck": luck, "leaks": leaks, "strengths": [String](),
            "handNotes": notes.map { ["handID": $0, "verdict": "mistake", "note": "n"] },
            "nextSessionPlan": (0..<plan).map { "p\($0)" },
        ]
        return try JSONDecoder().decode(CoachAdvice.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func check(_ key: String, _ export: CoachExport) throws -> CoachVerification.LeakCheck {
        try #require(CoachVerifier.verify(Self.advice(leaks: [Self.leak(key)]), export: export).leakChecks.first)
    }

    @Test func maoCitadaPrecisaExistir() throws {
        let advice = try Self.advice(leaks: [Self.leak("other", hands: [Self.knownID, "HD999"])], notes: [Self.knownID, "HD888"])
        let result = CoachVerifier.verify(advice, export: Self.base)
        let leak = try #require(result.leakChecks.first)
        #expect(leak.validHandIDs == [Self.knownID])
        #expect(leak.unknownHandIDs == ["HD999"])
        #expect(!leak.isUncertain, "ID inexistente esconde a mão, mas não torna o leak incerto")
        #expect(result.validHandNotes.map(\.handID) == [Self.knownID])
        #expect(result.warnings.contains(.droppedHandNotes(["HD888"])))
    }

    @Test func statDentroDaFaixaFicaIncerto() throws {
        let export = try Self.export(stats: ["vpip": (24, 5_000)])
        let high = try check("vpip_high", export)
        #expect(high.issues == [.statInRange])
        #expect(high.value == 24 && high.target == "21-27%")
        // Na borda da faixa ainda é "dentro".
        #expect(try check("vpip_high", Self.export(stats: ["vpip": (27, 5_000)])).issues == [.statInRange])
        #expect(try check("vpip_low", Self.export(stats: ["vpip": (21, 5_000)])).issues == [.statInRange])
    }

    @Test func statForaDaFaixaConfirma() throws {
        let export = try Self.export(stats: ["vpip": (31.2, 5_000)])
        let high = try check("vpip_high", export)
        #expect(high.issues.isEmpty && !high.isUncertain)
        #expect(high.lowSample == nil)
        #expect(try check("vpip_low", export).issues == [.oppositeSide])
    }

    @Test func amostraPequenaAvisaMasNaoTornaIncerto() throws {
        let result = try check("vpip_high", Self.export(stats: ["vpip": (31, 258)]))
        #expect(!result.isUncertain)
        #expect(result.lowSample == .init(sample: 258, minimum: 3_000))
    }

    @Test func afUsaEscalaBruta() throws {
        let export = try Self.export(stats: ["af": (1.6, 20_000)])
        #expect(try check("af_low", export).issues.isEmpty)
        #expect(try check("af_high", export).issues == [.oppositeSide])
        #expect(try check("af_low", Self.export(stats: ["af": (3.0, 20_000)])).issues == [.statInRange])
    }

    @Test func gapVpipPfr() throws {
        let wide = try check("vpip_pfr_gap_high", Self.export(stats: ["vpip": (30, 5_000), "pfr": (20, 5_000)]))
        #expect(wide.issues.isEmpty)
        #expect(wide.value == 10 && wide.target == "0-6")
        let narrow = try check("vpip_pfr_gap_high", Self.export(stats: ["vpip": (24, 5_000), "pfr": (20, 5_000)]))
        #expect(narrow.issues == [.statInRange])
    }

    @Test func statSemValor() throws {
        #expect(try check("wsd_low", Self.export(stats: ["wsd": (nil, 0)])).issues == [.statMissing])
    }

    @Test func leakNovoDeUmaSessaoSo() throws {
        let fresh = try check("vpip_high", Self.export(stats: ["vpip": (31, 300)], session: true))
        #expect(fresh.issues == [.newFromSingleSession])
        let carried = try check("vpip_high", Self.export(stats: ["vpip": (31, 300)], session: true, previous: ["vpip_high"]))
        #expect(carried.issues.isEmpty)
        // Período (não sessão) pode declarar leak novo.
        #expect(try check("vpip_high", Self.export(stats: ["vpip": (31, 5_000)])).issues.isEmpty)
    }

    @Test func otherERelatorioAntigoNaoTemStatParaConferir() throws {
        let result = CoachVerifier.verify(try Self.advice(leaks: [Self.leak("other"), Self.leak(nil, priority: 2)]),
                                          export: try Self.export(session: true))
        #expect(result.leakChecks.allSatisfy { $0.issues.isEmpty })
        #expect(result.uncertainCount == 0)
    }

    @Test func avisosDeForma() throws {
        let leaks = (1...5).map { Self.leak("other", priority: $0 == 2 ? 1 : $0) }
        let result = CoachVerifier.verify(try Self.advice(leaks: leaks, plan: 1), export: Self.base)
        #expect(result.warnings.contains(.tooManyLeaks(5)))
        #expect(result.warnings.contains(.priorities([1, 1, 3, 4, 5])))
        #expect(result.warnings.contains(.planSize(1)))
        let clean = CoachVerifier.verify(try Self.advice(leaks: [Self.leak("other"), Self.leak("other", priority: 2)],
                                                         notes: [Self.knownID]),
                                         export: Self.base)
        #expect(clean.warnings.isEmpty)
    }

    @Test func respostaSemNotaDeMaoAvisa() throws {
        let leaks = [Self.leak("other")]
        #expect(CoachVerifier.verify(try Self.advice(leaks: leaks), export: Self.base).warnings == [.noHandNotes])
        // Só nota de mão inexistente também conta como sem nota.
        #expect(CoachVerifier.verify(try Self.advice(leaks: leaks, notes: ["HD888"]), export: Self.base)
            .warnings.contains(.noHandNotes))
        // Sem mãos-chave no export não há o que comentar.
        let empty = CoachTests.export(keyHands: [])
        #expect(CoachVerifier.verify(try Self.advice(leaks: leaks), export: empty).warnings.isEmpty)
    }

    @Test func numerosDoTextoPrecisamEstarNoExport() throws {
        let export = try Self.export(stats: ["vpip": (31.2, 5_000), "3bet": (9.4, 12_000)])
        let advice = try Self.advice(leaks: [Self.leak("other", evidence: "VPIP 31,2% e 3bet de 9.4%, PFR 4321.9 em 100bb; 3 sessões")])
        let result = CoachVerifier.verify(advice, export: export)
        #expect(result.warnings.contains(.numbersNotFound(["4321.9"])))
    }

    @Test func extracaoDeNumeros() {
        let found = CoachVerifier.numbers(in: "3bet 9,4% vs −12.5bb, HD123 e 21-27%; 100bb; 3bets").map(\.text)
        #expect(found == ["9,4", "-12.5", "21", "27", "100"])
        #expect(CoachVerifier.numbers(in: "perdeu -3.5 bb").map(\.value) == [-3.5])
        let units = CoachVerifier.numbers(in: "board 873, 45 bb, 12% e 66")
        #expect(units.map(\.hasUnit) == [false, true, true, false])
    }

    @Test func numerosQueNaoSaoAlucinacao() throws {
        let export = try Self.export(stats: ["vpip": (31.2, 5_000), "3bet": (9.4, 12_000)])
        let variance = String(format: "%.1f", abs(export.results.netBB - export.results.evNetBB))
        // Cartas e contagens soltas, faixa do prompt (BTN 43-48%) e a diferença real − EV são aceitas.
        let ok = "Board 873 e set de 77; RFI do BTN fora de 43-48%; \(variance) bb de variância"
        #expect(CoachVerifier.verify(try Self.advice(leaks: [Self.leak("other", evidence: ok)], notes: [export.keyHands[0].id]), export: export).warnings.isEmpty)
        // Diferença qualquer entre dois stats (31,2 − 9,4) e número colado em bb não passam.
        let bad = "VPIP 31,2% menos 3bet 9,4% dá 21,8; perdeu -777bb"
        let result = CoachVerifier.verify(try Self.advice(leaks: [Self.leak("other", evidence: bad)]), export: export)
        #expect(result.warnings.contains(.numbersNotFound(["-777"])))
        #expect(CoachVerifier.numbersNotFound(in: ["sobra 913,37"], export: export) == ["913,37"])
    }

    @Test func evDeMaoDeAllIn() throws {
        var object = try #require(try JSONSerialization.jsonObject(with: Data(Self.base.jsonString().utf8)) as? [String: Any])
        var hands = try #require(object["keyHands"] as? [[String: Any]])
        hands[0]["netBB"] = 98.5
        hands[0]["luckBB"] = 164.2
        object["keyHands"] = hands
        let export = try JSONDecoder().decode(CoachExport.self, from: JSONSerialization.data(withJSONObject: object))
        let without = String(format: "%.1f", export.results.evNetBB + 65.7)
        // EV da mão (98.5 − 164.2) e o EV do período sem ela passam; um EV inventado não.
        #expect(CoachVerifier.numbersNotFound(in: ["Essa mão tinha EV de -65.7bb; fora dela, \(without)bb"], export: export).isEmpty)
        #expect(CoachVerifier.numbersNotFound(in: ["Essa mão tinha EV de -165.7bb"], export: export) == ["-165.7"])
    }

    @Test func leakIncertoNaoViraPreviousLeak() throws {
        let export = try Self.export(stats: ["vpip": (24, 5_000), "af": (1.5, 20_000)])
        let advice = try Self.advice(leaks: [Self.leak("vpip_high"), Self.leak("af_low", priority: 2)])
        let previous = CoachExport.PreviousLeak.from(advice: advice, export: export, date: .now)
        #expect(previous.map(\.leakKey) == ["af_low"])
    }

    @Test func somaDeMaosCitadasETamanhoDeAposta() throws {
        let export = Self.base
        let hands = Array(export.keyHands.prefix(3))
        let sum = String(format: "%.1f", hands.map(\.netBB).reduce(0, +))
        // Soma das 3 mãos citadas por ID no leak: aceita.
        let ok = CoachVerifier.numbersNotFound(in: [(text: "essas mãos somam \(sum)bb", handIDs: hands.map(\.id))], export: export)
        #expect(ok.isEmpty)
        // A mesma soma sem citar as mãos não é aceita (a não ser que exista no export por acaso).
        let wrong = String(format: "%.1f", abs(hands.map(\.netBB).reduce(0, +)) + 9.7)
        let bad = CoachVerifier.numbersNotFound(in: [(text: "custaram \(wrong)bb", handIDs: hands.map(\.id))], export: export)
        #expect(bad == [wrong])
        // Tamanho de aposta que só aparece na linha da mão.
        #expect(CoachVerifier.betSizes(in: "PF: UTG b70.5, H(BB) 3b8, CO c | F [Ks 7d 2c] 16.5bb: H cb5.5") == [70.5, 8, 5.5])
    }

    @Test func maoCitadaPelasCartas() {
        #expect(CoachVerifier.mentions("perdi com JTo e 66", cards: "Jh Td"))
        #expect(CoachVerifier.mentions("perdi com JTo e 66", cards: "6c 6d"))
        #expect(CoachVerifier.mentions("AKs no BTN", cards: "Ks As"))
        #expect(!CoachVerifier.mentions("AJTs no BTN", cards: "Jh Td"))
        #expect(!CoachVerifier.mentions("perdeu 66bb", cards: "6c 6d"))
    }
}
