import Foundation
import Testing
@testable import PokerCore

@Suite("Ranges de pré-flop")
struct RangesTests {
    @Test func cento169Classes() {
        #expect(HoleCardClass.all.count == 169)
        #expect(Set(HoleCardClass.all.map(\.index)) == Set(0..<169))
        #expect(HoleCardClass.all.reduce(0) { $0 + $1.combos } == 1_326)
        for c in HoleCardClass.all { #expect(HoleCardClass(c.description) == c) }
        #expect(HoleCardClass(cards: [Card("Td")!, Card("Jh")!])?.description == "JTo")
        #expect(HoleCardClass(cards: [Card("7s")!, Card("6s")!])?.description == "76s")
        #expect(HoleCardClass(cards: [Card("Qc")!, Card("Qd")!])?.description == "QQ")
    }

    @Test(arguments: [
        ("66+", "66, 77, 88, 99, TT, JJ, QQ, KK, AA"),
        ("KTs+", "KTs, KJs, KQs"),
        ("AJo+", "AJo, AQo, AKo"),
        ("77-99", "77, 88, 99"),
        ("A5s-A2s", "A2s, A3s, A4s, A5s"),
        ("KQ", "KQs, KQo"),
    ])
    func notacao(notation: String, expected: String) throws {
        let parsed = Set(try RangeNotation.parse(notation).map(\.description))
        #expect(parsed == Set(expected.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }))
    }

    @Test func notacaoInvalida() {
        #expect(throws: RangeNotation.ParseError.self) { try RangeNotation.parse("AKx") }
        #expect(throws: RangeNotation.ParseError.self) { try RangeNotation.parse("77-AKs") }
    }

    /// Totais do solver para NL10 com o rake do GG (preflop-tables.py). Pegam erro de geração ou de leitura da tabela.
    @Test(arguments: [(Position.utg, 18.6), (.hj, 23.0), (.co, 30.3), (.btn, 43.9), (.sb, 46.5)])
    func tamanhoDoRFI(position: Position, expected: Double) throws {
        let range = try #require(PreflopRanges.rfi(position))
        #expect(abs(range.weightedPercent - expected) < 0.3)
    }

    @Test(arguments: [
        (Position.hj, Position.utg, 8.0), (.co, .utg, 8.3), (.btn, .utg, 8.3), (.sb, .utg, 7.2), (.bb, .utg, 5.5),
        (.co, .hj, 9.9), (.btn, .hj, 10.0), (.sb, .hj, 8.6), (.bb, .hj, 7.5),
        (.btn, .co, 12.8), (.sb, .co, 10.9), (.bb, .co, 9.6), (.sb, .btn, 15.6), (.bb, .btn, 13.9), (.bb, .sb, 20.1),
    ])
    func tamanhoDo3bet(hero: Position, opener: Position, expected: Double) throws {
        let threeBet = try #require(PreflopRanges.vsOpen(hero: hero, opener: opener)).threeBet
        #expect(abs(threeBet.weightedPercent - expected) < 0.3)
    }

    /// Faixas do NL10_6max_preflop_and_benchmarks.md, que continua valendo para os calls. Agora o 3bet é mais largo que o
    /// do documento, então a defesa total pode passar do teto dele.
    @Test(arguments: [(Position.utg, 18.0, 26.0), (.hj, 22, 30), (.co, 28, 38), (.btn, 38, 52), (.sb, 45, 66)])
    func defesaDoBB(opener: Position, low: Double, high: Double) throws {
        let (threeBet, call) = try #require(PreflopRanges.vsOpen(hero: .bb, opener: opener))
        #expect((low...high).contains(threeBet.weightedPercent + call.weightedPercent))
    }

    @Test func frequenciasDaTabela() throws {
        let range = PreflopRange(weightedCore: "QQ+, AQs-AKs:93", borderline: "76s, 98s:0")
        func weight(_ hand: String) -> Double { range.weight(of: HoleCardClass(hand)!) }
        #expect(weight("AA") == 1 && weight("AKs") == 0.93 && weight("AQs") == 0.93 && weight("76s") == 1)
        #expect(weight("98s") == 0 && weight("72o") == 0)
        #expect(range.core.contains(HoleCardClass("AKs")!) && range.borderline.contains(HoleCardClass("98s")!))
        // O range de combos usa a frequência, e mão de frequência zero não entra.
        #expect(abs(ComboRange(range).totalWeight - (18 + 8 * 0.93 + 4)) < 1e-9)
        // Tabela sem frequência: 1 no núcleo, 0,5 na borda.
        let plain = PreflopRange(core: "AA", borderline: "KK")
        #expect(plain.weight(of: HoleCardClass("AA")!) == 1 && plain.weight(of: HoleCardClass("KK")!) == 0.5)
    }

    /// Nenhuma mão é paga e aumentada mais de 100% das vezes, e AA sempre continua.
    @Test func callE3betNaoSeSobrepoem() {
        for hero in Position.allCases {
            for opener in Position.allCases {
                guard let (threeBet, call) = PreflopRanges.vsOpen(hero: hero, opener: opener) else { continue }
                for hand in HoleCardClass.all {
                    #expect(threeBet.weight(of: hand) + call.weight(of: hand) <= 1 + 1e-9, "\(hero) vs \(opener) \(hand)")
                }
                for name in ["AA", "KK", "AKs"] {
                    let hand = HoleCardClass(name)!
                    #expect(threeBet.core.contains(hand) && threeBet.weight(of: hand) > 0.9, "\(hero) vs \(opener) \(name)")
                }
                // Mão de valor nunca some por não estar na tabela de calls.
                for name in ["QQ", "JJ", "AQs"] {
                    let hand = HoleCardClass(name)!
                    #expect(threeBet.weight(of: hand) + call.weight(of: hand) > 0.9, "\(hero) vs \(opener) \(name)")
                }
            }
        }
    }

    @Test func spotsQueNaoExistem() {
        #expect(PreflopRanges.rfi(.bb) == nil)
        #expect(PreflopRanges.vsOpen(hero: .utg, opener: .hj) == nil)
        #expect(PreflopRanges.vsOpen(hero: .co, opener: .btn) == nil)
        for hero in Position.allCases {
            for opener in Position.allCases where opener.seatOrder < hero.seatOrder && hero != .utg {
                #expect(PreflopRanges.vsOpen(hero: hero, opener: opener) != nil, "\(hero) vs \(opener)")
            }
        }
    }

    /// Nas mãos reais, o classificador concorda com os contadores de RFI e 3bet do HandFacts.
    @Test func classificadorBateComAsStats() {
        var checked = 0
        var verdicts: [PreflopCheck.Verdict: Int] = [:]
        for hand in CoachTests.hands {
            guard let check = PreflopClassifier.check(hand) else { continue }
            checked += 1
            verdicts[check.verdict, default: 0] += 1
            let facts = HandFacts.extract(from: hand)
            let pos = check.position.rawValue
            #expect(check.hand == HoleCardClass(cards: hand.heroCards)?.description)
            switch check.spot {
            case .rfi:
                #expect(facts["rfi_opp|\(pos)"] == 1, "\(hand.handID)")
                #expect((facts["rfi|\(pos)"] == 1) == (check.action == .raise), "\(hand.handID)")
                #expect((facts["open_limp|\(pos)"] == 1) == (check.action == .limp), "\(hand.handID)")
            case .vsOpen:
                #expect(facts["vs_open_noCaller_opp|\(pos)"] == 1, "\(hand.handID)")
                let verb = check.action == .raise ? "3bet" : check.action == .call ? "call" : "fold"
                #expect(facts["vs_open_\(verb)|\(pos)"] == 1, "\(hand.handID)")
            }
        }
        #expect(checked > 100)
        #expect(verdicts.count >= 3)
    }

    @Test func verditos() throws {
        // RFI do BTN: 76s é núcleo, 72o é fora, 98o é limítrofe.
        let btn = try #require(PreflopRanges.rfi(.btn))
        #expect(btn.core.contains(HoleCardClass("76s")!))
        #expect(!btn.all.contains(HoleCardClass("72o")!))
        #expect(btn.borderline.contains(HoleCardClass("98o")!))
        // BB contra BTN defende K8o; contra UTG não.
        #expect(PreflopRanges.vsOpen(hero: .bb, opener: .btn)!.call.all.contains(HoleCardClass("K8o")!))
        #expect(!PreflopRanges.vsOpen(hero: .bb, opener: .utg)!.call.all.contains(HoleCardClass("K8o")!))
    }
}

@Suite("Export schema 3: pré-flop")
struct PreflopExportTests {
    @Test func exportLevaPreflopEResumo() throws {
        let export = CoachTests.export(keyHands: CoachTests.hands)
        #expect(export.schema == CoachExport.schemaVersion)
        let summary = try #require(export.preflopSummary)
        #expect(!summary.isEmpty)
        for line in summary {
            #expect(line.hands == line.inRange + line.borderline + line.tooLoose + line.tooTight + line.wrongAction)
            #expect(line.examples.count <= 3)
            for id in line.examples {
                let hand = try #require(export.keyHands.first { $0.id == id })
                #expect(hand.preflop?.spotKey == line.spot && hand.preflop?.verdict.isDeviation == true)
            }
        }
        #expect(export.keyHands.contains { $0.preflop != nil })
        // Spots do resumo somam as mesmas mãos que o classificador cobre.
        let covered = CoachTests.hands.compactMap { PreflopClassifier.check($0) }.count
        #expect(summary.reduce(0) { $0 + $1.hands } == covered)
    }

    @Test func exportDeSchema2AindaDecodifica() throws {
        let export = CoachTests.export(keyHands: Array(CoachTests.hands.prefix(3)))
        var object = try #require(try JSONSerialization.jsonObject(with: Data(export.jsonString().utf8)) as? [String: Any])
        object["schema"] = 2
        object.removeValue(forKey: "preflopSummary")
        object["keyHands"] = (object["keyHands"] as? [[String: Any]])?.map { var h = $0; h.removeValue(forKey: "preflop"); return h }
        let old = try JSONDecoder().decode(CoachExport.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old.preflopSummary == nil && old.keyHands.allSatisfy { $0.preflop == nil })
    }

    @Test func maosComDesvioEntramComoExemplo() {
        let candidates = (0..<30).map { (id: "H\($0)", netBB: Double(30 - $0), luckBB: Double?.none) }
        let deviations = [(id: "H25", spot: "RFI BTN"), (id: "H26", spot: "RFI BTN"), (id: "H27", spot: "RFI BTN"),
                          (id: "H28", spot: "RFI BTN"), (id: "H29", spot: "BB vs CO")]
        let chosen = CoachExport.selectKeyHands(candidates, deviations: deviations, limit: 20)
        #expect(chosen.count == 20)
        #expect(Set(["H25", "H26", "H27", "H29"]).isSubset(of: Set(chosen)))
        #expect(!chosen.contains("H28")) // no máximo 3 por spot
    }

    @Test func notaQueContradizORange() throws {
        // Mão que acaba na primeira decisão do Hero: fold dentro do range chamado de "mistake".
        #expect(CoachVerifier.endsAtFirstDecision("PF: UTG r2.5, H(CO) f, BTN c, BB c | F [Ks 7d 2c] 8bb: BB x, UTG b3"))
        #expect(!CoachVerifier.endsAtFirstDecision("PF: H(BTN) r2.5, BB c | F [Ks 7d 2c] 5.5bb: BB x, H(BTN) b2"))
        #expect(!CoachVerifier.endsAtFirstDecision("PF: H(CO) r2.5, BTN r8, H(CO) f"))

        let export = CoachTests.export(keyHands: CoachTests.hands)
        let target = export.keyHands.first { hand in
            guard let p = hand.preflop, CoachVerifier.endsAtFirstDecision(hand.line) else { return false }
            return p.verdict.isDeviation || (p.action == .fold && p.verdict == .inRange)
        }
        let hand = try #require(target)
        let preflop = try #require(hand.preflop)
        let wrongVerdict = preflop.verdict.isDeviation ? "good" : "mistake"
        let note = CoachAdvice.HandNote(handID: hand.id, verdict: wrongVerdict, note: "n")
        #expect(CoachVerifier.contradictedNotes([note], export: export) == [hand.id])
        let fine = CoachAdvice.HandNote(handID: hand.id, verdict: "variance", note: "n")
        #expect(CoachVerifier.contradictedNotes([fine], export: export).isEmpty)
    }
}
