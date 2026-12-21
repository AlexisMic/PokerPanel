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
        case http(status: Int, detail: String)
        case stream(AnthropicMessages.StreamError)

        var errorDescription: String? {
            switch self {
            case .missingKey: String(localized: "Set the API key in Settings (⌘,).")
            case let .http(status, detail):
                switch status {
                case 401: String(localized: "Invalid API key (401). Check it in Settings.")
                case 403: String(localized: "The key isn't allowed to use this model (403). \(detail)")
                case 429: String(localized: "Rate limit reached (429). Try again in a few seconds.")
                case 529: String(localized: "The API is overloaded (529). Try again in a moment.")
                case 400: String(localized: "Request rejected (400): \(detail)")
                default: String(localized: "API error \(status). \(detail)")
                }
            case let .stream(error):
                switch error {
                case let .api(type, message): String(localized: "The API returned \(type): \(message)")
                case let .refusal(category): category.map { String(localized: "The model declined the analysis (\($0)).") }
                    ?? String(localized: "The model declined the analysis.")
                case .truncated: String(localized: "The response was cut off by the token limit. Try a shorter period.")
                case .emptyResponse: String(localized: "The response was empty or not in the expected format.")
                }
            }
        }
    }

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Pede a análise e repete uma vez se a resposta vier vazia (`AnthropicMessages.shouldRetry`).
    /// O custo devolvido soma as tentativas.
    /// - Parameter progress: caracteres recebidos até agora na tentativa atual (para a UI mostrar que está andando).
    func advise(exportJSON: String, apiKey: String?, progress: (@Sendable (Int) -> Void)? = nil) async throws -> Outcome {
        guard let apiKey, !apiKey.isEmpty else { throw AdvisorError.missingKey }
        var usage = AnthropicMessages.Usage()
        var attempt = 1
        while true {
            let (result, attemptUsage) = try await requestOnce(exportJSON: exportJSON, apiKey: apiKey, progress: progress)
            usage = usage + attemptUsage
            switch result {
            case let .success(advice):
                return Outcome(advice: advice, usage: usage)
            case let .failure(error) where AnthropicMessages.shouldRetry(after: error, attempt: attempt):
                attempt += 1
                progress?(0)
            case let .failure(error):
                throw AdvisorError.stream(error)
            }
        }
    }

    private func requestOnce(exportJSON: String, apiKey: String,
                             progress: (@Sendable (Int) -> Void)?) async throws
        -> (Result<CoachAdvice, AnthropicMessages.StreamError>, AnthropicMessages.Usage) {
        var request = URLRequest(url: AnthropicMessages.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        for (field, value) in AnthropicMessages.headers(apiKey: apiKey) { request.setValue(value, forHTTPHeaderField: field) }
        request.httpBody = try AnthropicMessages.coachRequestBody(exportJSON: exportJSON, language: .current)

        let (bytes, response) = try await session.bytes(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var body = Data()
            for try await byte in bytes { body.append(byte) }
            throw AdvisorError.http(status: status, detail: AnthropicMessages.errorDetail(body: body))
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
        return (accumulator.advice(), accumulator.usage)
    }
}

extension CoachLanguage {
    /// Idioma em que o app está rodando (en ou pt-BR), para o coach responder no mesmo.
    static var current: CoachLanguage {
        CoachLanguage(preferredLocalizations: Bundle.main.preferredLocalizations)
    }
}
