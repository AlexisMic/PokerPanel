import Foundation
import Testing
@testable import PokerCore

@Suite("Coach")
struct CoachTests {
    static var hands: [ParsedHand] { Array(HandFactsTests.hands.values).sorted { $0.handID < $1.handID } }

    static func export(keyHands: [ParsedHand]) -> CoachExport {
        let counts = hands.map { HandFacts.extract(from: $0) }.merged()
        return CoachExport(snapshot: DashboardSnapshot(counts: counts), sessions: 3, period: "Dezembro 2026",
                           start: Date(timeIntervalSince1970: 1_796_000_000), end: Date(timeIntervalSince1970: 1_797_000_000),
                           keyHands: keyHands)
    }

    @Test func exportCompactoERedondo() throws {
        let key = Array(Self.hands.prefix(5))
        let export = Self.export(keyHands: key)
        #expect(export.results.hands == 258)
        #expect(export.stats.count == Stat.v0.count)
        #expect(export.keyHands.count == 5)
        let vpip = try #require(export.stats.first { $0.id == "vpip" })
        #expect(vpip.target == "21-27%")
        #expect((0...100).contains(vpip.value ?? -1))
        // Ida e volta e estável (chaves ordenadas: bom para cache e diffs).
        let json = export.jsonString()
        #expect(json == Self.export(keyHands: key).jsonString())
        let decoded = try JSONDecoder().decode(CoachExport.self, from: Data(json.utf8))
        #expect(decoded == export)
        #expect(!json.contains("rawText"))
        #expect(json.count < 20_000)
    }

    @Test func notacaoDaMao() throws {
        // BTN abre e ganha no showdown.
        let hand = try #require(HandFactsTests.hands["HD3163432958"])
        let key = CoachExport.keyHand(hand)
        #expect(key.position == "BTN")
        #expect(key.line.hasPrefix("PF: "))
        #expect(key.line.contains("H(BTN) r"))
        #expect(key.line.contains("| F ["))
        #expect(key.showdown)
        #expect(key.shown == nil)
        #expect(key.outcome?.villainMade.isEmpty == false)
        #expect(!key.line.contains("Hero"))
    }

    @Test func allInTemSorteEBoardCorrido() throws {
        let hand = try #require(AllInEVTests.hands("run-it-twice-hero").first { $0.runCount == 2 })
        let key = CoachExport.keyHand(hand)
        #expect(key.luckBB != nil)
        #expect(key.line.contains("Board "))
        #expect(key.line.contains(" / "))
    }

    @Test func selecaoDeMaosChave() {
        let candidates: [(id: String, netBB: Double, luckBB: Double?)] = [
            ("a", 5, nil), ("b", -80, nil), ("c", 40, -30), ("d", 1, 2), ("e", -120, nil), ("f", 60, nil),
        ]
        let chosen = CoachExport.selectKeyHands(candidates, limit: 4)
        #expect(chosen.count == 4)
        #expect(chosen.first == "c") // all-in mais azarado primeiro
        #expect(chosen.contains("e") && chosen.contains("b"))
        #expect(Set(chosen).count == chosen.count)
    }

    @Test func corpoDaRequisicao() throws {
        let body = try AnthropicMessages.coachRequestBody(exportJSON: "{\"x\":1}")
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(object["model"] as? String == "claude-opus-5-5")
        #expect(object["stream"] as? Bool == true)
        #expect(object["fallbacks"] as? String == "default")
        #expect(object["thinking"] == nil)
        let output = try #require(object["output_config"] as? [String: Any])
        let format = try #require(output["format"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema")
        let system = try #require(object["system"] as? [[String: Any]])
        #expect((system.first?["cache_control"] as? [String: Any])?["type"] as? String == "ephemeral")
        let headers = AnthropicMessages.headers(apiKey: "k")
        #expect(headers["anthropic-version"] == "2026-10-21")
        #expect(headers["x-api-key"] == "k")
    }

    @Test func idiomaVaiNaMensagemENaoNoSystem() throws {
        func parts(_ language: CoachLanguage) throws -> (system: String, user: String) {
            let body = try AnthropicMessages.coachRequestBody(exportJSON: "{}", language: language)
            let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
            let system = try #require((object["system"] as? [[String: Any]])?.first?["text"] as? String)
            let user = try #require((object["messages"] as? [[String: Any]])?.first?["content"] as? String)
            return (system, user)
        }
        let en = try parts(.english), pt = try parts(.portuguese)
        #expect(en.system == pt.system) // cache do system vale para os dois idiomas
        #expect(en.user.contains("in English"))
        #expect(pt.user.contains("português do Brasil"))
    }

    @Test func idiomaPelasLocalizacoesPreferidas() {
        #expect(CoachLanguage(preferredLocalizations: ["pt-BR", "en"]) == .portuguese)
        #expect(CoachLanguage(preferredLocalizations: ["pt-PT"]) == .portuguese)
        #expect(CoachLanguage(preferredLocalizations: ["en"]) == .english)
        #expect(CoachLanguage(preferredLocalizations: ["fr"]) == .english)
        #expect(CoachLanguage(preferredLocalizations: []) == .english)
    }

    static let sampleAdvice = """
    {"summary":"s","sampleWarning":"w","resultVsLuck":"r","leaks":[{"title":"Fold to 3bet alto","priority":1,\
    "evidence":"72%","fix":"defender mais","handIDs":["HD1"]}],"strengths":["steal"],\
    "handNotes":[{"handID":"HD1","verdict":"mistake","note":"n"}],"nextSessionPlan":["p1","p2"]}
    """

    @Test func streamComThinkingETexto() throws {
        var acc = AnthropicMessages.StreamAccumulator()
        let half = Self.sampleAdvice.count / 2
        let first = String(Self.sampleAdvice.prefix(half)), second = String(Self.sampleAdvice.dropFirst(half))
        func delta(_ text: String) -> String {
            let escaped = String(decoding: try! JSONEncoder().encode(text), as: UTF8.self)
            return #"data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":\#(escaped)}}"#
        }
        let lines = [
            "event: message_start",
            #"data: {"type":"message_start","message":{"usage":{"input_tokens":900,"cache_read_input_tokens":3000,"output_tokens":1}}}"#,
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"hmm"}}"#,
            #"data: {"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}"#,
            delta(first), "", ": ping", delta(second),
            #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":420}}"#,
            #"data: {"type":"message_stop"}"#,
        ]
        for line in lines { acc.consume(line: line) }
        #expect(acc.isFinished)
        #expect(acc.usage.inputTokens == 900 && acc.usage.outputTokens == 420 && acc.usage.cacheReadTokens == 3000)
        #expect(acc.usage.estimatedCostUSD > 0)
        let advice = try acc.advice().get()
        #expect(advice.leaks.first?.priority == 1)
        #expect(advice.handNotes.first?.verdict == "mistake")
    }

    @Test func recusaErroETruncado() {
        var refusal = AnthropicMessages.StreamAccumulator()
        refusal.consume(line: #"data: {"type":"message_delta","delta":{"stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber"}}}"#)
        #expect(refusal.advice() == .failure(.refusal(category: "cyber")))

        var error = AnthropicMessages.StreamAccumulator()
        error.consume(line: #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#)
        #expect(error.advice() == .failure(.api(type: "overloaded_error", message: "Overloaded")))

        var truncated = AnthropicMessages.StreamAccumulator()
        truncated.consume(line: #"data: {"type":"message_delta","delta":{"stop_reason":"max_tokens"}}"#)
        #expect(truncated.advice() == .failure(.truncated))

        #expect(AnthropicMessages.StreamAccumulator().advice() == .failure(.emptyResponse))
        #expect(AnthropicMessages.errorDetail(body: Data()).isEmpty)
        #expect(AnthropicMessages.errorDetail(body: Data(#"{"type":"error","error":{"type":"x","message":"bad"}}"#.utf8)) == "bad")
    }

    @Test func schemaEhJSONValido() throws {
        let schema = try #require(try JSONSerialization.jsonObject(with: Data(CoachAdvice.jsonSchema.utf8)) as? [String: Any])
        #expect(schema["additionalProperties"] as? Bool == false)
        #expect((schema["required"] as? [String])?.count == 7)
        let properties = try #require(schema["properties"] as? [String: [String: Any]])
        #expect(properties["leaks"]?["minItems"] as? Int == 1 && properties["nextSessionPlan"]?["minItems"] as? Int == 1)
    }
}
