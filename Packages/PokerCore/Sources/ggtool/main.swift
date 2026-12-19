import Foundation
import PokerCore

// Uso: ggtool parse [--strict] [--verbose] <arquivo ou pasta>...
let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.first == "parse" else {
    print("uso: ggtool parse [--strict] [--verbose] <arquivo ou pasta>...")
    exit(2)
}
let strict = arguments.contains("--strict")
let verbose = arguments.contains("--verbose")
let paths = arguments.dropFirst().filter { !$0.hasPrefix("--") }

func textFiles(at path: String) -> [URL] {
    let url = URL(fileURLWithPath: path)
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { return [] }
    guard isDirectory.boolValue else { return [url] }
    let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
    return items.filter { $0.pathExtension.lowercased() == "txt" }.sorted { $0.path < $1.path }
}

let parser = GGParser()
var seen = Set<String>()
var total = 0, duplicates = 0, rejected = 0, withWarnings = 0
var heroNet = Cents.zero
var heroNetBB = 0.0
var heroHands = 0
let started = Date()

for file in paths.flatMap(textFiles(at:)) {
    guard let data = try? Data(contentsOf: file), let text = String(data: data, encoding: .utf8) else {
        print("erro: não consegui ler \(file.path)")
        continue
    }
    let output = parser.parse(text)
    rejected += output.rejected.count
    for reject in output.rejected where verbose {
        print("REJEITADA \(reject.handID ?? "?"): \(reject.reason)")
    }
    for hand in output.hands {
        total += 1
        guard seen.insert(hand.handID).inserted else { duplicates += 1; continue }
        if !hand.warnings.isEmpty {
            withWarnings += 1
            if verbose || strict {
                for warning in hand.warnings { print("\(hand.handID) [\(file.lastPathComponent)] \(warning)") }
            }
        }
        if hand.hero != nil {
            heroHands += 1
            heroNet = heroNet + hand.heroNet
            heroNetBB += Double(hand.heroNet.value) / Double(hand.bigBlind.value)
        }
    }
}

let elapsed = Date().timeIntervalSince(started)
print("mãos: \(total)  únicas: \(seen.count)  duplicadas: \(duplicates)  rejeitadas: \(rejected)  com aviso: \(withWarnings)")
print("Hero: \(heroHands) mãos  resultado \(heroNet)  \(String(format: "%.1f", heroNetBB)) bb  \(String(format: "%.2f", heroHands > 0 ? heroNetBB / Double(heroHands) * 100 : 0)) bb/100")
print(String(format: "tempo: %.2f s", elapsed))
if strict && withWarnings > 0 { exit(1) }
