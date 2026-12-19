import Foundation

/// Parser puro de hand histories do GGPoker (NLHE cash). Sem estado, seguro para usar de qualquer thread.
public struct GGParser: Sendable {
    public struct Options: Sendable {
        /// O arquivo não traz fuso; os horários são interpretados neste fuso.
        public var timeZone: TimeZone

        public init(timeZone: TimeZone) { self.timeZone = timeZone }

        public static let `default` = Options(timeZone: TimeZone(identifier: "America/Sao_Paulo") ?? .current)
    }

    public let options: Options

    public init(options: Options = .default) { self.options = options }

    /// Converte o timestamp bruto do cabeçalho (`2026/12/19 12:42:52`) para `Date` no fuso dado.
    /// Usado para reprocessar `playedAt` quando o fuso do app muda, sem reparsear a mão inteira.
    public static func date(fromTimestamp timestamp: String, timeZone: TimeZone) -> Date? {
        let parts = timestamp.split(whereSeparator: { $0 == "/" || $0 == " " || $0 == ":" }).compactMap { Int($0) }
        guard parts.count == 6 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(
            year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4], second: parts[5]
        ))
    }

    /// Parseia um arquivo inteiro. Mãos aceitas saem ordenadas por data e hand ID.
    public func parse(_ text: String) -> ParseOutput {
        var hands: [ParsedHand] = []
        var rejected: [RejectedHand] = []
        for result in parseResults(text) {
            switch result {
            case .hand(let hand): hands.append(hand)
            case .rejected(let reject): rejected.append(reject)
            }
        }
        hands.sort { ($0.playedAt, $0.handID) < ($1.playedAt, $1.handID) }
        return ParseOutput(hands: hands, rejected: rejected)
    }

    /// Um resultado por mão, na ordem do arquivo.
    public func parseResults(_ text: String) -> [ParseResult] {
        let calendar = makeCalendar()
        return Self.splitHands(text).map { lines in
            var builder = HandBuilder(options: options, calendar: calendar)
            return builder.build(lines: lines)
        }
    }

    /// Divide pelo cabeçalho `Poker Hand #`, não por linha em branco.
    public static func splitHands(_ text: String) -> [[Substring]] {
        var blocks: [[Substring]] = []
        var current: [Substring] = []
        // Em Swift "\r\n" é um único Character: normalizar antes de dividir as linhas.
        var normalized = text.contains("\r") ? text.replacingOccurrences(of: "\r\n", with: "\n") : text
        if normalized.hasPrefix("\u{FEFF}") { normalized.removeFirst() }
        // Divisão em UTF-8: `split` por Character é várias vezes mais lento.
        let bytes = normalized.utf8
        var lineStart = bytes.startIndex
        var index = bytes.startIndex
        func appendLine(_ line: Substring) {
            var line = line
            if line.utf8.last == 0x0D { line = line.dropLast() }
            if line.hasPrefix("Poker Hand #") {
                if !current.isEmpty { blocks.append(current) }
                current = [line]
            } else if !current.isEmpty {
                current.append(line)
            }
        }
        while index < bytes.endIndex {
            if bytes[index] == 0x0A {
                appendLine(normalized[lineStart..<index])
                lineStart = bytes.index(after: index)
            }
            index = bytes.index(after: index)
        }
        if lineStart < bytes.endIndex { appendLine(normalized[lineStart..<bytes.endIndex]) }
        if !current.isEmpty { blocks.append(current) }
        return blocks
    }

    public func parseHand(lines: [Substring]) -> ParseResult {
        var builder = HandBuilder(options: options, calendar: makeCalendar())
        return builder.build(lines: lines)
    }

    private func makeCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = options.timeZone
        return calendar
    }
}

// MARK: - Construção de uma mão

private struct HandBuilder {
    let options: GGParser.Options
    let calendar: Calendar

    init(options: GGParser.Options, calendar: Calendar) {
        self.options = options
        self.calendar = calendar
    }

    enum Section { case seats, actions, showdown, summary }

    var section: Section = .seats
    var warnings: [ParseWarning] = []
    var lineNumber = 0

    var seats: [(seat: Int, player: String, stack: Cents)] = []
    var dealt: Set<String> = []
    var posts: [Post] = []
    var streets: [StreetActions] = []
    var currentStreet: Street = .preflop
    var sharedBoard: [Card] = []
    var runBoards: [Int: [Card]] = [:]
    var heroCards: [Card] = []
    var shown: [String: [Card]] = [:]
    var collected: [String: Cents] = [:]
    var uncalled: [String: Cents] = [:]
    var committed: [String: Cents] = [:]
    var invested: [String: Cents] = [:]
    var cashouts: [CashoutEvent] = []
    var timeBank: [String: Cents] = [:]
    var pot = PotSummary()

    mutating func build(lines: [Substring]) -> ParseResult {
        guard let first = lines.first else {
            return .rejected(RejectedHand(handID: nil, reason: .malformedHeader, header: ""))
        }
        let headerLine = first.trimmed
        let header: Header
        switch Header.parse(headerLine) {
        case .success(let parsed): header = parsed
        case .failure(let reject): return .rejected(reject)
        }

        guard lines.count > 1, let table = TableLine.parse(lines[1].trimmed) else {
            return .rejected(RejectedHand(handID: header.handID, reason: .malformedHeader, header: String(headerLine)))
        }

        for (index, raw) in lines.enumerated().dropFirst(2) {
            lineNumber = index + 1
            let line = raw.trimmed
            if line.isEmpty { continue }
            handle(line)
        }
        flushStreet()
        for (player, amount) in uncalled { invested[player, default: .zero] = invested[player, default: .zero] - amount }

        validate()

        let positions = assignPositions(buttonSeat: table.buttonSeat)
        let seatInfos = seats.map { entry in
            SeatInfo(
                seat: entry.seat, player: entry.player, startingStack: entry.stack,
                isDealtIn: dealt.contains(entry.player), position: positions[entry.seat]
            )
        }
        if !dealt.contains(ParsedHand.heroName) {
            warnings.append(ParseWarning(kind: .missingHero, line: nil))
        }

        let boards: [[Card]]
        if runBoards.isEmpty {
            boards = sharedBoard.isEmpty ? [] : [sharedBoard]
        } else {
            boards = runBoards.keys.sorted().map { runBoards[$0] ?? [] }
        }

        let hand = ParsedHand(
            handID: header.handID,
            playedAt: header.date(using: calendar),
            rawTimestamp: header.rawTimestamp,
            smallBlind: header.smallBlind,
            bigBlind: header.bigBlind,
            tableName: table.name,
            maxSeats: table.maxSeats,
            buttonSeat: table.buttonSeat,
            seats: seatInfos,
            posts: posts,
            streets: streets,
            boards: boards,
            heroCards: heroCards,
            shownCards: shown,
            collected: collected,
            uncalledReturned: uncalled,
            invested: invested,
            cashouts: cashouts,
            timeBank: timeBank,
            pot: pot,
            warnings: warnings,
            rawText: lines[..<(lines.lastIndex { !$0.trimmed.isEmpty } .map { $0 + 1 } ?? lines.endIndex)].joined(separator: "\n")
        )
        return .hand(hand)
    }

    // MARK: Linhas

    mutating func handle(_ line: Substring) {
        if line.hasPrefix("*** ") {
            handleMarker(line)
            return
        }
        switch section {
        case .seats where line.hasPrefix("Seat "):
            if !parseSeat(line) { unknown(line) }
        case .summary:
            handleSummary(line)
        default:
            if !handlePlayLine(line) { unknown(line) }
        }
    }

    mutating func handleMarker(_ line: Substring) {
        let titleStart = line.utf8.index(line.startIndex, offsetBy: 4)
        guard let close = line.find(" ***", from: titleStart) else {
            unknown(line)
            return
        }
        let title = line[titleStart..<close.lowerBound]
        let rest = line[close.upperBound...]

        switch title {
        case "HOLE CARDS":
            section = .actions
            currentStreet = .preflop
            streets.append(StreetActions(street: .preflop, actions: []))
            return
        case "SUMMARY":
            section = .summary
            return
        default:
            break
        }

        var words = title.split(separator: " ")
        var run: Int?
        if words.count == 2, let index = ["FIRST", "SECOND", "THIRD"].firstIndex(of: String(words[0])) {
            run = index
            words.removeFirst()
        }
        guard words.count == 1 else { unknown(line); return }

        if words[0] == "SHOWDOWN" {
            section = .showdown
            return
        }
        let street: Street
        switch words[0] {
        case "FLOP": street = .flop
        case "TURN": street = .turn
        case "RIVER": street = .river
        default: unknown(line); return
        }
        guard let cards = Card.cards(inBrackets: rest), !cards.isEmpty else { unknown(line); return }

        section = .actions
        if street != currentStreet {
            flushStreet()
            currentStreet = street
        }
        if let run {
            // `*** SECOND TURN *** [Jh 2d Th] [9d]`: os colchetes trazem o board completo desta runout.
            runBoards[run] = cards
        } else {
            sharedBoard = cards
            if !streets.contains(where: { $0.street == street }) {
                streets.append(StreetActions(street: street, actions: []))
            }
        }
    }

    mutating func parseSeat(_ line: Substring) -> Bool {
        // Seat 1: Hero ($13.17 in chips)
        guard let colon = line.firstIndex(of: ":"),
              let seat = Int(line[line.index(line.startIndex, offsetBy: 5)..<colon]),
              let open = line.find(" ($", backwards: true),
              let inChips = line.find(" in chips)", from: open.upperBound)
        else { return false }
        let player = line[line.index(colon, offsetBy: 2)..<open.lowerBound]
        guard let stack = Cents(parsing: line[open.upperBound..<inChips.lowerBound]) else { return false }
        seats.append((seat, String(player), stack))
        return true
    }

    /// Linhas da parte de ação e de showdown. Retorna `false` se não reconheceu.
    mutating func handlePlayLine(_ line: Substring) -> Bool {
        if line.hasPrefix("Dealt to ") {
            let rest = line.dropFirst("Dealt to ".count)
            if let bracket = rest.firstIndex(of: "[") {
                let player = String(rest[..<bracket].trimmed)
                dealt.insert(player)
                if player == ParsedHand.heroName, let cards = Card.cards(inBrackets: rest[bracket...]) {
                    heroCards = cards
                }
            } else {
                dealt.insert(String(rest.trimmed))
            }
            return true
        }
        if line.hasPrefix("Uncalled bet (") {
            guard let close = line.firstIndex(of: ")"),
                  let amount = money(line[line.index(line.startIndex, offsetBy: 14)..<close]),
                  let to = line.find(" returned to ")
            else { return false }
            let player = String(line[to.upperBound...])
            uncalled[player, default: .zero] = uncalled[player, default: .zero] + amount
            return true
        }
        if line.hasSuffix(" from pot"), let collectedRange = line.find(" collected ") {
            let player = String(line[..<collectedRange.lowerBound])
            guard let amount = money(line[collectedRange.upperBound..<line.index(line.endIndex, offsetBy: -9)]) else { return false }
            collected[player, default: .zero] = collected[player, default: .zero] + amount
            return true
        }
        guard let separator = line.find(": ") else { return false }
        let player = String(line[..<separator.lowerBound])
        let rest = line[separator.upperBound...]
        return handlePlayerLine(player: player, rest)
    }

    mutating func handlePlayerLine(player: String, _ rest: Substring) -> Bool {
        var body = rest
        var isAllIn = false
        if body.hasSuffix(" and is all-in") {
            isAllIn = true
            body = body.dropLast(" and is all-in".count)
        }

        switch body {
        case "folds": record(Action(player: player, kind: .fold)); return true
        case "checks": record(Action(player: player, kind: .check)); return true
        case "Chooses to EV Cashout": cashouts.append(.chose(player: player)); return true
        default: break
        }

        if let value = body.dropPrefix("calls ") {
            guard let amount = money(value) else { return false }
            record(Action(player: player, kind: .call, amount: amount, isAllIn: isAllIn))
            committed[player, default: .zero] = committed[player, default: .zero] + amount
            return true
        }
        if let value = body.dropPrefix("bets ") {
            guard let amount = money(value) else { return false }
            record(Action(player: player, kind: .bet, amount: amount, isAllIn: isAllIn))
            committed[player, default: .zero] = committed[player, default: .zero] + amount
            return true
        }
        if let value = body.dropPrefix("raises ") {
            guard let to = value.find(" to "),
                  let amount = money(value[..<to.lowerBound]),
                  let total = money(value[to.upperBound...])
            else { return false }
            record(Action(player: player, kind: .raise, amount: amount, toAmount: total, isAllIn: isAllIn))
            committed[player] = total
            return true
        }
        if let value = body.dropPrefix("posts ") {
            return parsePost(player: player, value)
        }
        if let value = body.dropPrefix("straddle ") {
            guard let amount = money(value) else { return false }
            posts.append(Post(player: player, kind: .straddle, amount: amount))
            // O valor do straddle é o total do jogador no pré-flop (inclui o que já tinha postado).
            committed[player] = max(committed[player, default: .zero], amount)
            return true
        }
        if body.hasPrefix("shows ") {
            if let cards = Card.cards(inBrackets: body.dropFirst(6).prefix { $0 != "(" }) {
                shown[player] = cards
                return true
            }
            return false
        }
        if let value = body.dropPrefix("Pays Cashout Risk ("), value.hasSuffix(")"),
           let amount = money(value.dropLast()) {
            cashouts.append(.paidRisk(player: player, amount: amount))
            return true
        }
        if let value = body.dropPrefix("Receives Cashout ("), value.hasSuffix(")"),
           let amount = money(value.dropLast()) {
            cashouts.append(.received(player: player, amount: amount))
            return true
        }
        return false
    }

    mutating func parsePost(player: String, _ value: Substring) -> Bool {
        let kinds: [(String, Post.Kind)] = [
            ("small blind ", .smallBlind), ("big blind ", .bigBlind), ("missed blind ", .missedBlind),
        ]
        for (prefix, kind) in kinds {
            guard let amountText = value.dropPrefix(prefix) else { continue }
            guard let amount = money(amountText) else { return false }
            posts.append(Post(player: player, kind: kind, amount: amount))
            if kind == .missedBlind {
                invested[player, default: .zero] = invested[player, default: .zero] + amount
            } else {
                committed[player, default: .zero] = committed[player, default: .zero] + amount
            }
            return true
        }
        return false
    }

    mutating func handleSummary(_ line: Substring) {
        if line.hasPrefix("Total pot ") {
            for (index, part) in line.split(separator: "|").enumerated() {
                let field = part.trimmed
                guard let space = field.lastIndex(of: " "), let amount = money(field[field.index(after: space)...]) else {
                    unknown(line)
                    return
                }
                let key = field[..<space]
                switch (index, key) {
                case (0, "Total pot"): pot.total = amount
                case (_, "Rake"): pot.rake = amount
                case (_, "Jackpot"): pot.jackpot = amount
                default: pot.otherFees[String(key)] = amount
                }
            }
            return
        }
        if line.hasPrefix("Board [") || line.hasPrefix("Hand was run ")
            || line.hasPrefix("FIRST Board [") || line.hasPrefix("SECOND Board [") || line.hasPrefix("THIRD Board [") {
            return
        }
        if line.hasPrefix("Seat ") {
            parseSummarySeat(line)
            return
        }
        unknown(line)
    }

    mutating func parseSummarySeat(_ line: Substring) {
        // Seat 3: 5e604ab9 (small blind) bought time bank card ($0.1), folded on the River
        guard let colon = line.firstIndex(of: ":") else { unknown(line); return }
        let afterColon = line[line.index(colon, offsetBy: 2)...]
        let player = String(afterColon.prefix { $0 != " " })
        if let range = line.find("bought time bank card ($") {
            let value = line[range.upperBound...].prefix { $0 != ")" }
            if let amount = money(value) { timeBank[player, default: .zero] = timeBank[player, default: .zero] - amount }
        }
        if let range = line.find("received ($"), line.contains("from time bank card") {
            let value = line[range.upperBound...].prefix { $0 != ")" }
            if let amount = money(value) { timeBank[player, default: .zero] = timeBank[player, default: .zero] + amount }
        }
    }

    // MARK: Apoio

    mutating func record(_ action: Action) {
        if streets.isEmpty { streets.append(StreetActions(street: .preflop, actions: [])) }
        if let index = streets.lastIndex(where: { $0.street == currentStreet }) {
            streets[index].actions.append(action)
        } else {
            streets.append(StreetActions(street: currentStreet, actions: [action]))
        }
    }

    mutating func flushStreet() {
        for (player, amount) in committed {
            invested[player, default: .zero] = invested[player, default: .zero] + amount
        }
        committed.removeAll()
    }

    mutating func money(_ text: Substring) -> Cents? {
        if let value = Cents(parsing: text.trimmed) { return value }
        warnings.append(ParseWarning(kind: .invalidValue(String(text)), line: lineNumber))
        return nil
    }

    mutating func unknown(_ line: Substring) {
        warnings.append(ParseWarning(kind: .unknownLine(String(line)), line: lineNumber))
    }

    mutating func validate() {
        let contributed = invested.values.sum()
        if contributed != pot.total {
            warnings.append(ParseWarning(kind: .potMismatch(contributed: contributed, totalPot: pot.total), line: nil))
        }
        let expected = pot.total - pot.totalFees
        let paid = collected.values.sum()
        if expected != paid {
            warnings.append(ParseWarning(kind: .collectedMismatch(expected: expected, collected: paid), line: nil))
        }
    }

    func assignPositions(buttonSeat: Int) -> [Int: Position] {
        let seatOf = Dictionary(seats.map { ($0.player, $0.seat) }, uniquingKeysWith: { first, _ in first })
        let sb = posts.first { $0.kind == .smallBlind }.flatMap { seatOf[$0.player] }
        let bb = posts.first { $0.kind == .bigBlind }.flatMap { seatOf[$0.player] }
        let dealtSeats = seats.filter { dealt.contains($0.player) }.map(\.seat)
        return PositionAssigner.assign(dealtSeats: dealtSeats, buttonSeat: buttonSeat, smallBlindSeat: sb, bigBlindSeat: bb)
    }
}

// MARK: - Cabeçalho

private struct Header {
    let handID: String
    let smallBlind: Cents
    let bigBlind: Cents
    let rawTimestamp: String
    let dateParts: [Int]

    static func parse(_ line: Substring) -> Result<Header, RejectedHand> {
        // Poker Hand #HD3163524321: Hold'em No Limit ($0.05/$0.1) - 2026/12/01 19:13:36
        // 2023: "Hold'em No Limit  ($0.05/$0.1)" com dois espaços.
        func reject(_ id: String?, _ reason: RejectedHand.Reason) -> Result<Header, RejectedHand> {
            .failure(RejectedHand(handID: id, reason: reason, header: String(line)))
        }
        guard let rest = line.dropPrefix("Poker Hand #"), let colon = rest.find(": ") else {
            return reject(nil, .malformedHeader)
        }
        let handID = String(rest[..<colon.lowerBound])
        let description = rest[colon.upperBound...]
        if description.contains("Tournament") { return reject(handID, .tournament) }

        guard let open = description.firstIndex(of: "("),
              let close = description[open...].firstIndex(of: ")"),
              let dash = description.find(" - ", from: close)
        else { return reject(handID, .malformedHeader) }

        let game = description[..<open].trimmed
        guard handID.hasPrefix("HD"), game == "Hold'em No Limit" else {
            return reject(handID, .unsupportedGame(String(game)))
        }

        let blinds = description[description.index(after: open)..<close].split(separator: "/")
        guard blinds.count == 2,
              blinds[0].hasPrefix("$"), blinds[1].hasPrefix("$"),
              let sb = Cents(parsing: blinds[0]), let bb = Cents(parsing: blinds[1])
        else { return reject(handID, .unsupportedGame(String(game))) }

        let timestamp = description[dash.upperBound...].trimmed
        let parts = timestamp.split(whereSeparator: { $0 == "/" || $0 == " " || $0 == ":" }).compactMap { Int($0) }
        guard parts.count == 6 else { return reject(handID, .malformedHeader) }

        return .success(Header(handID: handID, smallBlind: sb, bigBlind: bb, rawTimestamp: String(timestamp), dateParts: parts))
    }

    func date(using calendar: Calendar) -> Date {
        let components = DateComponents(
            year: dateParts[0], month: dateParts[1], day: dateParts[2],
            hour: dateParts[3], minute: dateParts[4], second: dateParts[5]
        )
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }
}

private struct TableLine {
    let name: String
    let maxSeats: Int
    let buttonSeat: Int

    static func parse(_ line: Substring) -> TableLine? {
        // Table 'NLHBlue106' 6-max Seat #2 is the button
        guard let rest = line.dropPrefix("Table '"),
              let quote = rest.lastIndex(of: "'"),
              let maxRange = rest.find("-max Seat #"),
              let button = rest.find(" is the button")
        else { return nil }
        let name = String(rest[..<quote])
        let maxText = rest[rest.index(after: quote)..<maxRange.lowerBound].trimmed
        guard let maxSeats = Int(maxText), let buttonSeat = Int(rest[maxRange.upperBound..<button.lowerBound]) else {
            return nil
        }
        return TableLine(name: name, maxSeats: maxSeats, buttonSeat: buttonSeat)
    }
}

// MARK: - Substring

extension Substring {
    /// Remove espaços ASCII das pontas, trabalhando em UTF-8 (bem mais rápido que `Character`).
    var trimmed: Substring {
        let bytes = utf8
        var start = bytes.startIndex
        var end = bytes.endIndex
        while start < end, Self.isSpace(bytes[start]) { start = bytes.index(after: start) }
        while end > start, Self.isSpace(bytes[bytes.index(before: end)]) { end = bytes.index(before: end) }
        return self[start..<end]
    }

    private static func isSpace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0D || byte == 0x0A
    }

    /// Busca de texto em UTF-8, sem passar pelo Foundation.
    func find(_ pattern: String, from start: Index? = nil, backwards: Bool = false) -> Range<Index>? {
        let needle = Array(pattern.utf8)
        guard let first = needle.first else { return nil }
        let bytes = utf8
        let lower = start ?? bytes.startIndex
        var candidates: [Index] = []
        var index = lower
        while index < bytes.endIndex {
            if bytes[index] == first {
                var match = true
                var cursor = index
                for byte in needle {
                    guard cursor < bytes.endIndex, bytes[cursor] == byte else { match = false; break }
                    cursor = bytes.index(after: cursor)
                }
                if match {
                    if !backwards { return index..<cursor }
                    candidates.append(index)
                }
            }
            index = bytes.index(after: index)
        }
        guard backwards, let last = candidates.last else { return nil }
        return last..<bytes.index(last, offsetBy: needle.count)
    }

    func dropPrefix(_ prefix: String) -> Substring? {
        hasPrefix(prefix) ? dropFirst(prefix.count) : nil
    }
}
