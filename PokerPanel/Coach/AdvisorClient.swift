import Foundation
import PokerCore

/// Chama a API de Messages com streaming e devolve o conselho estruturado.
actor AdvisorClient {
    struct Outcome: Sendable {
        let advice: CoachAdvice
        let usage: AnthropicMessages.Usage
    }

    enum AdvisorError: Error, LocalizedError {
        case missingKey
        case http(String)
        case stream(AnthropicMessages.StreamError)

        var errorDescription: String? {
            switch self {
            case .missingKey: "Configure a chave da API em Ajustes (⌘,)."
            case let .http(message): message
            case let .stream(error):
                switch error {
                case let .api(type, message): "A API devolveu \(type): \(message)"
                case let .refusal(category): "O modelo recusou a análise" + (category.map { " (\($0))" } ?? "") + "."
                case .truncated: "A resposta foi cortada pelo limite de tokens. Tente um período menor."
                case .emptyResponse: "A resposta veio vazia ou fora do formato esperado."
                }
            }
        }
    }

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// - Parameter progress: caracteres recebidos até agora (para a UI mostrar que está andando).
    func advise(exportJSON: String, apiKey: String?, progress: (@Sendable (Int) -> Void)? = nil) async throws -> Outcome {
        guard let apiKey, !apiKey.isEmpty else { throw AdvisorError.missingKey }
        var request = URLRequest(url: AnthropicMessages.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        for (field, value) in AnthropicMessages.headers(apiKey: apiKey) { request.setValue(value, forHTTPHeaderField: field) }
        request.httpBody = try AnthropicMessages.coachRequestBody(exportJSON: exportJSON)

        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var body = Data()
            for try await byte in bytes { body.append(byte) }
            throw AdvisorError.http(AnthropicMessages.errorMessage(status: status, body: body))
        }

        var accumulator = AnthropicMessages.StreamAccumulator()
        var lastReported = 0
        for try await line in bytes.lines {
            try Task.checkCancellation()
            accumulator.consume(line: line)
            if accumulator.text.count - lastReported >= 200 {
                lastReported = accumulator.text.count
                progress?(lastReported)
            }
            if accumulator.isFinished { break }
        }
        switch accumulator.advice() {
        case let .success(advice): return Outcome(advice: advice, usage: accumulator.usage)
        case let .failure(error): throw AdvisorError.stream(error)
        }
    }
}
