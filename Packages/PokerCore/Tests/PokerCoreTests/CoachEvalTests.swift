import Foundation
import Testing
@testable import PokerCore

@Suite("Avaliação do coach")
struct CoachEvalTests {
    static let history = CoachEval.History(hands: CoachTests.hands + CoachTests.hands.prefix(3)) // duplicadas saem

    @Test func historicoDeduplicaEAgrupaSessoes() {
        let history = Self.history
        #expect(history.hands.count == 258)
        #expect(!history.sessions.isEmpty)
        #expect(history.sessions.map(\.handIDs.count).reduce(0, +) == 258)
        #expect(zip(history.hands, history.hands.dropFirst()).allSatisfy { $0.playedAt <= $1.playedAt })
    }

    @Test func exportDeSessaoIgualAoDoApp() throws {
        let session = try #require(Self.history.sessions.max { $0.handIDs.count < $1.handIDs.count })
        let entry = CoachEval.Entry(id: "s", kind: .session, sessionKey: session.key)
        let export = try Self.history.export(for: entry)
        #expect(export.isSession)
        #expect(export.results.hands == session.handIDs.count)
        #expect(export.results.sessions == 1)
        #expect(export.keyHands.count <= 20 && !export.keyHands.isEmpty)
        #expect(Set(export.keyHands.map(\.id)).isSubset(of: Set(session.handIDs)))
        #expect(export.scope?.tables == session.tables)
        // Ida e volta pelo JSON, como fica no disco.
        #expect(try JSONDecoder().decode(CoachExport.self, from: Data(export.jsonString().utf8)) == export)
    }

    @Test func exportLevaALeituraDasMaosChave() throws {
        let session = try #require(Self.history.sessions.max { $0.handIDs.count < $1.handIDs.count })
        let entry = CoachEval.Entry(id: "s", kind: .session, sessionKey: session.key)
        let plain = try Self.history.export(for: entry)
        #expect(plain.keyHands.allSatisfy { $0.decisions == nil })
        let played = try #require(plain.keyHands.compactMap { Self.history.hand($0.id) }.first { hand in
            hand.streets.contains { $0.street == .river && $0.actions.contains { $0.player == ParsedHand.heroName } }
        })
        let export = try Self.history.export(for: entry, analyses: [played.handID: HandAnalysis(hand: played, precision: .fast)])
        #expect(export.keyHands.map(\.id) == plain.keyHands.map(\.id))
        let decisions = try #require(export.keyHands.first { $0.id == played.handID }?.decisions)
        #expect(decisions.contains { $0.street == "river" && $0.made != nil })
    }

    @Test func periodoEUltimasMaos() throws {
        let history = Self.history
        let first = history.dayString(history.hands[0].playedAt), last = history.dayString(history.hands[257].playedAt)
        let period = try history.export(for: .init(id: "p", kind: .period, start: first, end: last))
        #expect(period.results.hands == 258)
        #expect(period.results.sessions == history.sessions.count)
        let lastHands = try history.export(for: .init(id: "l", kind: .lastHands, lastHands: 100))
        #expect(lastHands.results.hands == 100)
        #expect(throws: CoachEval.EvalError.self) { try history.export(for: .init(id: "x", kind: .session, sessionKey: "HD0")) }
        #expect(throws: CoachEval.EvalError.self) { try history.export(for: .init(id: "x", kind: .period, start: "2020-13-40")) }
    }

    @Test func leaksAnterioresComValorDoPeriodo() throws {
        let history = Self.history
        let day = history.dayString(history.hands[0].playedAt), last = history.dayString(history.hands[257].playedAt)
        let entry = CoachEval.Entry(id: "p", kind: .lastHands, lastHands: 50, previousLeaks: ["vpip_high", "af_low", "xyz"],
                                    previousStart: day, previousEnd: last)
        let export = try history.export(for: entry)
        let previous = try #require(export.previousLeaks)
        #expect(previous.map(\.leakKey) == ["vpip_high", "af_low"])
        let vpip = try history.export(for: .init(id: "all", kind: .period, start: day, end: last)).stats.first { $0.id == "vpip" }?.value
        #expect(previous.first?.valueThen == vpip)
        #expect(previous.first?.date == last)
    }

    @Test func manifestoPadraoEhDeterministicoEValido() throws {
        let manifest = Self.history.defaultManifest()
        #expect(manifest == Self.history.defaultManifest())
        #expect(manifest.entries.count <= 10)
        #expect(Set(manifest.entries.map(\.id)).count == manifest.entries.count)
        #expect(manifest.entries.contains { $0.id == "period-30d" } && manifest.entries.contains { $0.id == "last-10k" })
        for entry in manifest.entries { _ = try Self.history.export(for: entry) }
        let data = try JSONEncoder().encode(manifest)
        #expect(try JSONDecoder().decode(CoachEval.Manifest.self, from: data) == manifest)
    }

    @Test func corpoDoLoteSemStreamNemFallback() throws {
        let export = CoachTests.export(keyHands: Array(CoachTests.hands.prefix(2)))
        let body = try AnthropicBatches.batchBody(requests: [("a", export.jsonString(), .portuguese), ("b", export.jsonString(), .english)])
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let requests = try #require(object["requests"] as? [[String: Any]])
        #expect(requests.map { $0["custom_id"] as? String } == ["a", "b"])
        let params = try #require(requests[0]["params"] as? [String: Any])
        #expect(params["stream"] == nil && params["fallbacks"] == nil)
        #expect(params["model"] as? String == AnthropicMessages.model)
        #expect((params["output_config"] as? [String: Any])?["format"] != nil)
        let english = try #require(((requests[1]["params"] as? [String: Any])?["messages"] as? [[String: Any]])?.first?["content"] as? String)
        #expect(english.contains(CoachLanguage.english.instruction))
        #expect(AnthropicBatches.headers(apiKey: "k")["anthropic-beta"] == nil)
        #expect(params["max_tokens"] as? Int == 32_000)
        let small = try AnthropicBatches.batchBody(requests: [("a", export.jsonString(), .portuguese)], maxTokens: 8_000)
        let smallParams = try #require(((try JSONSerialization.jsonObject(with: small) as? [String: Any])?["requests"] as? [[String: Any]])?.first?["params"] as? [String: Any])
        #expect(smallParams["max_tokens"] as? Int == 8_000)
    }

    @Test func resultadosERelatorio() throws {
        let export = CoachTests.export(keyHands: Array(CoachTests.hands.prefix(3)))
        let known = export.keyHands[0].id
        let advice = #"{"summary":"s","sampleWarning":"w","resultVsLuck":"r","leaks":[{"title":"t","leakKey":"other","priority":1,"evidence":"e","fix":"f","handIDs":["\#(known)","HD999"]}],"strengths":[],"handNotes":[{"handID":"\#(known)","verdict":"good","note":"n"}],"nextSessionPlan":["a","b"]}"#
        func line(_ id: String, _ message: [String: Any]) throws -> String {
            let object: [String: Any] = ["custom_id": id, "result": ["type": "succeeded", "message": message]]
            return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
        }
        let usage: [String: Any] = ["input_tokens": 1_000, "output_tokens": 2_000, "cache_read_input_tokens": 3_000]
        let jsonl = try [
            line("ok", ["stop_reason": "end_turn", "usage": usage,
                        "content": [["type": "thinking", "thinking": ""], ["type": "text", "text": advice]]]),
            line("refused", ["stop_reason": "refusal", "stop_details": ["category": "cyber"], "content": [[String: Any]]()]),
            line("junk", ["stop_reason": "end_turn", "content": [["type": "text", "text": "{}"]]]),
            #"{"custom_id":"err","result":{"type":"errored","error":{"type":"error","error":{"type":"invalid_request_error","message":"bad"}}}}"#,
            line("cut", ["stop_reason": "max_tokens", "content": [["type": "thinking", "thinking": ""]]]),
            line("blank", ["stop_reason": "end_turn", "content": [["type": "text", "text": Self.blankAdvice]]]),
        ].joined(separator: "\n")
        let outcomes = AnthropicBatches.parseResults(jsonl)
        #expect(outcomes.count == 6)
        #expect(outcomes[1].kind == .refusal("cyber"))
        #expect(outcomes[2].kind == .failed("resposta fora do schema"))
        #expect(outcomes[3].kind == .failed("errored: bad"))
        #expect(outcomes[4].kind == .truncated)
        #expect(outcomes[5].kind == .blank)

        var report = CoachEval.Report()
        for outcome in outcomes { report.add(outcome, export: export) }
        #expect(report.requests == 6 && report.decoded == 1 && report.refusals == 1 && report.failures == 2)
        #expect(report.truncated == 1 && report.blank == 1)
        #expect(report.citedHands == 3 && report.validCitedHands == 2)
        #expect(report.leaks == 1 && report.uncertainLeaks == 0)
        // (1000×4 + 3000×0,2 + 2000×20) / 1M / 2
        #expect(abs(report.costUSD - 0.0223) < 1e-9)
        #expect(report.table(comparedTo: report).contains("Leaks confirmados"))
    }

    static let blankAdvice = #"{"handNotes":[],"leaks":[],"nextSessionPlan":[],"resultVsLuck":"","sampleWarning":"","strengths":[],"summary":""}"#

    @Test func respostaVaziaViraErroNoApp() throws {
        var stream = AnthropicMessages.StreamAccumulator()
        let text = try String(decoding: JSONSerialization.data(withJSONObject: ["type": "content_block_delta", "index": 0,
            "delta": ["type": "text_delta", "text": Self.blankAdvice]]), as: UTF8.self)
        stream.consume(line: #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#)
        stream.consume(line: "data: " + text)
        stream.consume(line: #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#)
        #expect(stream.advice() == .failure(.emptyResponse))
        #expect(try JSONDecoder().decode(CoachAdvice.self, from: Data(Self.blankAdvice.utf8)).isBlank)
        #expect(try !JSONDecoder().decode(CoachAdvice.self, from: Data(CoachTests.sampleAdvice.utf8)).isBlank)
    }

    /// Caso real da eval v3 (session-luck): passa no `minItems` com um leak e um item de plano vazios.
    static let disguisedBlankAdvice = #"""
    {"handNotes":[],"leaks":[{"evidence":"","fix":"","handIDs":[],"leakKey":"other","priority":1,"title":""}],
     "nextSessionPlan":[""],"resultVsLuck":"","sampleWarning":"","strengths":[],"summary":""}
    """#

    @Test func respostaVaziaDisfarcadaContaComoVazia() throws {
        let decode = { (json: String) in try JSONDecoder().decode(CoachAdvice.self, from: Data(json.utf8)) }
        #expect(try decode(Self.disguisedBlankAdvice).isBlank)
        // Resumo preenchido não basta: sem leak com título ou sem plano com texto ainda é vazia.
        let summaryOnly = Self.disguisedBlankAdvice.replacingOccurrences(of: #""summary":"""#, with: #""summary":"Sessão ok""#)
        #expect(try decode(summaryOnly).isBlank)
        let summaryAndLeak = summaryOnly.replacingOccurrences(of: #""title":"""#, with: #""title":"Limp no SB""#)
        #expect(try decode(summaryAndLeak).isBlank)
        let full = summaryAndLeak.replacingOccurrences(of: #""nextSessionPlan":[""]"#, with: #""nextSessionPlan":["  ","Abrir SB"]"#)
        #expect(try !decode(full).isBlank)

        let line = try String(decoding: JSONSerialization.data(withJSONObject: ["custom_id": "x", "result": ["type": "succeeded",
            "message": ["stop_reason": "end_turn", "content": [["type": "text", "text": Self.disguisedBlankAdvice]]]]]), as: UTF8.self)
        #expect(AnthropicBatches.parseResults(line).first?.kind == .blank)
    }

    /// `pattern` nos textos deixou o schema complexo demais para a API (400 "Schema is too complex" em todos os
    /// pedidos). Este teste impede que ele volte sem uma rodada de eval que prove que a API aceita.
    @Test func schemaSemPatternNemMinLength() {
        #expect(!CoachAdvice.jsonSchema.contains("\"pattern\""))
        #expect(!CoachAdvice.jsonSchema.contains("\"minLength\""))
    }

    @Test func soRepeteRespostaVaziaUmaVez() {
        #expect(AnthropicMessages.shouldRetry(after: .emptyResponse, attempt: 1))
        #expect(!AnthropicMessages.shouldRetry(after: .emptyResponse, attempt: 2))
        #expect(!AnthropicMessages.shouldRetry(after: .truncated, attempt: 1))
        #expect(!AnthropicMessages.shouldRetry(after: .refusal(category: "cyber"), attempt: 1))
        #expect(!AnthropicMessages.shouldRetry(after: .api(type: "overloaded_error", message: ""), attempt: 1))
    }

    @Test func custoSomaAsTentativas() {
        var first = AnthropicMessages.Usage()
        first.inputTokens = 1000; first.outputTokens = 2000; first.cacheWriteTokens = 3000
        var second = AnthropicMessages.Usage()
        second.inputTokens = 1000; second.outputTokens = 500; second.cacheReadTokens = 3000
        let total = first + second
        #expect(total.inputTokens == 2000 && total.outputTokens == 2500)
        #expect(total.cacheReadTokens == 3000 && total.cacheWriteTokens == 3000)
        #expect(abs(total.estimatedCostUSD - (first.estimatedCostUSD + second.estimatedCostUSD)) < 1e-12)
    }
}
