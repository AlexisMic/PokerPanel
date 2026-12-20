import Foundation

/// Montagem da requisição e leitura do stream SSE da API de Messages da Anthropic.
/// Sem SDK oficial em Swift: HTTP puro (`POST /v1/messages`), testável sem rede.
public enum AnthropicMessages {
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    public static let apiVersion = "2026-10-21"
    public static let model = "claude-opus-5-5"
    /// Em recusa do classificador de segurança, a API refaz a chamada num modelo de fallback.
    public static let fallbackBeta = "server-side-fallback-2026-07-01"

    public static func headers(apiKey: String) -> [String: String] {
        [
            "content-type": "application/json",
            "x-api-key": apiKey,
            "anthropic-version": apiVersion,
            "anthropic-beta": fallbackBeta,
        ]
    }

    /// Corpo da requisição do coach: system em cache, saída estruturada, streaming e fallback.
    public static func coachRequestBody(exportJSON: String, model: String = model, effort: String = "high") throws -> Data {
        let schema = try JSONSerialization.jsonObject(with: Data(CoachAdvice.jsonSchema.utf8))
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 32_000,
            "stream": true,
            "system": [["type": "text", "text": CoachPrompt.system, "cache_control": ["type": "ephemeral"]]],
            "messages": [["role": "user", "content": CoachPrompt.userMessage(exportJSON: exportJSON)]],
            "output_config": ["effort": effort, "format": ["type": "json_schema", "schema": schema]],
            "fallbacks": "default",
        ]
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    public struct Usage: Hashable, Sendable {
        public var inputTokens = 0
        public var outputTokens = 0
        public var cacheReadTokens = 0
        public var cacheWriteTokens = 0

        /// Custo em US$ com os preços do Opus 5.5 (US$ 4 / 20 por milhão; cache: leitura 0,20, escrita 1,25×).
        public var estimatedCostUSD: Double {
            (Double(inputTokens) * 4 + Double(cacheWriteTokens) * 5 + Double(cacheReadTokens) * 0.2
                + Double(outputTokens) * 20) / 1_000_000
        }
    }

    public enum StreamError: Error, Hashable, Sendable {
        case api(type: String, message: String)
        case refusal(category: String?)
        case truncated
        case emptyResponse
    }

    /// Acumula os eventos do stream. Alimente com cada linha (`data: {...}`); ignore o resto.
    public struct StreamAccumulator: Sendable {
        public private(set) var text = ""
        public private(set) var stopReason: String?
        public private(set) var usage = Usage()
        public private(set) var error: StreamError?
        public private(set) var refusalCategory: String?
        private var textBlocks = Set<Int>()

        public init() {}

        public var isFinished: Bool { stopReason != nil || error != nil }

        public mutating func consume(line: String) {
            guard line.hasPrefix("data:") else { return }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let data = payload.data(using: .utf8),
                  let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = event["type"] as? String
            else { return }

            switch type {
            case "message_start":
                if let message = event["message"] as? [String: Any], let usage = message["usage"] as? [String: Any] {
                    apply(usage: usage)
                }
            case "content_block_start":
                if let index = event["index"] as? Int, let block = event["content_block"] as? [String: Any],
                   block["type"] as? String == "text" {
                    textBlocks.insert(index)
                    if let initial = block["text"] as? String { text += initial }
                }
            case "content_block_delta":
                if let index = event["index"] as? Int, textBlocks.contains(index),
                   let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                   let chunk = delta["text"] as? String {
                    text += chunk
                }
            case "message_delta":
                if let delta = event["delta"] as? [String: Any] {
                    stopReason = delta["stop_reason"] as? String
                    if let details = delta["stop_details"] as? [String: Any] {
                        refusalCategory = details["category"] as? String
                    }
                }
                if let usage = event["usage"] as? [String: Any] { apply(usage: usage) }
            case "error":
                let info = event["error"] as? [String: Any]
                error = .api(type: info?["type"] as? String ?? "error", message: info?["message"] as? String ?? "")
            default:
                break // ping, content_block_stop, message_stop, blocos de thinking e de fallback
            }
        }

        private mutating func apply(usage dict: [String: Any]) {
            if let v = dict["input_tokens"] as? Int { usage.inputTokens = v }
            if let v = dict["output_tokens"] as? Int { usage.outputTokens = v }
            if let v = dict["cache_read_input_tokens"] as? Int { usage.cacheReadTokens = v }
            if let v = dict["cache_creation_input_tokens"] as? Int { usage.cacheWriteTokens = v }
        }

        /// Resultado final: o JSON do coach decodificado, ou o erro.
        public func advice() -> Result<CoachAdvice, StreamError> {
            if let error { return .failure(error) }
            switch stopReason {
            case "refusal": return .failure(.refusal(category: refusalCategory))
            case "max_tokens": return .failure(.truncated)
            default: break
            }
            guard let data = text.data(using: .utf8), !text.isEmpty,
                  let advice = try? JSONDecoder().decode(CoachAdvice.self, from: data)
            else { return .failure(.emptyResponse) }
            return .success(advice)
        }
    }

    /// Mensagem de erro de uma resposta HTTP não-200 (`{"type":"error","error":{...}}`).
    public static func errorMessage(status: Int, body: Data) -> String {
        let info = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["error"] as? [String: Any]
        let message = info?["message"] as? String ?? ""
        switch status {
        case 401: return "Chave da API inválida (401). Confira em Ajustes."
        case 403: return "Chave sem permissão para este modelo (403). \(message)"
        case 429: return "Limite de requisições atingido (429). Tente de novo em alguns segundos."
        case 529: return "API sobrecarregada (529). Tente de novo em instantes."
        case 400: return "Requisição recusada (400): \(message)"
        default: return "Erro \(status) da API. \(message)"
        }
    }
}
