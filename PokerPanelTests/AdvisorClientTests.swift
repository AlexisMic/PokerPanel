import Foundation
import PokerCore
import Testing
@testable import PokerPanel

/// Respostas da API em sequência, para o `AdvisorClient` sem rede.
final class StubAPIProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var bodies: [String] = []
    nonisolated(unsafe) static var requests = 0
    private static let lock = NSLock()

    static func next() -> String {
        lock.lock()
        defer { lock.unlock() }
        requests += 1
        return bodies.isEmpty ? "" : bodies.removeFirst()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let body = Self.next()
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["content-type": "text/event-stream"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// Retentativa da resposta vazia. Serializado: o stub é estado global.
@Suite("Coach: nova tentativa na resposta vazia", .serialized)
struct AdvisorClientTests {
    static let disguisedBlank = #"""
    {"handNotes":[],"leaks":[{"evidence":"","fix":"","handIDs":[],"leakKey":"other","priority":1,"title":""}],\#
    "nextSessionPlan":[""],"resultVsLuck":"","sampleWarning":"","strengths":[],"summary":""}
    """#
    static let good = #"""
    {"summary":"Sessão ok","sampleWarning":"","resultVsLuck":"r","leaks":[{"title":"Steal baixo","leakKey":"steal_low",\#
    "priority":1,"evidence":"e","fix":"f","handIDs":[]}],"strengths":[],"handNotes":[],"nextSessionPlan":["Abrir mais no BTN"]}
    """#

    /// Stream SSE com o texto e o uso de tokens.
    static func stream(_ text: String, output: Int, stop: String = "end_turn") throws -> String {
        func line(_ object: [String: Any]) throws -> String {
            "data: " + String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
        }
        return try [
            line(["type": "message_start", "message": ["usage": ["input_tokens": 1000, "output_tokens": 1]]]),
            line(["type": "content_block_start", "index": 0, "content_block": ["type": "text", "text": ""]]),
            line(["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": text]]),
            line(["type": "message_delta", "delta": ["stop_reason": stop], "usage": ["output_tokens": output]]),
            line(["type": "message_stop"]),
        ].joined(separator: "\n\n") + "\n\n"
    }

    static func client(_ bodies: [String]) -> AdvisorClient {
        StubAPIProtocol.bodies = bodies
        StubAPIProtocol.requests = 0
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubAPIProtocol.self]
        return AdvisorClient(session: URLSession(configuration: configuration))
    }

    @Test func vaziaDisfarcadaRepeteUmaVezESomaOCusto() async throws {
        let client = Self.client([try Self.stream(Self.disguisedBlank, output: 4_000), try Self.stream(Self.good, output: 8_000)])
        let outcome = try await client.advise(exportJSON: "{}", apiKey: "k")
        #expect(StubAPIProtocol.requests == 2)
        #expect(outcome.advice.leaks.first?.title == "Steal baixo")
        #expect(outcome.usage.outputTokens == 12_000)
        #expect(outcome.usage.inputTokens == 2_000)
    }

    @Test func duasVaziasViramErroSemTerceiraTentativa() async throws {
        let client = Self.client([try Self.stream(Self.disguisedBlank, output: 4_000), try Self.stream(Self.disguisedBlank, output: 4_000),
                                  try Self.stream(Self.good, output: 8_000)])
        await #expect(throws: AdvisorClient.AdvisorError.self) {
            try await client.advise(exportJSON: "{}", apiKey: "k")
        }
        #expect(StubAPIProtocol.requests == 2)
    }

    @Test func respostaBoaNaoRepete() async throws {
        let client = Self.client([try Self.stream(Self.good, output: 8_000)])
        let outcome = try await client.advise(exportJSON: "{}", apiKey: "k")
        #expect(StubAPIProtocol.requests == 1)
        #expect(outcome.usage.outputTokens == 8_000)
    }

    @Test func cortadaNaoRepete() async throws {
        let client = Self.client([try Self.stream("{\"summary\":\"meio", output: 32_000, stop: "max_tokens"),
                                  try Self.stream(Self.good, output: 8_000)])
        await #expect(throws: AdvisorClient.AdvisorError.self) {
            try await client.advise(exportJSON: "{}", apiKey: "k")
        }
        #expect(StubAPIProtocol.requests == 1)
    }
}
