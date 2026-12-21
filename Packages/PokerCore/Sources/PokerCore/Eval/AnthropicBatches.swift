import Foundation

/// Message Batches API (`/v1/messages/batches`) em HTTP puro: montagem do lote e leitura dos resultados.
/// Sem rede aqui; quem chama (ggtool) faz as requisições. Lote custa metade do preço normal por token.
public enum AnthropicBatches {
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages/batches")!

    /// Lote não aceita `stream` nem `fallbacks`, então sem o header do fallback.
    public static func headers(apiKey: String) -> [String: String] {
        ["content-type": "application/json", "x-api-key": apiKey, "anthropic-version": AnthropicMessages.apiVersion]
    }

    /// Um pedido do lote por export, com o mesmo corpo do app menos `stream` e `fallbacks`.
    public static func batchBody(requests: [(customID: String, exportJSON: String, language: CoachLanguage)],
                                 effort: String = "high", maxTokens: Int? = nil) throws -> Data {
        let items: [[String: Any]] = try requests.map { request in
            let body = try AnthropicMessages.coachRequestBody(exportJSON: request.exportJSON, language: request.language, effort: effort)
            guard var params = try JSONSerialization.jsonObject(with: body) as? [String: Any] else { return [:] }
            params.removeValue(forKey: "stream")
            params.removeValue(forKey: "fallbacks")
            if let maxTokens { params["max_tokens"] = maxTokens }
            return ["custom_id": request.customID, "params": params]
        }
        return try JSONSerialization.data(withJSONObject: ["requests": items], options: [.sortedKeys])
    }

    /// Estado do lote (`GET /v1/messages/batches/{id}`).
    public struct Status: Decodable, Sendable {
        public struct Counts: Decodable, Sendable {
            public let processing: Int
            public let succeeded: Int
            public let errored: Int
            public let canceled: Int
            public let expired: Int
        }

        public let id: String
        /// in_progress, canceling ou ended.
        public let processingStatus: String
        public let requestCounts: Counts
        public let resultsURL: String?

        enum CodingKeys: String, CodingKey {
            case id
            case processingStatus = "processing_status"
            case requestCounts = "request_counts"
            case resultsURL = "results_url"
        }

        public var isEnded: Bool { processingStatus == "ended" }
    }

    /// Resultado de um pedido do lote.
    public struct Outcome: Sendable {
        public enum Kind: Sendable, Equatable {
            case advice(CoachAdvice)
            case refusal(String?)
            case truncated
            /// Passa no schema, mas com resumo, leaks e plano vazios (o app mostra erro).
            case blank
            /// Erro da API, pedido cancelado/expirado ou resposta que não decodifica no schema.
            case failed(String)
        }

        public let customID: String
        public let kind: Kind
        public let usage: AnthropicMessages.Usage
        /// Texto bruto da resposta, para guardar junto.
        public let text: String
    }

    /// Lê o JSONL de `results_url`. Resultados vêm em qualquer ordem: use `customID`.
    public static func parseResults(_ jsonl: String) -> [Outcome] {
        jsonl.split(whereSeparator: \.isNewline).compactMap { line in
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let customID = object["custom_id"] as? String,
                  let result = object["result"] as? [String: Any], let type = result["type"] as? String else { return nil }
            guard type == "succeeded", let message = result["message"] as? [String: Any] else {
                let error = ((result["error"] as? [String: Any])?["error"] as? [String: Any])?["message"] as? String
                return Outcome(customID: customID, kind: .failed(error.map { "\(type): \($0)" } ?? type), usage: .init(), text: "")
            }
            var usage = AnthropicMessages.Usage()
            if let u = message["usage"] as? [String: Any] {
                usage.inputTokens = u["input_tokens"] as? Int ?? 0
                usage.outputTokens = u["output_tokens"] as? Int ?? 0
                usage.cacheReadTokens = u["cache_read_input_tokens"] as? Int ?? 0
                usage.cacheWriteTokens = u["cache_creation_input_tokens"] as? Int ?? 0
            }
            let blocks = message["content"] as? [[String: Any]] ?? []
            let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
            let kind: Outcome.Kind
            switch message["stop_reason"] as? String {
            case "refusal": kind = .refusal((message["stop_details"] as? [String: Any])?["category"] as? String)
            case "max_tokens": kind = .truncated
            default:
                if let advice = try? JSONDecoder().decode(CoachAdvice.self, from: Data(text.utf8)) {
                    kind = advice.isBlank ? .blank : .advice(advice)
                } else {
                    kind = .failed("resposta fora do schema")
                }
            }
            return Outcome(customID: customID, kind: kind, usage: usage, text: text)
        }
    }
}

extension AnthropicMessages.Usage {
    /// Custo em lote: metade do preço normal.
    public var estimatedBatchCostUSD: Double { estimatedCostUSD / 2 }
}

extension CoachEval {
    // MARK: Métricas

    /// Métricas de uma rodada, a partir das respostas e dos exports que as geraram.
    public struct Report: Codable, Hashable, Sendable {
        public var requests = 0
        public var decoded = 0
        public var refusals = 0
        /// Erros da API e respostas fora do schema.
        public var failures = 0
        /// Cortadas no `max_tokens`.
        public var truncated = 0
        /// No schema, mas vazias.
        public var blank = 0
        public var citedHands = 0
        public var validCitedHands = 0
        public var leaks = 0
        public var uncertainLeaks = 0
        public var statInRange = 0
        public var oppositeSide = 0
        public var statMissing = 0
        public var newFromSingleSession = 0
        public var lowSampleLeaks = 0
        public var numbersNotFound = 0
        public var shapeWarnings = 0
        /// Respostas úteis sem nenhuma nota de mão válida, com mãos-chave no export.
        public var withoutHandNotes = 0
        /// Notas de mão que contradizem o fato pré-flop (schema 3).
        public var notesContradictingRange = 0
        public var costUSD = 0.0
        public var outputTokens = 0

        public init() {}

        public var decodedRate: Double { requests > 0 ? Double(decoded) / Double(requests) : 0 }
        public var validHandRate: Double { citedHands > 0 ? Double(validCitedHands) / Double(citedHands) : 1 }
        public var confirmedLeakRate: Double { leaks > 0 ? Double(leaks - uncertainLeaks) / Double(leaks) : 1 }
        public var meanCostUSD: Double { requests > 0 ? costUSD / Double(requests) : 0 }

        /// Soma uma resposta.
        public mutating func add(_ outcome: AnthropicBatches.Outcome, export: CoachExport?) {
            requests += 1
            costUSD += outcome.usage.estimatedBatchCostUSD
            outputTokens += outcome.usage.outputTokens
            switch outcome.kind {
            case .refusal: refusals += 1
            case .truncated: truncated += 1
            case .blank: blank += 1
            case .failed: failures += 1
            case let .advice(advice):
                decoded += 1
                guard let export else { return }
                let check = CoachVerifier.verify(advice, export: export)
                for leak in check.leakChecks {
                    leaks += 1
                    citedHands += leak.validHandIDs.count + leak.unknownHandIDs.count
                    validCitedHands += leak.validHandIDs.count
                    if leak.isUncertain { uncertainLeaks += 1 }
                    if leak.lowSample != nil { lowSampleLeaks += 1 }
                    for issue in leak.issues {
                        switch issue {
                        case .statInRange: statInRange += 1
                        case .oppositeSide: oppositeSide += 1
                        case .statMissing: statMissing += 1
                        case .newFromSingleSession: newFromSingleSession += 1
                        }
                    }
                }
                citedHands += advice.handNotes.count
                validCitedHands += check.validHandNotes.count
                notesContradictingRange += check.contradictedNoteIDs.count
                for warning in check.warnings {
                    switch warning {
                    case let .numbersNotFound(numbers): numbersNotFound += numbers.count
                    case .droppedHandNotes: break // já contado em citedHands
                    case .noHandNotes: withoutHandNotes += 1
                    case .tooManyLeaks, .priorities, .planSize: shapeWarnings += 1
                    }
                }
            }
        }

        /// Tabela em texto, com a rodada de comparação ao lado quando houver.
        public func table(comparedTo baseline: Report? = nil, labels: (String, String) = ("atual", "base")) -> String {
            func pct(_ value: Double) -> String { String(format: "%.0f%%", value * 100) }
            func usd(_ value: Double) -> String { String(format: "US$ %.3f", value) }
            let rows: [(String, (Report) -> String)] = [
                ("Respostas", { "\($0.requests)" }),
                ("Respostas úteis", { "\($0.decoded) (\(pct($0.decodedRate)))" }),
                ("Cortadas (max_tokens)", { "\($0.truncated)" }),
                ("Vazias", { "\($0.blank)" }),
                ("Recusas / falhas", { "\($0.refusals) / \($0.failures)" }),
                ("Mãos citadas que existem", { "\($0.validCitedHands)/\($0.citedHands) (\(pct($0.validHandRate)))" }),
                ("Respostas sem nota de mão", { "\($0.withoutHandNotes)" }),
                ("Leaks confirmados", { "\($0.leaks - $0.uncertainLeaks)/\($0.leaks) (\(pct($0.confirmedLeakRate)))" }),
                ("  stat dentro da faixa", { "\($0.statInRange)" }),
                ("  lado oposto", { "\($0.oppositeSide)" }),
                ("  sem valor", { "\($0.statMissing)" }),
                ("  novo de uma sessão", { "\($0.newFromSingleSession)" }),
                ("Leaks com amostra pequena", { "\($0.lowSampleLeaks)" }),
                ("Números fora do export", { "\($0.numbersNotFound)" }),
                ("Avisos de forma", { "\($0.shapeWarnings)" }),
                ("Notas contra o range", { "\($0.notesContradictingRange)" }),
                ("Custo total (lote)", { usd($0.costUSD) }),
                ("Custo médio", { usd($0.meanCostUSD) }),
                ("Tokens de saída", { "\($0.outputTokens)" }),
            ]
            let width = rows.map(\.0.count).max() ?? 0
            var lines = [String]()
            let header = "Métrica".padding(toLength: width, withPad: " ", startingAt: 0) + "  " + labels.0
                + (baseline != nil ? "  |  " + labels.1 : "")
            lines.append(header)
            for (name, value) in rows {
                var line = name.padding(toLength: width, withPad: " ", startingAt: 0) + "  " + value(self)
                if let baseline { line += "  |  " + value(baseline) }
                lines.append(line)
            }
            return lines.joined(separator: "\n")
        }
    }
}
