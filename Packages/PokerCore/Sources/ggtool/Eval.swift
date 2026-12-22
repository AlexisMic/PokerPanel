import Foundation
import PokerCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// `ggtool eval`: conjunto de avaliação do coach (exports congelados, lote na API, métricas do verificador).
enum EvalCommand {
    static let usage = """
    uso:
      ggtool eval manifest --out <manifest.json> <histórico...>
          escolhe 10 sessões/períodos do histórico (editável depois)
      ggtool eval build --manifest <manifest.json> --dir <pasta> <histórico...>
          gera <pasta>/exports/<id>.json com o mesmo export que o app manda ao coach
      ggtool eval run --dir <pasta> --tag <nome> [--effort high] [--max-tokens 32000] [--dry-run]
          manda os exports num lote (ANTHROPIC_API_KEY), espera terminar e grava <pasta>/runs/<nome>/
          --dry-run só grava o corpo do lote, sem chamar a API
      ggtool eval fetch --dir <pasta> --tag <nome>
          retoma a espera de um lote já enviado
      ggtool eval report --dir <pasta> --tag <nome> [--compare <nome>]
          métricas do verificador (e a comparação com outra rodada)
      pbpaste | ggtool eval key        (macOS)
          guarda a chave da API no Keychain; run e fetch a usam quando ANTHROPIC_API_KEY não está definida
      ggtool eval key --delete
          apaga a chave do Keychain
    """

    static func run(_ arguments: [String]) async -> Int32 {
        guard let sub = arguments.first else { print(usage); return 2 }
        let options = Options(Array(arguments.dropFirst()))
        do {
            switch sub {
            case "manifest": try manifest(options)
            case "build": try build(options)
            case "run": try await send(options)
            case "fetch": try await fetch(options)
            case "report": try report(options)
            case "key": try storeKey(options)
            default: print(usage); return 2
            }
            return 0
        } catch {
            print("erro: \(error)")
            return 1
        }
    }

    struct Options {
        var values: [String: String] = [:]
        var flags: Set<String> = []
        var paths: [String] = []

        init(_ arguments: [String]) {
            var iterator = arguments.makeIterator()
            while let argument = iterator.next() {
                if argument.hasPrefix("--") {
                    let name = String(argument.dropFirst(2))
                    if ["dry-run", "delete"].contains(name) { flags.insert(name) } else { values[name] = iterator.next() }
                } else {
                    paths.append(argument)
                }
            }
        }

        func required(_ name: String) throws -> String {
            guard let value = values[name] else { throw Failure("falta --\(name)") }
            return value
        }
    }

    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    // MARK: Histórico

    static func loadHistory(_ paths: [String]) throws -> CoachEval.History {
        guard !paths.isEmpty else { throw Failure("informe a pasta ou os arquivos do histórico") }
        let parser = GGParser(options: .init(timeZone: .current))
        var hands: [ParsedHand] = []
        for path in paths {
            for file in textFiles(path) {
                guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
                hands += parser.parse(text).hands
            }
        }
        let history = CoachEval.History(hands: hands)
        print("histórico: \(history.hands.count) mãos, \(history.sessions.count) sessões")
        return history
    }

    static func textFiles(_ path: String) -> [URL] {
        let url = URL(fileURLWithPath: path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { return [] }
        guard isDirectory.boolValue else { return [url] }
        let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)
        var files: [URL] = []
        while let next = walker?.nextObject() as? URL {
            if next.pathExtension.lowercased() == "txt" { files.append(next) }
        }
        return files.sorted { $0.path < $1.path }
    }

    // MARK: JSON

    static func write<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(value).write(to: url)
    }

    static func read<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    // MARK: Comandos

    static func manifest(_ options: Options) throws {
        let out = URL(fileURLWithPath: try options.required("out"))
        let manifest = try loadHistory(options.paths).defaultManifest()
        try write(manifest, to: out)
        for entry in manifest.entries { print("\(entry.id): \(entry.note ?? "")") }
        print("\(manifest.entries.count) entradas em \(out.path)")
    }

    static func build(_ options: Options) throws {
        let manifest = try read(CoachEval.Manifest.self, from: URL(fileURLWithPath: try options.required("manifest")))
        let dir = URL(fileURLWithPath: try options.required("dir"))
        let history = try loadHistory(options.paths)
        try write(manifest, to: dir.appending(path: "manifest.json"))
        var analyses: [String: HandAnalysis] = [:]
        for entry in manifest.entries {
            // Duas passadas, como no app: a primeira escolhe as mãos-chave, a segunda leva a leitura delas.
            for id in try history.export(for: entry).keyHands.map(\.id) where analyses[id] == nil {
                analyses[id] = history.hand(id).map { HandAnalysis(hand: $0) }
            }
            let export = try history.export(for: entry, analyses: analyses)
            try write(export, to: dir.appending(path: "exports/\(entry.id).json"))
            print("\(entry.id): \(export.results.hands) mãos, \(export.keyHands.count) mãos-chave, \(export.keyHands.count { $0.decisions?.isEmpty == false }) com decisões lidas, \(export.jsonString().count) caracteres")
        }
    }

    static func runDir(_ options: Options) throws -> (dir: URL, run: URL) {
        let dir = URL(fileURLWithPath: try options.required("dir"))
        return (dir, dir.appending(path: "runs/\(try options.required("tag"))"))
    }

    static func exports(in dir: URL) throws -> [(entry: CoachEval.Entry, export: CoachExport)] {
        let manifest = try read(CoachEval.Manifest.self, from: dir.appending(path: "manifest.json"))
        return try manifest.entries.map { ($0, try read(CoachExport.self, from: dir.appending(path: "exports/\($0.id).json"))) }
    }

    static func send(_ options: Options) async throws {
        let (dir, run) = try runDir(options)
        let items = try exports(in: dir)
        let body = try AnthropicBatches.batchBody(
            requests: items.map { ($0.entry.id, $0.export.jsonString(), CoachLanguage(rawValue: $0.entry.language) ?? .portuguese) },
            effort: options.values["effort"] ?? "high",
            maxTokens: options.values["max-tokens"].flatMap(Int.init)
        )
        try FileManager.default.createDirectory(at: run, withIntermediateDirectories: true)
        try body.write(to: run.appending(path: "request.json"))
        if options.flags.contains("dry-run") {
            print("dry-run: \(items.count) pedidos, \(body.count) bytes em \(run.appending(path: "request.json").path)")
            return
        }
        guard FileManager.default.fileExists(atPath: run.appending(path: "batch.json").path) == false else {
            throw Failure("esta rodada já foi enviada; use eval fetch ou outra --tag")
        }
        let key = try apiKey()
        var request = URLRequest(url: AnthropicBatches.endpoint)
        request.httpMethod = "POST"
        request.httpBody = body
        for (name, value) in AnthropicBatches.headers(apiKey: key) { request.setValue(value, forHTTPHeaderField: name) }
        let data = try await call(request)
        try data.write(to: run.appending(path: "batch.json"))
        let status = try JSONDecoder().decode(AnthropicBatches.Status.self, from: data)
        print("lote \(status.id) enviado com \(items.count) pedidos")
        try await wait(for: status.id, run: run, key: key, items: items)
    }

    static func fetch(_ options: Options) async throws {
        let (dir, run) = try runDir(options)
        let status = try read(AnthropicBatches.Status.self, from: run.appending(path: "batch.json"))
        try await wait(for: status.id, run: run, key: try apiKey(), items: try exports(in: dir))
    }

    static func wait(for id: String, run: URL, key: String, items: [(entry: CoachEval.Entry, export: CoachExport)]) async throws {
        var status: AnthropicBatches.Status
        repeat {
            var request = URLRequest(url: AnthropicBatches.endpoint.appending(path: id))
            for (name, value) in AnthropicBatches.headers(apiKey: key) { request.setValue(value, forHTTPHeaderField: name) }
            status = try JSONDecoder().decode(AnthropicBatches.Status.self, from: try await call(request))
            let c = status.requestCounts
            print("\(Date().formatted(date: .omitted, time: .standard)) \(status.processingStatus): \(c.processing) processando, \(c.succeeded) ok, \(c.errored) com erro")
            if !status.isEnded { try await Task.sleep(for: .seconds(60)) }
        } while !status.isEnded
        guard let resultsURL = status.resultsURL.flatMap(URL.init(string:)) else { throw Failure("lote terminou sem results_url") }
        var request = URLRequest(url: resultsURL)
        for (name, value) in AnthropicBatches.headers(apiKey: key) { request.setValue(value, forHTTPHeaderField: name) }
        let jsonl = try await call(request)
        try jsonl.write(to: run.appending(path: "results.jsonl"))
        let outcomes = AnthropicBatches.parseResults(String(decoding: jsonl, as: UTF8.self))
        for outcome in outcomes where !outcome.text.isEmpty {
            try Data(outcome.text.utf8).write(to: run.appending(path: "\(outcome.customID).advice.json"))
        }
        print(summary(outcomes, items: items).table())
    }

    static func report(_ options: Options) throws {
        let (dir, run) = try runDir(options)
        let items = try exports(in: dir)
        let current = try runReport(run, items: items)
        if let other = options.values["compare"] {
            let baseline = try runReport(dir.appending(path: "runs/\(other)"), items: items)
            print(current.table(comparedTo: baseline, labels: (try options.required("tag"), other)))
        } else {
            print(current.table())
        }
    }

    static func runReport(_ run: URL, items: [(entry: CoachEval.Entry, export: CoachExport)]) throws -> CoachEval.Report {
        let jsonl = try String(contentsOf: run.appending(path: "results.jsonl"), encoding: .utf8)
        return summary(AnthropicBatches.parseResults(jsonl), items: items)
    }

    static func summary(_ outcomes: [AnthropicBatches.Outcome], items: [(entry: CoachEval.Entry, export: CoachExport)]) -> CoachEval.Report {
        let byID = Dictionary(items.map { ($0.entry.id, $0.export) }, uniquingKeysWith: { first, _ in first })
        var report = CoachEval.Report()
        for outcome in outcomes { report.add(outcome, export: byID[outcome.customID]) }
        return report
    }

    // MARK: Rede

    static func apiKey() throws -> String {
        var key = (ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty { key = KeychainKey.load() ?? "" }
        guard !key.isEmpty else {
            throw Failure("sem chave: copie a chave e rode `pbpaste | ggtool eval key`, ou defina ANTHROPIC_API_KEY")
        }
        // Só ASCII visível (0x21-0x7E). Um caractere de controle (ex.: ESC[200~ do "bracketed paste" quando a
        // chave é colada num `read`) faz a borda responder 400 sem corpo nem request-id.
        guard key.unicodeScalars.allSatisfy({ (0x21...0x7E).contains($0.value) }) else {
            throw Failure("a chave tem espaços, caracteres invisíveis ou de controle (\(key.count) caracteres); cole de novo")
        }
        return key
    }

    /// `pbpaste | ggtool eval key`: lê a chave da entrada, limpa e guarda no Keychain.
    static func storeKey(_ options: Options) throws {
        if options.flags.contains("delete") {
            try KeychainKey.delete()
            print("chave apagada do Keychain")
            return
        }
        let input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
            .replacingOccurrences(of: "\u{1B}[200~", with: "").replacingOccurrences(of: "\u{1B}[201~", with: "")
        // Tira espaços, quebras de linha e caracteres de controle (ESC[200~ do bracketed paste).
        let key = String(String.UnicodeScalarView(input.unicodeScalars.filter { (0x21...0x7E).contains($0.value) }))
        guard key.hasPrefix("sk-ant-api"), key.count >= 90 else {
            throw Failure("isso não parece uma chave da API (\(key.count) caracteres; deve começar com sk-ant-api). Copie a chave e rode de novo")
        }
        try KeychainKey.save(key)
        print("chave guardada no Keychain (\(key.count) caracteres, \(key.prefix(12))…)")
    }

    static func call(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            var detail = AnthropicMessages.errorDetail(body: data)
            if detail.isEmpty {
                // Corpo fora de {"error":{"message"}} (proxy, HTML, vazio): mostra o que veio.
                let raw = String(decoding: data.prefix(800), as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                detail = raw.isEmpty ? "(corpo vazio)" : raw
            }
            let http = response as? HTTPURLResponse
            let requestID = http?.value(forHTTPHeaderField: "request-id") ?? "-"
            let path = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
            throw Failure("HTTP \(code) em \(path), request-id \(requestID): \(detail)")
        }
        return data
    }
}
