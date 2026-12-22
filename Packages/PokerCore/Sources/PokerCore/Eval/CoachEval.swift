import Foundation

/// Conjunto de avaliação do coach: exports congelados do histórico real, gerados sem o app (mesma lógica do
/// `AppModel.buildCoachExport`), e as métricas do `CoachVerifier` sobre as respostas.
public enum CoachEval {
    // MARK: Manifesto

    /// Lista do que entra na avaliação. Só chaves de sessão e datas: os exports são regenerados do histórico.
    public struct Manifest: Codable, Hashable, Sendable {
        public var entries: [Entry]
        public init(entries: [Entry]) { self.entries = entries }
    }

    public struct Entry: Codable, Hashable, Sendable {
        public enum Kind: String, Codable, Sendable {
            /// Uma sessão, pela chave (ID da primeira mão).
            case session
            /// Período de datas, inclusivo, no fuso local (`yyyy-MM-dd`).
            case period
            /// As últimas `lastHands` mãos do histórico.
            case lastHands
        }

        public var id: String
        public var kind: Kind
        public var sessionKey: String?
        public var start: String?
        public var end: String?
        public var lastHands: Int?
        /// "pt-BR" ou "en".
        public var language: String
        /// Leaks da "análise anterior" (chaves da taxonomia), com o valor tirado do período `previousStart...previousEnd`.
        public var previousLeaks: [String]?
        public var previousStart: String?
        public var previousEnd: String?
        /// Por que esta entrada está no conjunto.
        public var note: String?

        public init(id: String, kind: Kind, sessionKey: String? = nil, start: String? = nil, end: String? = nil,
                    lastHands: Int? = nil, language: String = "pt-BR", previousLeaks: [String]? = nil,
                    previousStart: String? = nil, previousEnd: String? = nil, note: String? = nil) {
            self.id = id
            self.kind = kind
            self.sessionKey = sessionKey
            self.start = start
            self.end = end
            self.lastHands = lastHands
            self.language = language
            self.previousLeaks = previousLeaks
            self.previousStart = previousStart
            self.previousEnd = previousEnd
            self.note = note
        }
    }

    public enum EvalError: Error, CustomStringConvertible {
        case sessionNotFound(String)
        case badDate(String)
        case emptyRange(String)

        public var description: String {
            switch self {
            case let .sessionNotFound(key): "sessão \(key) não encontrada no histórico"
            case let .badDate(text): "data inválida: \(text) (use yyyy-MM-dd)"
            case let .emptyRange(id): "\(id): nenhuma mão no recorte"
            }
        }
    }

    // MARK: Histórico

    /// Histórico carregado uma vez: mãos únicas por ID, facts, sessões e perfil.
    public struct History: Sendable {
        public struct Session: Hashable, Sendable {
            public let key: String
            public let start: Date
            public let end: Date
            public let handIDs: [String]
            public let tables: Int
            public let netBB: Double
            public let luckBB: Double
        }

        public let hands: [ParsedHand]
        let index: [String: Int]
        let facts: [StatCounts]
        public let sessions: [Session]
        public let profile: PlayerProfile?
        let calendar: Calendar

        /// - Parameter hands: em qualquer ordem; duplicadas por ID ficam só uma vez.
        public init(hands: [ParsedHand], calendar: Calendar = .current) {
            var seen = Set<String>()
            let unique = hands.filter { seen.insert($0.handID).inserted }.sorted { $0.playedAt < $1.playedAt }
            self.hands = unique
            self.calendar = calendar
            index = Dictionary(uniqueKeysWithValues: unique.enumerated().map { ($1.handID, $0) })
            facts = unique.map { HandFacts.extract(from: $0) }

            let netBB = unique.map(Self.netBB)
            let luckBB = unique.map(Self.luckBB)
            let lookup = index
            sessions = SessionGrouping.group(unique.map { (id: $0.handID, playedAt: $0.playedAt) }).map { group in
                let positions = group.handIDs.compactMap { lookup[$0] }
                return Session(key: group.handIDs.first ?? "", start: group.start, end: group.end, handIDs: group.handIDs,
                               tables: Set(positions.map { unique[$0].tableName }).count,
                               netBB: positions.reduce(0) { $0 + netBB[$1] },
                               luckBB: positions.reduce(0) { $0 + (luckBB[$1] ?? 0) })
            }

            // Perfil como no app: últimas 10 mil mãos e histórico inteiro.
            if unique.isEmpty {
                profile = nil
            } else {
                let newestFirst = Array(facts.reversed())
                let recentFacts = newestFirst.prefix(PlayerProfile.recentWindow)
                let recent = Array(recentFacts).merged(), lifetime = newestFirst.merged()
                let evRecent = recentFacts.map { $0.sum("ev_net_bb") }, evLifetime = newestFirst.map { $0.sum("ev_net_bb") }
                let newestStakes = unique.reversed().map { Stake($0) }
                let built = PlayerProfile(recent: recent, lifetime: lifetime,
                                          recentStdDevPer100: PlayerProfile.stdDevPer100(perHandBB: evRecent),
                                          lifetimeStdDevPer100: PlayerProfile.stdDevPer100(perHandBB: evLifetime),
                                          recentReference: BenchmarkSet(countsByStake: Self.byStake(Array(zip(newestStakes, recentFacts)))),
                                          lifetimeReference: BenchmarkSet(countsByStake: Self.byStake(Array(zip(newestStakes, newestFirst)))))
                profile = built.recentType.type == .unknown ? nil : built
            }
        }

        static func byStake(_ facts: [(Stake, StatCounts)]) -> [Stake: StatCounts] {
            Dictionary(grouping: facts, by: \.0).mapValues { $0.map(\.1).merged() }
        }

        static func netBB(_ hand: ParsedHand) -> Double {
            Double(hand.heroNet.value) / Double(max(1, hand.bigBlind.value))
        }

        static func luckBB(_ hand: ParsedHand) -> Double? {
            AllInEV.compute(for: hand).map { Double($0.luck.value) / Double(max(1, hand.bigBlind.value)) }
        }

        func day(_ text: String) throws -> Date {
            let parts = text.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3,
                  let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else {
                throw EvalError.badDate(text)
            }
            return date
        }

        /// Intervalo do primeiro instante de `start` ao último de `end`.
        func range(_ start: String, _ end: String) throws -> ClosedRange<Date> {
            let lower = try day(start)
            let upper = try calendar.date(byAdding: DateComponents(day: 1, second: -1), to: day(end)) ?? day(end)
            return lower...max(lower, upper)
        }

        // MARK: Export

        /// Export de um conjunto de mãos (posições em `hands`), como o app monta para o coach.
        func export(positions: [Int], label: String, scope: CoachExport.Scope, previousLeaks: [CoachExport.PreviousLeak],
                    analyses: [String: HandAnalysis] = [:]) -> CoachExport {
            let counts = Self.byStake(positions.map { (Stake(hands[$0]), facts[$0]) })
            let ids = Set(positions.map { hands[$0].handID })
            let sessionsIn = sessions.filter { ids.contains($0.key) }
            let candidates = positions.reversed().map { position -> (id: String, netBB: Double, luckBB: Double?) in
                let hand = hands[position]
                return (hand.handID, Self.netBB(hand), Self.luckBB(hand))
            }
            let deviations = positions.reversed().compactMap { position -> (id: String, spot: String)? in
                PreflopSpotCounts.deviationSpot(in: facts[position]).map { (hands[position].handID, $0) }
            }
            let keyIDs = CoachExport.selectKeyHands(candidates, deviations: deviations)
            let keyHands = keyIDs.compactMap { index[$0].map { hands[$0] } }
            let first = positions.map { hands[$0].playedAt }.min() ?? .distantPast
            let last = positions.map { hands[$0].playedAt }.max() ?? .distantPast
            return CoachExport(snapshot: DashboardSnapshot(countsByStake: counts), sessions: sessionsIn.count, period: label,
                               start: sessionsIn.first?.start ?? first, end: sessionsIn.last?.end ?? last,
                               keyHands: keyHands, profile: profile, previousLeaks: previousLeaks, scope: scope, analyses: analyses)
        }

        public func hand(_ id: String) -> ParsedHand? { index[id].map { hands[$0] } }

        func positions(in range: ClosedRange<Date>) -> [Int] {
            hands.indices.filter { range.contains(hands[$0].playedAt) }
        }

        /// - Parameter analyses: leitura das mãos-chave por ID, como o app manda. Sem ela, `decisions` fica de fora.
        public func export(for entry: Entry, analyses: [String: HandAnalysis] = [:]) throws -> CoachExport {
            let previous = try previousLeaks(for: entry)
            switch entry.kind {
            case .session:
                guard let key = entry.sessionKey, let session = sessions.first(where: { $0.key == key }) else {
                    throw EvalError.sessionNotFound(entry.sessionKey ?? "?")
                }
                let positions = session.handIDs.compactMap { index[$0] }
                let scope = CoachExport.Scope.session(start: session.start, end: session.end, hands: positions.count, tables: session.tables)
                return export(positions: positions, label: Self.sessionLabel(session.start), scope: scope, previousLeaks: previous, analyses: analyses)
            case .period:
                let range = try range(entry.start ?? "", entry.end ?? entry.start ?? "")
                let positions = positions(in: range)
                guard !positions.isEmpty else { throw EvalError.emptyRange(entry.id) }
                return export(positions: positions, label: "\(entry.start ?? "") a \(entry.end ?? "")", scope: .period, previousLeaks: previous, analyses: analyses)
            case .lastHands:
                let count = entry.lastHands ?? PlayerProfile.recentWindow
                let positions = Array(hands.indices.suffix(count))
                guard !positions.isEmpty else { throw EvalError.emptyRange(entry.id) }
                return export(positions: positions, label: "Últimas \(positions.count) mãos", scope: .period, previousLeaks: previous, analyses: analyses)
            }
        }

        /// `previousLeaks` com o valor da stat no período anterior indicado na entrada.
        func previousLeaks(for entry: Entry) throws -> [CoachExport.PreviousLeak] {
            guard let keys = entry.previousLeaks, !keys.isEmpty, let start = entry.previousStart else { return [] }
            let end = entry.previousEnd ?? start
            let base = export(positions: positions(in: try range(start, end)), label: "anterior", scope: .period, previousLeaks: [])
            return keys.enumerated().compactMap { offset, raw in
                guard let key = LeakKey(rawValue: raw) else { return nil }
                let value = base.value(for: key).map { v -> Double in
                    if case let .stat(stat, _) = key, stat.kind != .percentage { return CoachExport.round(v, 2) }
                    return CoachExport.round(v * 100, 1)
                }
                return CoachExport.PreviousLeak(leakKey: raw, title: raw, priority: offset + 1, date: end, valueThen: value)
            }
        }

        static func sessionLabel(_ date: Date) -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "pt_BR")
            formatter.dateFormat = "d MMM HH:mm"
            return "Sessão \(formatter.string(from: date))"
        }

        func dayString(_ date: Date) -> String {
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        }

        // MARK: Manifesto padrão

        /// Escolha determinística de até 10 entradas: 4 sessões normais (2 ganhando, 2 perdendo), a sessão de maior
        /// sorte/azar, uma sessão pequena, uma com leaks anteriores, uma em inglês, os últimos 30 dias e as últimas
        /// 10 mil mãos. O manifesto é editável; isto é só o ponto de partida.
        public func defaultManifest() -> Manifest {
            var entries: [Entry] = []
            var used = Set<String>()
            let newest = sessions.reversed().map { $0 }
            let normal = newest.filter { (150...600).contains($0.handIDs.count) }

            func take(_ session: Session?, _ id: String, language: String = "pt-BR", previous: (keys: [String], start: String, end: String)? = nil, note: String) {
                guard let session, used.insert(session.key).inserted else { return }
                entries.append(Entry(id: id, kind: .session, sessionKey: session.key, language: language,
                                     previousLeaks: previous?.keys, previousStart: previous?.start, previousEnd: previous?.end, note: note))
            }

            for (n, session) in normal.filter({ $0.netBB > 0 }).prefix(2).enumerated() {
                take(session, "session-win-\(n + 1)", note: "sessão normal, ganhando")
            }
            for (n, session) in normal.filter({ $0.netBB <= 0 }).prefix(2).enumerated() {
                take(session, "session-loss-\(n + 1)", note: "sessão normal, perdendo")
            }
            take(newest.filter { $0.handIDs.count >= 100 && !used.contains($0.key) }.max { abs($0.luckBB) < abs($1.luckBB) },
                 "session-luck", note: "maior |luckBB| em all-ins: separar resultado de decisão")
            take(newest.first { (100..<150).contains($0.handIDs.count) && !used.contains($0.key) }
                    ?? newest.filter { $0.handIDs.count >= 100 && !used.contains($0.key) }.min { $0.handIDs.count < $1.handIDs.count },
                 "session-small", note: "perto do mínimo de 100 mãos: respeitar a amostra")
            if let session = normal.first(where: { !used.contains($0.key) }) {
                // Leaks "anteriores": stats fora da faixa nos 30 dias antes da sessão.
                let end = calendar.date(byAdding: .day, value: -1, to: session.start) ?? session.start
                let start = calendar.date(byAdding: .day, value: -30, to: end) ?? end
                let base = export(positions: positions(in: start...end), label: "anterior", scope: .period, previousLeaks: [])
                let keys = LeakKey.all.filter { key in
                    guard case let .stat(stat, direction) = key, let value = base.value(for: key), let target = key.target(),
                          let line = base.stats.first(where: { $0.id == stat.id }), line.sample >= 100 else { return false }
                    return direction == .high ? value > target.upperBound : value < target.lowerBound
                }.prefix(3).map(\.rawValue)
                if keys.isEmpty {
                    take(session, "session-previous", note: "sessão normal (sem stat fora da faixa no mês anterior)")
                } else {
                    take(session, "session-previous", previous: (Array(keys), dayString(start), dayString(end)),
                         note: "com previousLeaks dos 30 dias anteriores")
                }
            }
            take(normal.first { !used.contains($0.key) }, "session-english", language: "en", note: "resposta em inglês")
            if let last = hands.last?.playedAt {
                let start = calendar.date(byAdding: .day, value: -29, to: last) ?? last
                entries.append(Entry(id: "period-30d", kind: .period, start: dayString(start), end: dayString(last),
                                     note: "últimos 30 dias"))
                entries.append(Entry(id: "last-10k", kind: .lastHands, lastHands: PlayerProfile.recentWindow,
                                     note: "últimas 10 mil mãos: amostra para leak de verdade"))
            }
            return Manifest(entries: entries)
        }
    }
}
