import Foundation

/// JSON compacto que vai para o LLM: stats com amostra e faixa, resultado real e EV, posições,
/// red flags e as mãos-chave em notação curta. Oponentes aparecem só pela posição.
public struct CoachExport: Codable, Hashable, Sendable {
    public struct Period: Codable, Hashable, Sendable {
        public let label: String
        public let start: String
        public let end: String
    }

    public struct Results: Codable, Hashable, Sendable {
        public let hands: Int
        public let sessions: Int
        public let netUSD: Double
        public let netBB: Double
        public let bbPer100: Double?
        public let evNetBB: Double
        public let evBBPer100: Double?
        public let allInHands: Int
        public let rakeUSD: Double
    }

    public struct StatLine: Codable, Hashable, Sendable {
        public let id: String
        public let name: String
        /// Porcentagem com 1 casa, AF com 2, bb/100 com 2.
        public let value: Double?
        public let sample: Int
        public let minimumSample: Int
        public let target: String?
        /// in_range, out_of_range, red_flag ou null.
        public let verdict: String?

        /// `target` em números, na escala de `value` ("21-27%" → 21...27). O texto é a fonte: relatórios salvos
        /// são conferidos contra a faixa com que foram gerados, mesmo que a tabela mude depois.
        public var targetRange: ClosedRange<Double>? {
            guard let target else { return nil }
            let bounds = target.replacingOccurrences(of: "%", with: "").split(separator: "-").compactMap { Double($0) }
            guard bounds.count == 2, bounds[0] <= bounds[1] else { return nil }
            return bounds[0]...bounds[1]
        }
    }

    /// Schema 4: mãos em cada limite do recorte.
    public struct StakeLine: Codable, Hashable, Sendable {
        public let stake: String
        public let hands: Int
    }

    public struct PositionLine: Codable, Hashable, Sendable {
        public let position: String
        public let hands: Int
        public let netBB: Double
        public let bbPer100: Double?
        public let vpip: Double?
        public let pfr: Double?
        public let rfi: Double?
        public let threeBet: Double?
    }

    public struct KeyHand: Codable, Hashable, Sendable {
        public let id: String
        public let position: String
        public let cards: String
        public let stackBB: Double
        public let netBB: Double
        /// Real − EV em bb nas mãos de all-in antes do river.
        public let luckBB: Double?
        public let showdown: Bool
        /// Ações por street, valores em bb. Ex.: "PF: CO r2.5, H(BTN) 3b8, CO c | F [Ks 7d 2c] 16.5bb: CO x, H cb5.5, CO f".
        public let line: String
        /// Cartas mostradas pelos oponentes, só em relatórios até o schema 5. Saíram porque viravam conselho com
        /// viés de resultado; `outcome` leva o que o coach precisa para reconhecer um cooler.
        public let shown: [String: String]?
        /// Schema 6: como a mão terminou, sem cartas. Ausente sem showdown.
        public let outcome: Outcome?
        /// Schema 3: primeira decisão pré-flop contra o range de referência. Ausente em spot não coberto.
        public let preflop: PreflopCheck?
        /// Schema 5: leitura do app para cada decisão do Hero depois da primeira pré-flop. Ausente sem análise.
        public let decisions: [DecisionLine]?
        /// "ip" se o Hero age por último no flop, "oop" se age primeiro, "middle" entre os dois. Ausente sem flop.
        public let postflopPosition: String?
        /// Schema 5: último raise do pré-flop: "raise", "3bet", "4bet", "5bet"... Ausente em pote limpado.
        public let preflopRaise: String?
    }

    /// Resultado já lido pelo app, para o coach não reler cartas nem usá-las contra a decisão.
    public struct Outcome: Codable, Hashable, Sendable {
        /// Mão feita de cada oponente que mostrou, por street: ["SB": ["flop": "top_pair", "turn": "two_pair"]].
        public let villainMade: [String: [String: String]]
        /// Equity (%) do Hero contra as cartas mostradas em cada street em que ele decidiu.
        public let heroEquity: [String: Double]?
    }

    /// Uma decisão do Hero já lida pelo app (`HandAnalysis`), para o coach não ter que ler a mão no olho.
    public struct DecisionLine: Codable, Hashable, Sendable {
        public let street: String
        /// Ação do Hero: "x", "c5.7", "b21.7", "r13.9", "f".
        public let action: String
        /// Mão feita nesse board: "two_pair", "top_pair_weak_kicker"... Ausente no pré-flop.
        public let made: String?
        public let draws: [String]?
        /// Equity (%) contra o range estimado do vilão.
        public let equity: Double?
        /// Equity (%) mínima para pagar.
        public let needed: Double?
        /// good, fine, questionable ou mistake.
        public let verdict: String?
        /// "solver" (equilíbrio heads-up) ou "estimate" (equity e preço).
        public let source: String
        /// Schema 6: peso do erro (minor até 3 bb, moderate até 10, severe acima). Ausente fora de mistake.
        public let severity: String?
        /// Só com solver: melhor ação.
        public let best: String?
        /// Quanto a ação do Hero perde para a melhor, em bb: do solver ou do preço.
        public let evLossBB: Double?
        /// Schema 7: julgamento só do tamanho, em bet e raise. `verdict` e `evLossBB` acima são só da ação.
        public let sizing: SizingLine?

        init(_ decision: HandAnalysis.Decision, bigBlind: Cents) {
            let bb = Double(max(bigBlind.value, 1))
            func amount(_ cents: Cents) -> String { CoachExport.trim(Double(cents.value) / bb) }
            street = CoachExport.name(decision.street)
            action = switch decision.action.kind {
            case .fold: "f"
            case .check: "x"
            case .call: "c" + amount(decision.action.amount)
            case .bet: "b" + amount(decision.action.amount)
            case .raise: "r" + amount(decision.action.toAmount ?? decision.action.amount)
            }
            made = decision.strength.map { CoachExport.snake($0.made.rawValue) }
            draws = decision.strength.flatMap { strength in
                strength.draws.isEmpty ? nil : HandStrength.Draw.allCases.filter(strength.draws.contains).map { CoachExport.snake($0.rawValue) }
            }
            equity = decision.priceEquity.map { CoachExport.round($0 * 100, 1) }
            needed = decision.potOdds.map { CoachExport.round($0 * 100, 1) }
            verdict = decision.verdict?.rawValue
            source = decision.gto == nil ? "estimate" : "solver"
            func name(_ choice: GTORead.Choice) -> String {
                switch choice {
                case .fold: "f"
                case .check: "x"
                case .call: "c"
                case let .bet(to): "b" + amount(to)
                case let .raise(to): "r" + amount(to)
                case .allIn: "ai"
                }
            }
            best = decision.gto.map { name($0.best.choice) }
            sizing = decision.sizing.map { SizingLine($0, name: name) }
            severity = decision.severity?.rawValue
            evLossBB = decision.evLossBB.map { CoachExport.round($0, 1) }
        }
    }

    /// Schema 7: o tamanho de um bet ou raise. Só o veredito quando o tamanho está certo.
    public struct SizingLine: Codable, Hashable, Sendable {
        /// good, fine, questionable ou mistake.
        public let verdict: String
        /// "too_small" ou "too_big".
        public let direction: String?
        /// Com solver: melhor tamanho ("b5.5", "ai") e o EV em bb que o tamanho usado perde para ele.
        public let best: String?
        public let evLossBB: Double?
        /// Sem solver: faixa de referência aproximada, "7.5-8 bb" ou "25-66% pot".
        public let reference: String?

        init(_ sizing: SizingRead, name: (GTORead.Choice) -> String) {
            verdict = sizing.verdict.rawValue
            guard sizing.direction != .onTarget else {
                (direction, best, evLossBB, reference) = (nil, nil, nil, nil)
                return
            }
            direction = CoachExport.snake(sizing.direction.rawValue)
            evLossBB = sizing.evLossBB.map { CoachExport.round($0, 1) }
            best = if case let .solver(choice, _) = sizing.basis { name(choice) } else { nil }
            func text(_ range: ClosedRange<Double>, scale: Double) -> String {
                let low = CoachExport.trim(range.lowerBound * scale), high = CoachExport.trim(range.upperBound * scale)
                return low == high ? low : "\(low)-\(high)"
            }
            reference = switch sizing.basis {
            case .solver: nil
            case let .bigBlinds(range): text(range, scale: 1) + " bb"
            case let .potFraction(range): text(range, scale: 100) + "% pot"
            case .allIn: "all-in"
            }
        }
    }

    /// Schema 3: primeira decisão pré-flop por spot no período. `examples`: mãos-chave com desvio nesse spot.
    public struct PreflopSummaryLine: Codable, Hashable, Sendable {
        public let spot: String
        public let hands: Int
        public let inRange: Int
        public let borderline: Int
        public let tooLoose: Int
        public let tooTight: Int
        public let wrongAction: Int
        public let examples: [String]
    }

    /// Tipo e nível do Hero calculados pelo app (últimas 10 mil mãos), independentes do período.
    public struct ProfileLine: Codable, Hashable, Sendable {
        public let hands: Int
        public let type: String
        public let leaningToward: String?
        /// 0 = entre dois tipos; 1 = em cima do protótipo.
        public let typeConfidence: Double
        public let level: String
        public let evBBPer100: Double?
        /// Intervalo de ~95% do EV bb/100: [inferior, superior].
        public let evInterval: [Double]?
        /// IDs dos stats em red flag na janela.
        public let redFlags: [String]
        /// Requisitos para o próximo nível, em texto técnico.
        public let toNextLevel: [String]

        public init(_ profile: PlayerProfile) {
            let type = profile.recentType, experience = profile.recentExperience
            hands = type.hands
            self.type = type.type.rawValue
            leaningToward = type.runnerUp?.rawValue
            typeConfidence = CoachExport.round(type.confidence, 2)
            level = experience.level.rawValue
            evBBPer100 = experience.evBBPer100.map { CoachExport.round($0, 1) }
            evInterval = experience.evInterval.map { [CoachExport.round($0.lowerBound, 1), CoachExport.round($0.upperBound, 1)] }
            redFlags = experience.redFlags.map(\.id)
            toNextLevel = experience.toNextLevel.map(\.description)
        }
    }

    /// Leak da análise anterior, para o coach dizer se melhorou.
    public struct PreviousLeak: Codable, Hashable, Sendable {
        public let leakKey: String
        public let title: String
        public let priority: Int
        /// Data da análise (ISO 8601, dia).
        public let date: String
        /// Valor da stat naquela análise, na escala de `stats` (porcentagem com 1 casa, AF com 2).
        public let valueThen: Double?

        /// Leaks com `leakKey` do relatório anterior. Ficam de fora os de antes da fase 3 e os que o
        /// `CoachVerifier` marcou como incertos (um leak contradito pelos números não pode virar "leak que continua").
        public static func from(advice: CoachAdvice, export: CoachExport, date: Date) -> [PreviousLeak] {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withFullDate]
            let checks = CoachVerifier.verify(advice, export: export).leakChecks
            return zip(advice.leaks, checks).compactMap { leak, check in
                guard let key = leak.leakKey, !check.isUncertain else { return nil }
                let line: StatLine? = switch key {
                case let .stat(stat, _): export.stats.first { $0.id == stat.id }
                case .vpipPfrGap, .other: nil
                }
                let gap = key == .vpipPfrGap ? export.value(for: key).map { CoachExport.round($0 * 100, 1) } : nil
                return PreviousLeak(leakKey: key.rawValue, title: leak.title, priority: leak.priority,
                                    date: iso.string(from: date), valueThen: line?.value ?? gap)
            }
        }
    }

    /// Recorte analisado: uma sessão ou um período do filtro.
    public struct Scope: Codable, Hashable, Sendable {
        /// "session" ou "period".
        public let kind: String
        public let durationMinutes: Int?
        public let tables: Int?
        public let handsPerHour: Double?

        public static let period = Scope(kind: "period", durationMinutes: nil, tables: nil, handsPerHour: nil)

        public static func session(start: Date, end: Date, hands: Int, tables: Int) -> Scope {
            let minutes = max(1, Int((end.timeIntervalSince(start) / 60).rounded()))
            return Scope(kind: "session", durationMinutes: minutes, tables: tables,
                         handsPerHour: CoachExport.round(Double(hands) / (Double(minutes) / 60), 0))
        }
    }

    public let schema: Int
    /// Limites do recorte: "NL10 6-max" ou "NL10 + NL50 6-max".
    public let stakes: String
    /// Schema 4: só quando há mais de um limite (as faixas de `stats` são a mistura deles).
    public let stakeHands: [StakeLine]?
    /// Tendências dos adversários, uma por faixa de limites do recorte. `nil` em exports de antes do campo.
    public let poolNotes: [String]?
    public let period: Period
    public let results: Results
    public let stats: [StatLine]
    public let positions: [PositionLine]
    public let flags: [String]
    public let keyHands: [KeyHand]
    /// Ausente em exports de antes da fase 3 e quando não há mãos para classificar.
    public let profile: ProfileLine?
    public let previousLeaks: [PreviousLeak]?
    /// Schema 3. `nil` em exports antigos.
    public let preflopSummary: [PreflopSummaryLine]?
    /// Ausente em exports de antes da análise por sessão (= período).
    public let scope: Scope?

    /// 2: `profile`, `previousLeaks` e `leakKey` na resposta. 3: ranges pré-flop. 4: faixas pelo limite jogado.
    /// 5: `decisions` nas mãos-chave.
    /// 6: `outcome` no lugar das cartas mostradas, e `severity` nas decisões.
    public static let schemaVersion = 7

    public init(snapshot: DashboardSnapshot, sessions: Int, period label: String, start: Date, end: Date,
                keyHands hands: [ParsedHand], profile: PlayerProfile? = nil, previousLeaks: [PreviousLeak] = [],
                scope: Scope? = nil, analyses: [String: HandAnalysis] = [:]) {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withFullDate]
        schema = Self.schemaVersion
        let shares = snapshot.reference.stakes
        stakes = (shares.isEmpty ? "NL10" : shares.map(\.stake.name).joined(separator: " + ")) + " 6-max"
        stakeHands = shares.count > 1 ? shares.map { StakeLine(stake: $0.stake.name, hands: $0.hands) } : nil
        poolNotes = snapshot.reference.tiers.map(\.poolNote)
        period = Period(label: label, start: iso.string(from: start), end: iso.string(from: end))
        results = Results(
            hands: snapshot.hands, sessions: sessions,
            netUSD: Self.round(snapshot.netUSD, 2), netBB: Self.round(snapshot.netBB, 1),
            bbPer100: snapshot.bbPer100.map { Self.round($0, 2) },
            evNetBB: Self.round(snapshot.evNetBB, 1), evBBPer100: snapshot.evBBPer100.map { Self.round($0, 2) },
            allInHands: snapshot.allInHands, rakeUSD: Self.round(snapshot.rakeUSD, 2)
        )
        stats = snapshot.readings.map { reading in
            let isPercentage = reading.stat.kind == .percentage
            return StatLine(
                id: reading.stat.id, name: reading.stat.name,
                value: reading.value.map { isPercentage ? Self.round($0 * 100, 1) : Self.round($0, 2) },
                sample: reading.sample, minimumSample: reading.stat.minimumSample,
                target: reading.benchmark.map { b in
                    isPercentage
                        ? "\(Self.trim(b.target.lowerBound * 100))-\(Self.trim(b.target.upperBound * 100))%"
                        : "\(Self.trim(b.target.lowerBound))-\(Self.trim(b.target.upperBound))"
                },
                verdict: reading.verdict.map { v in
                    switch v {
                    case .inRange: "in_range"
                    case .outOfRange: "out_of_range"
                    case .redFlag: "red_flag"
                    }
                }
            )
        }
        positions = snapshot.positions.map { p in
            PositionLine(position: p.position.rawValue, hands: p.hands, netBB: Self.round(p.netBB, 1),
                         bbPer100: p.bbPer100.map { Self.round($0, 1) },
                         vpip: p.vpip.map { Self.round($0 * 100, 1) }, pfr: p.pfr.map { Self.round($0 * 100, 1) },
                         rfi: p.rfi.map { Self.round($0 * 100, 1) }, threeBet: p.threeBet.map { Self.round($0 * 100, 1) })
        }
        var flags: [String] = []
        for reading in snapshot.readings where reading.verdict == .redFlag {
            flags.append("\(reading.stat.name) em red flag" + (reading.hasEnoughSample ? "" : " (amostra abaixo do mínimo)"))
        }
        if let gap = snapshot.vpipPfrGap, gap > 6 { flags.append("Gap VPIP-PFR de \(Self.trim(gap)) pontos") }
        self.flags = flags
        let keyHands = hands.map { Self.keyHand($0, analysis: analyses[$0.handID]) }
        self.keyHands = keyHands
        let summary = snapshot.preflopSpots.map { spot in
            PreflopSummaryLine(
                spot: spot.spot, hands: spot.hands,
                inRange: spot.verdicts[.inRange] ?? 0, borderline: spot.verdicts[.borderline] ?? 0,
                tooLoose: spot.verdicts[.tooLoose] ?? 0, tooTight: spot.verdicts[.tooTight] ?? 0,
                wrongAction: spot.verdicts[.wrongAction] ?? 0,
                examples: Array(keyHands.filter { $0.preflop?.spotKey == spot.spot && $0.preflop?.verdict.isDeviation == true }
                    .map(\.id).prefix(3))
            )
        }
        preflopSummary = summary.isEmpty ? nil : summary
        self.profile = profile.map(ProfileLine.init)
        self.previousLeaks = previousLeaks.isEmpty ? nil : previousLeaks
        self.scope = scope
    }

    public var isSession: Bool { scope?.kind == "session" }

    public func jsonString() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? String(decoding: encoder.encode(self), as: UTF8.self)) ?? "{}"
    }

    // MARK: Mãos

    static func keyHand(_ hand: ParsedHand, analysis: HandAnalysis? = nil) -> KeyHand {
        let bb = Double(hand.bigBlind.value)
        let label: (String) -> String = { player in
            let position = hand.position(of: player)?.rawValue ?? "?"
            return player == ParsedHand.heroName ? "H(\(position))" : position
        }
        func amount(_ cents: Cents) -> String { trim(Double(cents.value) / bb) }

        var parts: [String] = []
        var potBefore = Cents.zero
        let board = hand.boards.first ?? []
        var invested: [String: Cents] = [:]
        var stacks: [String: Cents] = [:], folded = Set<String>()
        for seat in hand.seats where seat.isDealtIn { stacks[seat.player] = seat.startingStack }
        for post in hand.posts { stacks[post.player, default: .zero] = stacks[post.player, default: .zero] - post.amount }
        for post in hand.posts { invested[post.player, default: .zero] = invested[post.player, default: .zero] + post.amount }
        for street in hand.streets.sorted(by: { $0.street < $1.street }) where !street.actions.isEmpty {
            var header: String
            switch street.street {
            case .preflop: header = "PF:"
            case .flop: header = "F [\(board.prefix(3).map(\.description).joined(separator: " "))] \(amount(potBefore))bb:"
            case .turn: header = "T [\(board.count > 3 ? board[3].description : "?")] \(amount(potBefore))bb:"
            case .river: header = "R [\(board.count > 4 ? board[4].description : "?")] \(amount(potBefore))bb:"
            }
            var actions: [String] = []
            var streetInvested: [String: Cents] = street.street == .preflop ? invested : [:]
            for action in street.actions {
                let who = label(action.player)
                let before = streetInvested[action.player] ?? .zero
                defer { stacks[action.player, default: .zero] = stacks[action.player, default: .zero] - ((streetInvested[action.player] ?? .zero) - before) }
                // Aposta efetiva: o que nenhum adversário na mão pode pagar volta para quem apostou.
                let cover = stacks.keys.filter { $0 != action.player && !folded.contains($0) }
                    .map { (stacks[$0] ?? .zero) + (streetInvested[$0] ?? .zero) }.max() ?? .zero
                let allIn = action.isAllIn ? " ai" : ""
                switch action.kind {
                case .fold:
                    actions.append("\(who) f")
                    folded.insert(action.player)
                case .check: actions.append("\(who) x")
                case .call:
                    actions.append("\(who) c\(amount(action.amount))\(allIn)")
                    streetInvested[action.player, default: .zero] = streetInvested[action.player, default: .zero] + action.amount
                case .bet:
                    let to = min(before + action.amount, cover)
                    actions.append("\(who) b\(amount(to - before))\(allIn)")
                    streetInvested[action.player] = to
                case .raise:
                    let to = min(action.toAmount ?? action.amount, cover)
                    actions.append("\(who) r\(amount(to))\(allIn)")
                    streetInvested[action.player] = to
                }
            }
            potBefore = potBefore + streetInvested.values.sum()
            header += " " + actions.joined(separator: ", ")
            parts.append(header)
        }
        // Board que correu depois do all-in.
        let lastStreet = hand.streets.filter { !$0.actions.isEmpty }.map(\.street).max() ?? .preflop
        let known = [0, 3, 4, 5][lastStreet.rawValue]
        if board.count > known {
            parts.append("Board " + hand.boards.map { $0.map(\.description).joined(separator: " ") }.joined(separator: " / "))
        }

        let heroStack = hand.hero?.startingStack ?? .zero
        let net = hand.heroNet
        let allIn = AllInEV.compute(for: hand)
        return KeyHand(
            id: hand.handID,
            position: hand.heroPosition?.rawValue ?? "?",
            cards: hand.heroCards.map(\.description).joined(separator: " "),
            stackBB: round(Double(heroStack.value) / bb, 1),
            netBB: round(Double(net.value) / bb, 1),
            luckBB: allIn.map { round(Double($0.luck.value) / bb, 1) },
            showdown: hand.shownCards.count >= 2,
            line: parts.joined(separator: " | "),
            shown: nil,
            outcome: outcome(hand, analysis: analysis, label: label),
            preflop: PreflopClassifier.check(hand),
            // A primeira decisão pré-flop já vai em `preflop` quando o spot é coberto.
            decisions: analysis.map { analysis in
                analysis.decisions.filter { decision in
                    // A primeira decisão coberta pelos ranges já vai em `preflop`; só entra aqui pelo tamanho fora da faixa.
                    decision.reason != nil && (decision.basis != .referenceRange || decision.sizing.map { $0.verdict != .good } == true)
                }
                    .map { DecisionLine($0, bigBlind: hand.bigBlind) }
            },
            postflopPosition: postflopPosition(hand),
            preflopRaise: preflopRaise(hand)
        )
    }

    static func outcome(_ hand: ParsedHand, analysis: HandAnalysis?, label: (String) -> String) -> Outcome? {
        // Com mais de um board não existe uma mão final só.
        guard hand.boards.count == 1, let board = hand.boards.first else { return nil }
        var made: [String: [String: String]] = [:]
        for (player, cards) in hand.shownCards where player != ParsedHand.heroName && cards.count == 2 {
            for (street, count) in [(Street.flop, 3), (.turn, 4), (.river, 5)] where board.count >= count {
                guard let strength = HandStrength(hole: cards, board: Array(board.prefix(count))) else { continue }
                made[label(player), default: [:]][name(street)] = snake(strength.made.rawValue)
            }
        }
        guard !made.isEmpty else { return nil }
        var equity: [String: Double] = [:]
        for decision in analysis?.decisions ?? [] {
            if let value = decision.equityVsShown { equity[name(decision.street)] = round(value * 100, 1) }
        }
        return Outcome(villainMade: made, heroEquity: equity.isEmpty ? nil : equity)
    }

    static func name(_ street: Street) -> String {
        switch street {
        case .preflop: "preflop"
        case .flop: "flop"
        case .turn: "turn"
        case .river: "river"
        }
    }

    static func snake(_ name: String) -> String {
        name.reduce(into: "") { $0 += $1.isUppercase ? "_" + $1.lowercased() : String($1) }
    }

    static func preflopRaise(_ hand: ParsedHand) -> String? {
        let raises = hand.actions(on: .preflop).count { $0.kind == .raise }
        return raises == 0 ? nil : raises == 1 ? "raise" : "\(raises + 1)bet"
    }

    static func postflopPosition(_ hand: ParsedHand) -> String? {
        let folded = Set(hand.actions(on: .preflop).filter { $0.kind == .fold }.map(\.player))
        let active = hand.seats.filter { $0.isDealtIn && !folded.contains($0.player) }.map(\.player)
        guard (hand.boards.first?.count ?? 0) >= 3, active.contains(ParsedHand.heroName),
              let mine = hand.position(of: ParsedHand.heroName)?.postflopOrder else { return nil }
        let others = active.filter { $0 != ParsedHand.heroName }.compactMap { hand.position(of: $0)?.postflopOrder }
        guard let first = others.min(), let last = others.max(), others.count == active.count - 1 else { return nil }
        return mine > last ? "ip" : mine < first ? "oop" : "middle"
    }

    // MARK: Formatação

    static func round(_ value: Double, _ digits: Int) -> Double {
        let factor = pow(10, Double(digits))
        return (value * factor).rounded() / factor
    }

    static func trim(_ value: Double) -> String {
        let rounded = round(value, 2)
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }
}

extension CoachExport {
    /// Escolhe as mãos-chave: maiores potes por |resultado| e os all-ins mais azarados/sortudos.
    /// - Parameter candidates: (hand ID, net bb, sorte em bb ou nil).
    /// - Parameter deviations: mãos com desvio pré-flop e o spot (`PreflopSpotCounts.deviationSpot`). Entram até
    ///   3 por spot, no máximo `limit / 3` no total, para o resumo pré-flop ter exemplos que o coach pode citar.
    public static func selectKeyHands(_ candidates: [(id: String, netBB: Double, luckBB: Double?)],
                                      deviations: [(id: String, spot: String)] = [], limit: Int = 20) -> [String] {
        var chosen: [String] = []
        func add(_ id: String) { if !chosen.contains(id), chosen.count < limit { chosen.append(id) } }
        let allIns = candidates.filter { $0.luckBB != nil }.sorted { abs($0.luckBB!) > abs($1.luckBB!) }
        for hand in allIns.prefix(limit / 3) { add(hand.id) }
        var perSpot: [String: Int] = [:]
        var examples = 0
        let netByID = Dictionary(candidates.map { ($0.id, abs($0.netBB)) }, uniquingKeysWith: { a, _ in a })
        for hand in deviations.sorted(by: { (netByID[$0.id] ?? 0) > (netByID[$1.id] ?? 0) }) where examples < limit / 3 {
            guard perSpot[hand.spot, default: 0] < 3, !chosen.contains(hand.id) else { continue }
            perSpot[hand.spot, default: 0] += 1
            examples += 1
            add(hand.id)
        }
        for hand in candidates.sorted(by: { abs($0.netBB) > abs($1.netBB) }) { add(hand.id) }
        return chosen
    }
}
