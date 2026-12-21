/// Extrai os contadores de uma mão do ponto de vista do Hero. Função pura: o resultado é
/// persistido junto da mão e somado depois. Suba `version` sempre que uma definição mudar,
/// para o app recalcular a partir do texto bruto.
public enum HandFacts {
    public static let version = 3

    /// Mão em que o Hero participou de verdade: pôs fichas por vontade própria (call, bet ou raise em
    /// qualquer street) ou chegou ao showdown. Só postar blind (ou straddle) e foldar/checar não conta.
    /// Derivado de fatos que já existem, então não exige subir `version` nem recalcular o histórico.
    public static func isActive(_ facts: StatCounts) -> Bool {
        facts["vpip"] > 0 || facts["af_betraise"] > 0 || facts["af_call"] > 0 || facts["wtsd"] > 0
    }

    public static func extract(from hand: ParsedHand, hero: String = ParsedHand.heroName) -> StatCounts {
        var c = StatCounts()
        guard let heroSeat = hand.seats.first(where: { $0.player == hero && $0.isDealtIn }) else { return c }
        let position = heroSeat.position

        c.increment("hands")
        if let position { c.increment("hands_pos|\(position.rawValue)") }
        c.increment("hands_tablesize|\(hand.tableSize)")
        let stackBB = Double(heroSeat.startingStack.value) / Double(hand.bigBlind.value)
        c.increment("hands_herostack|" + (stackBB < 60 ? "<60" : stackBB < 90 ? "60-90" : stackBB <= 110 ? "90-110" : ">110"))

        let preflop = PreflopReplay(hand: hand, hero: hero, position: position)
        c.merge(preflop.counts)
        // v3: primeira decisão pré-flop contra os ranges de referência.
        if let check = PreflopClassifier.check(hand, hero: hero) {
            c.increment("pf_spot|\(check.spotKey)")
            c.increment("pf_\(check.verdict.rawValue)|\(check.spotKey)")
        }

        let postflop = PostflopFacts(hand: hand, hero: hero, position: position, preflopAggressor: preflop.lastRaiser)
        c.merge(postflop.counts)

        // Resultado e rake.
        let net = hand.net(for: hero)
        let netBB = Double(net.value) / Double(hand.bigBlind.value)
        c.add("net_bb", netBB)
        if let position { c.add("net_bb_pos|\(position.rawValue)", netBB) }
        c.add("net_usd", Double(net.value) / 100)

        // All-in EV (v2): resultado ajustado = EV nas mãos de all-in antes do river, real nas demais.
        let allIn = AllInEV.compute(for: hand, hero: hero)
        let evNet = allIn?.evNet ?? net
        c.add("ev_net_bb", Double(evNet.value) / Double(hand.bigBlind.value))
        c.add("ev_net_usd", Double(evNet.value) / 100)
        if let allIn {
            c.increment("allin_hands")
            c.add("allin_luck_bb", Double(allIn.luck.value) / Double(hand.bigBlind.value))
        }
        if postflop.sawFlop {
            let potType = preflop.raiseCount <= 1 ? "SRP" : preflop.raiseCount == 2 ? "3bet" : "4bet+"
            c.increment("flop_hands_\(potType)")
            c.add("flop_net_bb_\(potType)", netBB)
        }
        if postflop.wentToShowdown {
            c.add("sd_net_bb", netBB)
        } else if postflop.sawFlop {
            c.add("nonsd_flop_net_bb", netBB)
        }
        let invested = hand.invested[hero] ?? .zero
        if hand.pot.total.value > 0, invested.value > 0 {
            let share = Double(invested.value) / Double(hand.pot.total.value)
            c.add("rake_paid_usd", Double(hand.pot.rake.value) * share / 100)
            c.add("jackpot_paid_usd", Double(hand.pot.jackpot.value) * share / 100)
        }
        return c
    }
}

// MARK: - Pré-flop

private struct PreflopReplay {
    var counts = StatCounts()
    /// Quem deu o último raise do pré-flop (agressor pré-flop).
    var lastRaiser: String?
    /// Total de raises no pré-flop: 0-1 = pote simples (SRP), 2 = 3bet, 3+ = 4bet+.
    var raiseCount = 0

    init(hand: ParsedHand, hero: String, position: Position?) {
        var raises = 0
        var limpers = 0
        var callers = 0
        var opener: String?
        var raiseNumber: [String: Int] = [:]
        var heroActed = false
        var heroLimped = false
        var handledVs3bet = false
        var handledVs4bet = false
        var handledLimpFacedRaise = false
        var vpip = false
        var pfr = false

        for action in hand.actions(on: .preflop) {
            if action.player == hero {
                if action.isVoluntary { vpip = true }
                if action.kind == .raise { pfr = true }

                if !heroActed {
                    heroActed = true
                    firstDecision(action, raises: raises, limpers: limpers, callers: callers,
                                  opener: opener.flatMap(hand.position(of:)), position: position)
                    if action.kind == .call, raises == 0 { heroLimped = true }
                } else {
                    if raiseNumber[hero] == 1, raises == 2, !handledVs3bet {
                        handledVs3bet = true
                        counts.increment("vs_3bet_opp", position: position)
                        counts.increment("4bet_opp")
                        switch action.kind {
                        case .fold: counts.increment("vs_3bet_fold", position: position)
                        case .call: counts.increment("vs_3bet_call", position: position)
                        case .raise:
                            counts.increment("vs_3bet_4bet", position: position)
                            counts.increment("4bet")
                        default: break
                        }
                    }
                    if raiseNumber[hero] == 2, raises == 3, !handledVs4bet {
                        handledVs4bet = true
                        counts.increment("3bet_faced_4bet")
                        switch action.kind {
                        case .fold: counts.increment("vs_4bet_fold")
                        case .call: counts.increment("vs_4bet_call")
                        case .raise: counts.increment("vs_4bet_5bet")
                        default: break
                        }
                    }
                    if heroLimped, raises >= 1, !handledLimpFacedRaise {
                        handledLimpFacedRaise = true
                        counts.increment("limp_faced_raise")
                        switch action.kind {
                        case .fold: counts.increment("limp_faced_raise_fold")
                        case .call: counts.increment("limp_faced_raise_call")
                        case .raise: counts.increment("limp_faced_raise_raise")
                        default: break
                        }
                    }
                }
            }

            switch action.kind {
            case .raise:
                raises += 1
                callers = 0
                if raises == 1 { opener = action.player }
                raiseNumber[action.player] = raises
                lastRaiser = action.player
            case .call:
                if raises == 0 { limpers += 1 } else { callers += 1 }
            default:
                break
            }
        }

        raiseCount = raises
        if vpip { counts.increment("vpip", position: position) }
        if pfr { counts.increment("pfr", position: position) }
    }

    private mutating func firstDecision(
        _ action: Action, raises: Int, limpers: Int, callers: Int, opener: Position?, position: Position?
    ) {
        let pos = position?.rawValue ?? "?"
        let isLate = position == .co || position == .btn || position == .sb

        switch raises {
        case 0 where limpers == 0:
            counts.increment("rfi_opp|\(pos)")
            if isLate { counts.increment("steal_opp", position: position) }
            if action.kind == .raise {
                counts.increment("rfi|\(pos)")
                if isLate { counts.increment("steal", position: position) }
            } else if action.kind == .call {
                counts.increment("open_limp|\(pos)")
            }
        case 0:
            counts.increment("vs_limp_opp")
            if action.kind == .raise { counts.increment("iso_raise") }
            if action.kind == .call { counts.increment("over_limp") }
        case 1:
            counts.increment("3bet_opp", position: position)
            if callers + limpers > 0 { counts.increment("squeeze_opp") }
            if limpers == 0, callers == 0 { counts.increment("vs_open_noCaller_opp|\(pos)") }
            let verb: String
            switch action.kind {
            case .raise:
                verb = "3bet"
                counts.increment("3bet", position: position)
                if callers + limpers > 0 { counts.increment("squeeze") }
            case .call: verb = "call"
            default: verb = "fold"
            }
            counts.increment("vs_open_\(verb)|\(pos)")
            if position == .bb {
                counts.increment("bb_vs_open_opp")
                counts.increment("bb_vs_open_\(verb)")
                if let opener {
                    counts.increment("bb_vs_\(opener.rawValue)_open_opp")
                    counts.increment("bb_vs_\(opener.rawValue)_open_\(verb)")
                    let openerIsLate = opener == .co || opener == .btn || opener == .sb
                    if openerIsLate, limpers == 0, callers == 0 {
                        counts.increment("bb_vs_steal_opp")
                        counts.increment("bb_vs_steal_\(verb)")
                    }
                }
            } else if position == .sb {
                counts.increment("sb_vs_open_opp")
                counts.increment("sb_vs_open_\(verb)")
            }
        case 2:
            counts.increment("cold_vs_3bet_opp")
            counts.increment("4bet_opp")
            switch action.kind {
            case .fold: counts.increment("cold_vs_3bet_fold")
            case .call: counts.increment("cold_vs_3bet_call")
            case .raise:
                counts.increment("cold_vs_3bet_4bet")
                counts.increment("4bet")
            default: break
            }
        default:
            counts.increment("cold_vs_4bet+_opp")
        }
    }
}

// MARK: - Pós-flop

private struct PostflopFacts {
    var counts = StatCounts()
    var sawFlop = false
    var wentToShowdown = false

    init(hand: ParsedHand, hero: String, position: Position?, preflopAggressor: String?) {
        let preflopFolds = Set(hand.actions(on: .preflop).filter { $0.kind == .fold }.map(\.player))
        let dealt = hand.seats.filter(\.isDealtIn).map(\.player)
        let flopDealt = (hand.boards.first?.count ?? 0) >= 3
        sawFlop = flopDealt && !preflopFolds.contains(hero)
        guard sawFlop else { return }
        counts.increment("saw_flop", position: position)

        let playersOnFlop = dealt.filter { !preflopFolds.contains($0) }.count
        let flop = hand.actions(on: .flop)
        let turn = hand.actions(on: .turn)
        let river = hand.actions(on: .river)

        // Agressividade (AF) por street.
        for (street, actions) in [("flop", flop), ("turn", turn), ("river", river)] {
            for action in actions where action.player == hero {
                if action.isAggressive {
                    counts.increment("af_betraise")
                    counts.increment("af_betraise_\(street)")
                } else if action.kind == .call {
                    counts.increment("af_call")
                    counts.increment("af_call_\(street)")
                }
            }
        }

        // C-bet do Hero (flop, turn, river em sequência).
        if preflopAggressor == hero {
            let flopResult = Self.continuation(actions: flop, hero: hero)
            if flopResult.hadOpportunity {
                let size = playersOnFlop > 2 ? "mw" : "hu"
                counts.increment("cbet_flop_opp", position: position)
                counts.increment("cbet_flop_opp_\(size)")
                if flopResult.bet {
                    counts.increment("cbet_flop", position: position)
                    counts.increment("cbet_flop_\(size)")
                }
            }
            if flopResult.bet {
                let turnResult = Self.continuation(actions: turn, hero: hero)
                if turnResult.hadOpportunity {
                    counts.increment("cbet_turn_opp")
                    if turnResult.bet { counts.increment("cbet_turn") }
                }
                if turnResult.bet {
                    let riverResult = Self.continuation(actions: river, hero: hero)
                    if riverResult.hadOpportunity {
                        counts.increment("cbet_river_opp")
                        if riverResult.bet { counts.increment("cbet_river") }
                    }
                }
            }
        }

        // Fold to c-bet no flop: o agressor pré-flop faz a primeira aposta e o Hero responde sem raise no meio.
        if let aggressor = preflopAggressor, aggressor != hero,
           let betIndex = flop.firstIndex(where: { $0.isAggressive }),
           flop[betIndex].player == aggressor, flop[betIndex].kind == .bet {
            for action in flop[(betIndex + 1)...] {
                if action.player == hero {
                    counts.increment("f2cb_opp")
                    switch action.kind {
                    case .fold: counts.increment("f2cb_fold")
                    case .call: counts.increment("f2cb_call")
                    case .raise: counts.increment("f2cb_raise")
                    default: break
                    }
                    break
                }
            }
        }

        // Showdown: o Hero não foldou e ao menos um oponente também não.
        let folded = Set(hand.streets.flatMap(\.actions).filter { $0.kind == .fold }.map(\.player))
        let remaining = dealt.filter { !folded.contains($0) }
        wentToShowdown = remaining.contains(hero) && remaining.count >= 2
        if wentToShowdown {
            counts.increment("wtsd")
            if (hand.collected[hero] ?? .zero).value > 0 { counts.increment("wsd") }
        }
    }

    /// Na street: o Hero teve a chance de apostar primeiro (ninguém apostou antes dele)?
    /// Apostou? Depois de apostar, levou raise?
    static func continuation(actions: [Action], hero: String) -> (hadOpportunity: Bool, bet: Bool, facedRaise: Bool) {
        guard let heroIndex = actions.firstIndex(where: { $0.player == hero }) else { return (false, false, false) }
        let betBefore = actions[..<heroIndex].contains { $0.isAggressive }
        guard !betBefore else { return (false, false, false) }
        let bet = actions[heroIndex].kind == .bet
        let raisedAfter = bet && actions[(heroIndex + 1)...].contains { $0.kind == .raise }
        return (true, bet, raisedAfter)
    }
}
