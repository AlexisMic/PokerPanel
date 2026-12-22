import Foundation
import PokerCore

// Uso: ggtool parse [--strict] [--verbose] <arquivo ou pasta>...
let arguments = Array(CommandLine.arguments.dropFirst())
let command = arguments.first ?? ""
if command == "eval" { exit(await EvalCommand.run(Array(arguments.dropFirst()))) }
if command == "solver-calibration" {
    SolverCalibration.run(arguments.dropFirst().first ?? "realization", boards: arguments.dropFirst(2).first.flatMap { Int($0) } ?? 12)
    exit(0)
}
guard ["parse", "stats", "facts", "ev", "profile", "preflop", "analyze"].contains(command) else {
    print("uso: ggtool parse|stats|facts|ev|profile|preflop|analyze [--strict] [--verbose] [--month=AAAA-MM] <arquivo ou pasta>...")
    print("     ggtool eval manifest|build|run|fetch|report ... (ggtool eval para ajuda)")
    print("     ggtool solver-calibration realization|frequencies [boards]")
    exit(2)
}
let monthFilter = arguments.first { $0.hasPrefix("--month=") }.map { String($0.dropFirst("--month=".count)) }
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
var stats = StatCounts()
var evHands = 0, evMismatches = 0, replayMismatches = 0
var evSum = Cents.zero, evActual = Cents.zero
/// Para `profile`: (data, limite, facts) de cada mão única.
var profileHands: [(date: Date, stake: Stake, facts: StatCounts)] = []
/// Para `analyze`.
var analyzed: [ParsedHand] = []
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
        if let monthFilter, !hand.rawTimestamp.replacingOccurrences(of: "/", with: "-").hasPrefix(monthFilter) { continue }
        total += 1
        guard seen.insert(hand.handID).inserted else { duplicates += 1; continue }
        if !hand.warnings.isEmpty {
            withWarnings += 1
            if verbose || strict {
                for warning in hand.warnings { print("\(hand.handID) [\(file.lastPathComponent)] \(warning)") }
            }
        }
        if command == "stats" || command == "preflop" { stats.merge(HandFacts.extract(from: hand)) }
        if command == "profile" { profileHands.append((hand.playedAt, Stake(hand), HandFacts.extract(from: hand))) }
        if command == "ev" {
            // Replayer: stacks finais = inicial − investido + coletado.
            if let last = HandReplay(hand: hand).steps.last {
                for player in last.players {
                    let start = hand.seats.first { $0.player == player.name }?.startingStack ?? .zero
                    if player.stack != start - (hand.invested[player.name] ?? .zero) + (hand.collected[player.name] ?? .zero) {
                        replayMismatches += 1
                        print("REPLAY NÃO FECHA \(hand.handID) \(player.name)")
                    }
                }
            }
            // All-in EV do Hero e conferência de soma zero entre todos os jogadores vivos.
            if let ev = AllInEV.compute(for: hand) {
                evHands += 1
                evSum = evSum + ev.evNet
                evActual = evActual + ev.actualNet
                let folded = Set(hand.streets.flatMap(\.actions).filter { $0.kind == .fold }.map(\.player))
                var total = Int64(0)
                for seat in hand.seats where seat.isDealtIn {
                    if folded.contains(seat.player) { total -= hand.invested[seat.player]?.value ?? 0; continue }
                    guard let other = AllInEV.compute(for: hand, hero: seat.player) else { total = .min; break }
                    total += (other.evNet - (hand.timeBank[seat.player] ?? .zero)).value
                }
                if total == .min || abs(total + hand.pot.totalFees.value) > Int64(hand.tableSize) {
                    evMismatches += 1
                    print("EV NÃO FECHA \(hand.handID): \(total) vs taxas \(hand.pot.totalFees)")
                }
                if verbose { print("\(hand.handID) \(ev.street) eq=\(String(format: "%.3f", ev.heroEquity)) ev=\(ev.evNet) real=\(ev.actualNet)") }
            }
        }
        if command == "analyze" { analyzed.append(hand) }
        if command == "facts" {
            // Uma linha por mão com os contadores do Hero (para depurar definições de stats).
            let facts = HandFacts.extract(from: hand)
            let keys = facts.counts.keys.filter { !$0.hasPrefix("hands") }.sorted().joined(separator: " ")
            print("\(hand.handID) \(hand.heroPosition?.rawValue ?? "-") \(keys)")
        }
        if hand.hero != nil {
            heroHands += 1
            heroNet = heroNet + hand.heroNet
            heroNetBB += Double(hand.heroNet.value) / Double(hand.bigBlind.value)
        }
    }
}

if command == "stats" {
    // Mesmo formato do `counts` do poker_summary_counts.json.
    var object: [String: Any] = stats.counts
    for (key, value) in stats.sums { object[key] = (value * 1000).rounded() / 1000 }
    let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted])
    print(String(decoding: data, as: UTF8.self))
    print("")
    for stat in Stat.v0 {
        let value = stat.value(in: stats).map { stat.kind == .percentage ? String(format: "%.1f%%", $0 * 100) : String(format: "%.2f", $0) } ?? "-"
        print("\(stat.name): \(value)  (n=\(stat.sampleSize(in: stats)))")
    }
}
if command == "preflop" {
    // Primeira decisão pré-flop contra os ranges de referência, por spot. RFI aqui tem que bater com o dashboard
    // nas mãos cobertas (o classificador deixa de fora straddle, missed blind e stack fora de 60-150bb).
    print("spot          mãos   in   bord  loose tight wrong  desvio%")
    for spot in PreflopSpotCounts.from(stats) {
        let v = spot.verdicts
        let pct = spot.hands > 0 ? Double(spot.deviations) / Double(spot.hands) * 100 : 0
        print(String(format: "%-12@ %6d %5d %5d %6d %5d %5d %7.1f%%", spot.spot as NSString, spot.hands, v[.inRange] ?? 0,
                     v[.borderline] ?? 0, v[.tooLoose] ?? 0, v[.tooTight] ?? 0, v[.wrongAction] ?? 0, pct))
    }
    for position in ["UTG", "HJ", "CO", "BTN", "SB"] {
        let opp = stats["rfi_opp|\(position)"], rfi = stats["rfi|\(position)"]
        let spot = PreflopSpotCounts.from(stats).first { $0.spot == "RFI \(position)" }
        print("RFI \(position): dashboard \(rfi)/\(opp); classificador \(spot?.hands ?? 0) spots cobertos")
    }
}
if command == "profile" {
    let sorted = profileHands.sorted { $0.date < $1.date }
    let lifetime = sorted.map(\.facts)
    let recent = Array(lifetime.suffix(PlayerProfile.recentWindow))
    func std(_ facts: [StatCounts]) -> Double? { PlayerProfile.stdDevPer100(perHandBB: facts.map { $0.sum("ev_net_bb") }) }
    func reference(_ hands: ArraySlice<(date: Date, stake: Stake, facts: StatCounts)>) -> BenchmarkSet {
        BenchmarkSet(countsByStake: Dictionary(grouping: hands, by: \.stake).mapValues { $0.map(\.facts).merged() })
    }
    let profile = PlayerProfile(recent: recent.merged(), lifetime: lifetime.merged(),
                                recentStdDevPer100: std(recent), lifetimeStdDevPer100: std(lifetime),
                                recentReference: reference(sorted.suffix(PlayerProfile.recentWindow)), lifetimeReference: reference(sorted[...]))
    func describe(_ label: String, _ type: TypeAssessment, _ exp: ExperienceAssessment, std: Double?) {
        let pct = { (v: Double?) in v.map { String(format: "%.1f%%", $0 * 100) } ?? "-" }
        print("== \(label): \(type.hands) mãos")
        print("tipo: \(type.type.rawValue) (conf. \(String(format: "%.2f", type.confidence)), depois \(type.runnerUp?.rawValue ?? "-"))  VPIP \(pct(type.vpip)) PFR \(pct(type.pfr)) AF \(type.aggressionFactor.map { String(format: "%.2f", $0) } ?? "-")")
        let interval = exp.evInterval.map { String(format: "[%.1f, %.1f]", $0.lowerBound, $0.upperBound) } ?? "-"
        print("nível: \(exp.level.icon) \(exp.level.rawValue)  EV bb/100 \(exp.evBBPer100.map { String(format: "%.2f", $0) } ?? "-") \(interval)  σ/100 \(std.map { String(format: "%.0f", $0) } ?? "-")")
        print("red flags: \(exp.redFlags.map(\.name).joined(separator: ", "))")
        print("para subir: \(exp.toNextLevel.map(\.description).joined(separator: "; "))")
    }
    describe("últimas \(PlayerProfile.recentWindow)", profile.recentType, profile.recentExperience, std: std(recent))
    describe("histórico", profile.lifetimeType, profile.lifetimeExperience, std: std(lifetime))
    print("limites: " + reference(sorted[...]).stakes.map { "\($0.stake.name) \($0.hands)" }.joined(separator: ", "))
}
if command == "analyze" { AnalyzeCommand.run(hands: analyzed, arguments: arguments) }
let elapsed = Date().timeIntervalSince(started)
print("mãos: \(total)  únicas: \(seen.count)  duplicadas: \(duplicates)  rejeitadas: \(rejected)  com aviso: \(withWarnings)")
print("Hero: \(heroHands) mãos  resultado \(heroNet)  \(String(format: "%.1f", heroNetBB)) bb  \(String(format: "%.2f", heroHands > 0 ? heroNetBB / Double(heroHands) * 100 : 0)) bb/100")
print(String(format: "tempo: %.2f s", elapsed))
if command == "ev" {
    print("all-in EV: \(evHands) mãos  EV \(evSum)  real \(evActual)  sorte \(evActual - evSum)  não fecham: \(evMismatches)  replay não fecha: \(replayMismatches)")
}
if strict && withWarnings > 0 { exit(1) }
