/// Análise local de cada decisão do Hero numa mão, street por street. Sem rede e sem custo.
///
/// Pré-flop: a primeira decisão é julgada pelos ranges de referência (`PreflopClassifier`); as seguintes, pela equity
/// contra o range do raiser e o preço. Potes com limp, squeezes e o resto do que os ranges não cobrem usam uma
/// referência aproximada (`ApproximateReference`).
/// Pós-flop heads-up: cada street é resolvida pelo `PostflopSolver` a partir dos ranges estimados dos dois, e o
/// veredito é o EV que a ação perde para a melhor opção no equilíbrio. O GTO vale para esses ranges e tamanhos.
/// Pós-flop com três ou mais: equity contra ranges aproximados (`PostflopModel`) e pot odds.
/// Todo bet ou raise tem ainda um segundo veredito, só do tamanho (`SizingRead`).
public struct HandAnalysis: Hashable, Sendable {
    public enum Verdict: String, Hashable, Sendable, CaseIterable, Comparable {
        case good, fine, questionable, mistake

        public static func < (lhs: Verdict, rhs: Verdict) -> Bool {
            allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
        }
    }

    public enum Severity: String, Hashable, Sendable {
        /// Até 3 bb, de 3 a 10 bb e acima disso.
        case minor, moderate, severe

        init(evLossBB: Double) { self = evLossBB < 3 ? .minor : evLossBB <= 10 ? .moderate : .severe }
    }

    /// Por que a decisão recebeu o veredito. Sem texto: a UI monta a frase no idioma do app.
    public enum Reason: String, Hashable, Sendable {
        // Pré-flop, pelos ranges de referência.
        case inRange, borderline, tooLoose, tooTight, wrongAction
        // Enfrentando aposta.
        case callWithOdds, callCloseToOdds, callWithoutOdds
        case foldWithoutOdds, foldWithEquity, foldStrongHand
        case valueRaise, semiBluffRaise, bluffRaise
        // Sem aposta para pagar.
        case valueBet, semiBluffBet, bluffBet, thinBet
        case checkBehindStrong
        /// Check com equity de valor, mas com gente ou streets pela frente; e check sem equity para apostar por valor.
        case checkWithValue, checkStandard
        /// Call ou fold pré-flop contra um oponente com perfil: a referência, corrigida pela equity que o perfil dá ou tira.
        case versusProfile
        /// Pote com limp: não aumentou uma mão premium; ou viu o flop de graça no BB.
        case missedRaise, freeCheck
        // Heads-up, pelo solver.
        /// Ação do equilíbrio, ou com EV igual ao da melhor.
        case gtoFollows
        /// Perde pouco EV.
        case gtoSmallLoss
        /// Perde EV relevante: a melhor opção é outra.
        case gtoLoss
    }

    /// De onde vem o veredito da ação, do mais forte ao mais fraco.
    public enum Basis: String, Hashable, Sendable {
        /// Equilíbrio heads-up para os ranges estimados.
        case solver
        /// Range de referência pré-flop do spot.
        case referenceRange
        /// Preço contra um range estimado, ou referência aproximada. Não é GTO.
        case approximate
    }

    /// Papel da ação na mão.
    public enum Role: String, Hashable, Sendable {
        /// `probeBet`: Hero age primeiro numa street depois de outra pessoa ter a iniciativa.
        /// `barrel`: segue apostando depois de ter apostado na street anterior.
        /// `stab`: aposta quando todos deram check antes dele, sem ter a iniciativa.
        case open, isoRaise, threeBet, fourBet, cbet, donkBet, checkRaise, probeBet, barrel, stab
    }

    public enum Note: Hashable, Sendable {
        /// Primeira decisão pré-flop comparada com o range de referência.
        case preflop(PreflopCheck)
        /// Spot pré-flop que os ranges não cobrem (limp, 3bet, straddle, stack fora da faixa...).
        case preflopNotCovered
        case strength(HandStrength)
        /// Equity mínima para pagar, só em call e fold: a pagar / (pote depois do call). `afterRake`: já sem rake e
        /// jackpot. No call pré-flop com flop pela frente o preço é o bruto, porque a equity realizada já desconta o rake.
        case potOdds(needed: Double, afterRake: Bool)
        /// Quanto a ação perde em bb pelo preço, quando não há solver.
        case priceLoss(Double)
        /// Tamanho da aposta em fração do pote (raise: o aumento sobre o pote depois do call).
        case betSize(potFraction: Double)
        /// Equity contra o range estimado dos oponentes ativos.
        case equityVsRange(Double, opponents: Int)
        /// Parte da equity que o call pré-flop costuma realizar (posição e jogabilidade). Só sem all-in.
        case realizedEquity(Double)
        /// Equity contra as cartas que os oponentes mostraram depois (só para revisar, o Hero não sabia).
        case equityVsShown(Double)
        case role(Role)
        /// Solução do solver para esta decisão (só heads-up no pós-flop).
        case gto(GTORead)
        /// Julgamento do tamanho de um bet ou raise.
        case sizing(SizingRead)
    }

    /// Ponto de virada de um call no river: o que tem que ser verdade para ele dar lucro.
    public struct TurningPoint: Hashable, Sendable {
        /// Fração das vezes em que o oponente precisa ter mão pior que a do Hero (empate vale meia), já com rake.
        public let needed: Double
        /// Fração estimada para o range dele nesta análise.
        public let estimated: Double

        public var isCallProfitable: Bool { estimated >= needed }
    }

    public struct Decision: Hashable, Sendable, Identifiable {
        /// Ordem da ação do Hero na mão (0 = primeira).
        public let id: Int
        public let street: Street
        public let action: Action
        /// Pote antes da ação, incluindo as apostas na mesa.
        public let potBefore: Cents
        public let toCall: Cents
        public let notes: [Note]
        /// Veredito da ação (fold, check, call, bet ou raise). O tamanho tem o dele em `sizing`.
        public let verdict: Verdict?
        public let reason: Reason?

        public var equityVsRange: Double? {
            notes.lazy.compactMap { if case let .equityVsRange(e, _) = $0 { e } else { nil } }.first
        }

        /// Equity que se compara com o preço: a realizada, quando houver.
        public var priceEquity: Double? { realizedEquity ?? equityVsRange }

        /// Só em call e fold pré-flop julgados pelo preço, com flop pela frente.
        public var realizedEquity: Double? {
            notes.lazy.compactMap { if case let .realizedEquity(e) = $0 { e } else { nil } }.first
        }

        public var equityVsShown: Double? {
            notes.lazy.compactMap { if case let .equityVsShown(e) = $0 { e } else { nil } }.first
        }

        public var potOdds: Double? {
            notes.lazy.compactMap { if case let .potOdds(needed, _) = $0 { needed } else { nil } }.first
        }

        /// Só em call e fold no river contra um oponente: ali a equity é a chance de ele ter mão pior. `needed` não
        /// depende das frequências estimadas do perfil, então vale para a leitura que o usuário tiver do oponente.
        public var turningPoint: TurningPoint? {
            guard street == .river, let needed = potOdds else { return nil }
            return notes.lazy.compactMap {
                if case let .equityVsRange(estimated, 1) = $0 { TurningPoint(needed: needed, estimated: estimated) } else { nil }
            }.first
        }

        /// Veredito só do tamanho. `nil` em fold, check e call.
        public var sizing: SizingRead? {
            notes.lazy.compactMap { if case let .sizing(read) = $0 { read } else { nil } }.first
        }

        /// O pior entre a ação e o tamanho.
        public var overallVerdict: Verdict? { [verdict, sizing?.verdict].compactMap(\.self).max() }

        public var basis: Basis? {
            guard verdict != nil else { return nil }
            if gto != nil { return .solver }
            if reason == .versusProfile { return .approximate }
            return notes.contains { if case .preflop = $0 { true } else { false } } ? .referenceRange : .approximate
        }

        /// EV em bb que a escolha da ação perde, sem contar o tamanho: do solver ou, sem ele, do preço. `nil` quando
        /// não dá para calcular.
        public var evLossBB: Double? {
            gto?.actionLoss ?? notes.lazy.compactMap { if case let .priceLoss(loss) = $0 { loss } else { nil } }.first
        }

        /// Peso de um erro, em bb perdidos. `nil` fora de `mistake` ou sem como estimar.
        public var severity: Severity? {
            guard verdict == .mistake else { return nil }
            if let evLossBB { return Severity(evLossBB: evLossBB) }
            // Entrar com uma mão fora do range, ou de limp, custa uma fração do que foi investido, bem menos de 3 bb.
            // Foldar mão do núcleo pode custar mais, e aí não há estimativa.
            return reason == .tooLoose || reason == .wrongAction ? .minor : nil
        }

        /// Veredito para cor e ícone: um erro leve não pesa na tela como um grave.
        public var visualVerdict: Verdict? {
            [actionVisualVerdict, sizing?.visualVerdict].compactMap(\.self).max()
        }

        /// O mesmo, só da ação.
        public var actionVisualVerdict: Verdict? { severity == .minor ? .questionable : verdict }

        public var gto: GTORead? {
            notes.lazy.compactMap { if case let .gto(read) = $0 { read } else { nil } }.first
        }

        public var strength: HandStrength? {
            notes.lazy.compactMap { if case let .strength(strength) = $0 { strength } else { nil } }.first
        }
    }

    /// Situação no começo de cada street que o Hero jogou.
    public struct StreetContext: Hashable, Sendable, Identifiable {
        public let street: Street
        public let board: [Card]
        public let pot: Cents
        /// Menor stack entre o Hero e o maior oponente ativo.
        public let effectiveStack: Cents
        public let opponents: Int
        public var id: Street { street }

        /// Stack-to-pot ratio; `nil` no pré-flop.
        public var spr: Double? {
            guard street > .preflop, pot.value > 0 else { return nil }
            return Double(effectiveStack.value) / Double(pot.value)
        }
    }

    public let handID: String
    public let bigBlind: Cents
    public let streets: [StreetContext]
    public let decisions: [Decision]

    /// Pior veredito da mão (para destacar na lista).
    public var worstVerdict: Verdict? { decisions.compactMap(\.overallVerdict).max() }

    public func decisions(on street: Street) -> [Decision] { decisions.filter { $0.street == street } }

    // MARK: Limiares

    /// Margem de equity abaixo das pot odds ainda aceita num call (odds implícitas, draws).
    static func callMargin(_ street: Street) -> Double {
        switch street {
        case .preflop, .flop: 0.12
        case .turn: 0.08
        case .river: 0.04
        }
    }

    /// Equity acima das pot odds a partir da qual o fold é questionável.
    static let foldMargin = 0.12
    static let valueThreshold = 0.6
    static let bluffThreshold = 0.35
    static let checkBehindThreshold = 0.75

    /// Veredito pelo EV perdido no equilíbrio. Em fração do pote, com um piso em bb para potes pequenos.
    /// A margem da faixa boa cobre a exploitability que sobra no solver e os tamanhos que a árvore não tem.
    static func verdict(evLoss: Double, potFraction: Double) -> (Verdict, Reason) {
        if potFraction <= 0.015 || evLoss <= 0.1 { return (.good, .gtoFollows) }
        if potFraction <= 0.05 || evLoss <= 0.3 { return (.fine, .gtoSmallLoss) }
        if potFraction <= 0.12 || evLoss <= 1 { return (.questionable, .gtoLoss) }
        return (.mistake, .gtoLoss)
    }

    // MARK: Construção

    public init(hand: ParsedHand, hero: String = ParsedHand.heroName, samples: Int = 10_000,
                precision: SolverPrecision = .standard, villainStyles: [String: VillainStyle] = [:]) {
        handID = hand.handID
        bigBlind = hand.bigBlind
        let board = hand.boards.first ?? []
        let heroCards = hand.heroCards

        var stacks: [String: Cents] = [:]
        for seat in hand.seats where seat.isDealtIn { stacks[seat.player] = seat.startingStack }
        var committed: [String: Cents] = [:]
        var collected = Cents.zero
        var folded = Set<String>()

        func put(_ player: String, _ amount: Cents, dead: Bool = false) {
            guard amount.value > 0 else { return }
            stacks[player] = (stacks[player] ?? .zero) - amount
            if dead { collected = collected + amount } else { committed[player] = (committed[player] ?? .zero) + amount }
        }
        for post in hand.posts {
            switch post.kind {
            case .missedBlind: put(post.player, post.amount, dead: true)
            case .straddle: put(post.player, post.amount - (committed[post.player] ?? .zero))
            case .smallBlind, .bigBlind: put(post.player, post.amount)
            }
        }

        let preflopCheck = PreflopClassifier.check(hand, hero: hero)
        var preflopAggressor: String?
        var previousStreetAggressor: String?
        var currentStreetAggressor: String?
        var streetContexts: [StreetContext] = []
        var decisions: [Decision] = []
        var tracker = RangeTracker(hand: hand, hero: hero, precision: precision, styles: villainStyles)

        for streetActions in hand.streets.sorted(by: { $0.street < $1.street }) {
            let street = streetActions.street
            if street > .preflop {
                previousStreetAggressor = currentStreetAggressor
                currentStreetAggressor = nil
                collected = collected + committed.values.sum()
                committed = [:]
            }
            let visible = Array(board.prefix([0, 3, 4, 5][street.rawValue]))
            let active = { stacks.keys.filter { !folded.contains($0) } }
            if !folded.contains(hero), stacks[hero] != nil {
                let opponents = active().filter { $0 != hero }
                let biggest = opponents.map { (stacks[$0] ?? .zero) + (committed[$0] ?? .zero) }.max() ?? .zero
                let heroTotal = (stacks[hero] ?? .zero) + (committed[hero] ?? .zero)
                streetContexts.append(StreetContext(street: street, board: visible,
                                                    pot: collected + committed.values.sum(),
                                                    effectiveStack: min(heroTotal, biggest), opponents: opponents.count))
            }

            var reads: [DecisionRead] = []
            if street > .preflop, streetActions.actions.contains(where: { $0.player == hero }) {
                reads = tracker.read(board: visible, actions: streetActions.actions, players: Array(active()),
                                     stacks: stacks, pot: collected)
            }
            var heroActionsThisStreet = 0
            var raisesThisStreet = 0
            var betThisStreet = false
            var heroChecked = false
            for (index, action) in streetActions.actions.enumerated() {
                let mine = committed[action.player] ?? .zero
                if action.player == hero {
                    // Preço pela aposta efetiva: o que passa do stack do Hero não está em jogo para ele.
                    let limit = mine + (stacks[hero] ?? .zero)
                    let matched = committed.values.map { min($0, limit) }
                    let maxCommitted = matched.max() ?? .zero
                    let pot = collected + matched.sum()
                    let toCall = min(maxCommitted - mine, (stacks[hero] ?? .zero))
                    let opponents = active().filter { $0 != hero }
                    // Total na street com que o Hero põe em jogo tudo o que alguém ainda pode pagar.
                    let cover = opponents.map { (committed[$0] ?? .zero) + (stacks[$0] ?? .zero) }.max() ?? .zero
                    let decision = Self.decide(
                        hand: hand, hero: hero, heroCards: heroCards, street: street, index: index, action: action,
                        visible: visible, pot: pot, toCall: toCall, maxCommitted: maxCommitted, maximum: min(limit, cover),
                        opponents: opponents, isFirstPreflop: street == .preflop && !decisions.contains { $0.street == .preflop },
                        preflopCheck: preflopCheck, raisesThisStreet: raisesThisStreet, betThisStreet: betThisStreet,
                        heroChecked: heroChecked, preflopAggressor: preflopAggressor,
                        previousStreetAggressor: street == .flop ? preflopAggressor : previousStreetAggressor,
                        closesAction: index == streetActions.actions.count - 1,
                        read: reads.indices.contains(heroActionsThisStreet) ? reads[heroActionsThisStreet] : nil,
                        inPosition: Self.isInPosition(hand, hero: hero, against: preflopAggressor),
                        raiserAllIn: preflopAggressor.map { (stacks[$0] ?? .zero).value <= 0 } ?? false,
                        id: decisions.count, samples: samples, villainStyles: villainStyles)
                    heroActionsThisStreet += 1
                    decisions.append(decision)
                }

                switch action.kind {
                case .fold: folded.insert(action.player)
                case .check:
                    if action.player == hero { heroChecked = true }
                case .call, .bet: put(action.player, action.amount)
                case .raise: put(action.player, (action.toAmount ?? action.amount) - mine)
                }
                if action.isAggressive {
                    betThisStreet = true
                    if action.kind == .raise || street > .preflop { raisesThisStreet += 1 }
                    if street == .preflop { preflopAggressor = action.player }
                    currentStreetAggressor = action.player
                }
            }
        }
        self.streets = streetContexts
        self.decisions = decisions
    }

    /// Se o Hero age depois de `player` no pós-flop (SB e BB agem primeiro).
    private static func isInPosition(_ hand: ParsedHand, hero: String, against player: String?) -> Bool {
        guard let mine = hand.position(of: hero), let player, let other = hand.position(of: player) else { return false }
        return mine.postflopOrder > other.postflopOrder
    }

    private static func decide(
        hand: ParsedHand, hero: String, heroCards: [Card], street: Street, index: Int, action: Action,
        visible: [Card], pot: Cents, toCall: Cents, maxCommitted: Cents, maximum: Cents, opponents: [String], isFirstPreflop: Bool,
        preflopCheck: PreflopCheck?, raisesThisStreet: Int, betThisStreet: Bool, heroChecked: Bool,
        preflopAggressor: String?, previousStreetAggressor: String?, closesAction: Bool,
        read: DecisionRead?, inPosition: Bool, raiserAllIn: Bool, id: Int, samples: Int,
        villainStyles: [String: VillainStyle]
    ) -> Decision {
        var notes: [Note] = []
        var verdict: Verdict?
        var reason: Reason?

        // Papel da ação.
        if action.isAggressive {
            let role: Role? = switch street {
            case .preflop:
                raisesThisStreet == 0
                    ? (hand.actions(on: .preflop).prefix(index).contains { $0.kind == .call } ? .isoRaise : .open)
                    : raisesThisStreet == 1 ? .threeBet : .fourBet
            default:
                if heroChecked, action.kind == .raise {
                    .checkRaise
                } else if action.kind == .bet, !betThisStreet {
                    if preflopAggressor == hero, street == .flop {
                        .cbet
                    } else if let aggressor = preflopAggressor, aggressor != hero, opponents.contains(aggressor),
                              street == .flop, !hand.actions(on: .flop).prefix(index).contains(where: { $0.player == aggressor }) {
                        .donkBet
                    } else if street > .flop, previousStreetAggressor == hero {
                        .barrel
                    } else if hand.actions(on: street).prefix(index).contains(where: { $0.kind == .check }) {
                        .stab
                    } else if street > .flop {
                        .probeBet
                    } else {
                        nil
                    }
                } else {
                    nil
                }
            }
            if let role { notes.append(.role(role)) }
        }

        // Força da mão (pós-flop).
        let strength = HandStrength(hole: heroCards, board: visible)
        if let strength { notes.append(.strength(strength)) }

        // Pot odds e tamanho.
        // No pré-flop o preço só conta enfrentando raise (completar o big blind num open não é "pagar").
        let facingBet = toCall.value > 0 && (street > .preflop || raisesThisStreet > 0)
        let opensFlop = street == .preflop && !action.isAllIn && !raiserAllIn
        let finalPot = Double((pot + toCall).value)
        let netPot = opensFlop ? finalPot : finalPot - GGRake(hand: hand).fees(pot: finalPot)
        let needed: Double? = facingBet ? Double(toCall.value) / netPot : nil
        if let needed, action.kind == .call || action.kind == .fold {
            notes.append(.potOdds(needed: needed, afterRake: !opensFlop))
        }
        /// Perda em bb de um call ou fold contra essa equity, pelo mesmo pote do preço.
        func priceLoss(_ equity: Double, _ needed: Double) -> Double {
            let gain = (equity - needed) * netPot / Double(max(hand.bigBlind.value, 1))
            return max(0, action.kind == .call ? -gain : gain)
        }
        /// Total do bet ou raise na street, sem o que passa do stack de quem pode pagar.
        let effectiveTo = min(action.kind == .raise ? action.toAmount ?? action.amount : maxCommitted + action.amount, maximum)
        var potFraction = 0.0
        if street > .preflop, action.isAggressive, (pot + toCall).value > 0 {
            potFraction = Double(max(0, (effectiveTo - maxCommitted).value)) / Double((pot + toCall).value)
            notes.append(.betSize(potFraction: potFraction))
        }
        // Tamanho: solver quando há; senão, faixa de referência. Um raise que só cobre o stack do outro é um call.
        let before = hand.actions(on: .preflop).prefix(index)
        let lastRaise = before.lastIndex { $0.kind == .raise }
        let limpers = before.prefix { $0.kind != .raise }.count { $0.kind == .call }
        let callers = lastRaise.map { before[($0 + 1)...].count { $0.kind == .call } } ?? 0
        let isAllIn = action.isAllIn || effectiveTo >= maximum
        if let gto = read?.gto {
            if let sizing = SizingRead(gto) { notes.append(.sizing(sizing)) }
        } else if action.isAggressive, effectiveTo > maxCommitted {
            let bb = Double(max(hand.bigBlind.value, 1))
            notes.append(.sizing(street == .preflop
                ? .preflop(raiseTo: Double(effectiveTo.value) / bb, .init(
                    raises: raisesThisStreet, limpers: limpers, callers: callers,
                    facing: Double(max(maxCommitted, hand.bigBlind).value) / bb, position: hand.position(of: hero),
                    inPosition: raisesThisStreet > 0 ? inPosition : limpers == 1 && before.contains { $0.kind == .call && hand.position(of: $0.player) == .sb },
                    maximum: Double(maximum.value) / bb))
                : .multiway(potFraction: potFraction, street: street, isRaise: action.kind == .raise, isAllIn: isAllIn)))
        }

        // Pré-flop: primeira decisão pelos ranges.
        if street == .preflop, isFirstPreflop {
            if let preflopCheck {
                notes.insert(.preflop(preflopCheck), at: 0)
                (verdict, reason) = switch preflopCheck.verdict {
                case .inRange: (.good, .inRange)
                case .borderline: (.fine, .borderline)
                case .tooLoose: (.mistake, .tooLoose)
                case .tooTight: (.mistake, .tooTight)
                case .wrongAction: (.mistake, .wrongAction)
                }
            } else {
                notes.insert(.preflopNotCovered, at: 0)
            }
        }
        // Sem raise na frente e fora dos ranges (limp, stack, mesa de dois): referência aproximada.
        let holeClass = HoleCardClass(cards: heroCards)
        if street == .preflop, verdict == nil, raisesThisStreet == 0, let holeClass {
            if let judged = ApproximateReference.unraised(action.kind, holeClass, position: hand.position(of: hero), limpers: limpers,
                                                          headsUpTable: hand.tableSize == 2) {
                (verdict, reason) = (judged.verdict, judged.reason)
            }
        }

        // Equity contra o range estimado: pós-flop sempre; pré-flop só enfrentando raise (oponentes que já entraram).
        guard heroCards.count == 2 else { return Decision(id: id, street: street, action: action, potBefore: pot, toCall: toCall, notes: notes, verdict: verdict, reason: reason) }
        let relevant: [String] = street == .preflop
            ? (toCall.value > 0 && raisesThisStreet > 0
                ? opponents.filter { player in hand.actions(on: .preflop).prefix(index).contains { $0.player == player && $0.isVoluntary } }
                : [])
            : opponents
        var equity: Double?
        var ranges: [ComboRange] = []
        if !relevant.isEmpty {
            ranges = relevant.sorted().map { player in
                read?.opponents[player] ?? VillainRange.preflop(
                    player, in: hand, before: street == .preflop ? index : .max, style: villainStyles[player] ?? .gto).range
            }
            equity = RangeEquity.equity(hero: heroCards, board: visible, opponents: ranges, samples: samples,
                                        seed: 0xA11_E9 &+ UInt64(id))
            if let equity { notes.append(.equityVsRange(equity, opponents: relevant.count)) }

            let shown = relevant.compactMap { hand.shownCards[$0] }
            if shown.count == relevant.count, shown.allSatisfy({ $0.count == 2 }) {
                let all = [heroCards] + shown
                if Set(all.flatMap { $0 } + visible).count == all.count * 2 + visible.count {
                    let shares = EquityCalculator(samples: 5_000).equities(hands: all, board: visible)
                    notes.append(.equityVsShown(shares[0]))
                }
            }
        }

        if let gto = read?.gto {
            notes.append(.gto(gto))
            (verdict, reason) = Self.verdict(evLoss: gto.actionLoss, potFraction: gto.actionLoss / gto.potBB)
        }

        enum Reference { case core, borderline, outside }
        /// Se a referência continua com a mão. `nil` onde não há referência e o preço já julga sozinho.
        func referenceContinues(_ holeClass: HoleCardClass) -> Reference? {
            if isFirstPreflop {
                return switch preflopCheck?.expected {
                case .threeBet, .call, .raise: .core
                case .mixed: .borderline
                case .fold: .outside
                case nil: nil
                }
            }
            guard let ranges = VillainRange.continuing(raises: raisesThisStreet, position: hand.position(of: hero)) else { return nil }
            if ranges.call.core.union(ranges.raise.core).contains(holeClass) { return .core }
            return ranges.call.all.union(ranges.raise.all).contains(holeClass) ? .borderline : nil
        }
        // Call já all-in de um dos lados vai direto para o showdown.
        let goesToShowdown = action.isAllIn || raiserAllIn
        /// Quanto o call pré-flop ganha em bb sobre o fold, com a equity que a mão realiza.
        func callGain(_ equity: Double, _ needed: Double) -> (realized: Double, bb: Double) {
            let realized = goesToShowdown ? equity : equity * (holeClass.map { PreflopPrice.realization($0, inPosition: inPosition) } ?? 1)
            return (realized, (realized - needed) * netPot / Double(max(hand.bigBlind.value, 1)))
        }
        /// Veredito de um call ou fold pelo que o call ganha.
        func priceVerdict(_ gain: Double) -> Verdict {
            if action.kind == .fold { return gain <= PreflopPrice.fineLoss ? .good : .questionable }
            return gain >= 0 ? .good : gain >= -PreflopPrice.fineLoss ? .fine
                : gain >= -PreflopPrice.questionableLoss ? .questionable : .mistake
        }

        // Contra um perfil, call e fold que a referência julgaria: ela é mais fina que o preço, então vale como ponto de
        // partida (mão que continua não perde, mão de fora não ganha), e o perfil soma a diferença de equity.
        if street == .preflop, let equity, let needed, let holeClass, action.kind == .call || action.kind == .fold,
           reason != .wrongAction,
           relevant.count == 1, let style = villainStyles[relevant[0]], style != .gto,
           let reference = referenceContinues(holeClass) {
            let gtoRange = VillainRange.preflop(relevant[0], in: hand, before: index).range
            if let gtoEquity = RangeEquity.equity(hero: heroCards, board: [], opponents: [gtoRange], samples: samples,
                                                  seed: 0xA11_E9 &+ UInt64(id)) {
                let versusGTO = callGain(gtoEquity, needed).bb, versusStyle = callGain(equity, needed)
                let start = switch reference {
                case .core: max(versusGTO, 0)
                case .borderline: 0.0
                case .outside: min(versusGTO, 0)
                }
                let gain = start + versusStyle.bb - versusGTO
                if !goesToShowdown { notes.append(.realizedEquity(versusStyle.realized)) }
                notes.append(.priceLoss(max(0, action.kind == .call ? -gain : gain)))
                return Decision(id: id, street: street, action: action, potBefore: pot, toCall: toCall, notes: notes,
                                verdict: priceVerdict(gain), reason: .versusProfile)
            }
        }

        // A primeira decisão pré-flop coberta pelos ranges já tem veredito.
        guard verdict == nil, !(street == .preflop && isFirstPreflop && preflopCheck != nil), let equity else {
            return Decision(id: id, street: street, action: action, potBefore: pot, toCall: toCall, notes: notes, verdict: verdict, reason: reason)
        }

        // Pré-flop contra raise: preço com a equity que a mão realiza, não a crua.
        // Mão que a referência usa para continuar não é julgada pelo preço, que é uma média mais grosseira.
        if street == .preflop, let holeClass,
           let reference = VillainRange.continuing(raises: raisesThisStreet, position: hand.position(of: hero)),
           reference.call.all.union(reference.raise.all).contains(holeClass) {
            let core = reference.call.core.union(reference.raise.core).contains(holeClass)
            (verdict, reason) = switch action.kind {
            case .fold: core ? (.questionable, .tooTight) : (.fine, .borderline)
            default: core ? (.good, .inRange) : (.fine, .borderline)
            }
        } else if let needed, street == .preflop, action.kind == .call || action.kind == .fold {
            let (realized, gain) = callGain(equity, needed)
            if !goesToShowdown { notes.append(.realizedEquity(realized)) }
            notes.append(.priceLoss(priceLoss(realized, needed)))
            let judged = priceVerdict(gain)
            verdict = judged
            reason = switch (action.kind, judged) {
            case (.call, .good): .callWithOdds
            case (.call, .fine): .callCloseToOdds
            case (.call, _): .callWithoutOdds
            case (_, .good): .foldWithoutOdds
            default: .foldWithEquity
            }
        } else if street == .preflop {
            if let holeClass, action.kind == .raise {
                (verdict, reason) = ApproximateReference.reraise(
                    holeClass, raises: raisesThisStreet, callers: callers, position: hand.position(of: hero),
                    opener: before.first { $0.kind == .raise }.flatMap { hand.position(of: $0.player) })
            }
        } else if let needed {
            // Antes do river a equity crua não é o EV: o resto da mão ainda conta.
            if street == .river || action.isAllIn, action.kind == .call || action.kind == .fold {
                notes.append(.priceLoss(priceLoss(equity, needed)))
            }
            switch action.kind {
            case .fold:
                if let strength, strength.made.isStrong, !action.isAllIn, equity >= needed {
                    (verdict, reason) = (.questionable, .foldStrongHand)
                } else if equity >= needed + foldMargin {
                    (verdict, reason) = (.questionable, .foldWithEquity)
                } else {
                    (verdict, reason) = (.fine, .foldWithoutOdds)
                }
            case .call:
                if equity >= needed {
                    (verdict, reason) = (.good, .callWithOdds)
                } else if equity + callMargin(street) >= needed {
                    (verdict, reason) = (.fine, .callCloseToOdds)
                } else {
                    (verdict, reason) = (street == .river ? .mistake : .questionable, .callWithoutOdds)
                }
            case .raise:
                if equity >= valueThreshold {
                    (verdict, reason) = (.good, .valueRaise)
                } else if strength?.hasStrongDraw == true {
                    (verdict, reason) = (.fine, .semiBluffRaise)
                } else {
                    verdict = ApproximateReference.bluff(equity: equity, potFraction: potFraction, opponents: ranges, board: visible)
                    reason = .bluffRaise
                }
            case .check, .bet:
                break
            }
        } else {
            switch action.kind {
            case .bet, .raise:
                if equity >= valueThreshold {
                    (verdict, reason) = (.good, .valueBet)
                } else if strength?.hasStrongDraw == true {
                    (verdict, reason) = (.fine, .semiBluffBet)
                } else if equity < bluffThreshold {
                    verdict = ApproximateReference.bluff(equity: equity, potFraction: potFraction, opponents: ranges, board: visible)
                    reason = .bluffBet
                } else if street == .river, equity < 0.5 {
                    // No river, aposta fina sem estar à frente do range que paga.
                    (verdict, reason) = (.questionable, .thinBet)
                } else {
                    (verdict, reason) = (.fine, .thinBet)
                }
            case .check:
                (verdict, reason) = ApproximateReference.check(equity: equity, closesAction: closesAction)
            case .fold, .call:
                break
            }
        }
        return Decision(id: id, street: street, action: action, potBefore: pot, toCall: toCall, notes: notes, verdict: verdict, reason: reason)
    }
}
