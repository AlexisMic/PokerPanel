import Foundation

/// Resultado da conferência determinística de uma resposta do coach contra o export que a gerou.
///
/// O verificador não reescreve a resposta: só marca. Um leak "incerto" é um leak que os números do próprio
/// export contradizem; ele aparece com selo na UI e não entra no acompanhamento (`previousLeaks`, Perfil).
/// Amostra pequena não torna o leak incerto (a análise por sessão depende de repetir leaks com pouca amostra),
/// só fica registrada em `LeakCheck.lowSample` para a UI avisar.
public struct CoachVerification: Hashable, Sendable {
    /// Por que um leak é incerto. Sem texto: a UI traduz.
    public enum Issue: Hashable, Sendable {
        /// A stat do leak está dentro da faixa-alvo.
        case statInRange
        /// A stat está errada, mas do outro lado (ex.: `vpip_high` com VPIP abaixo do piso).
        case oppositeSide
        /// O export não tem valor para a stat do leak.
        case statMissing
        /// Leak de stat que não estava em `previousLeaks`, tirado de uma sessão só.
        case newFromSingleSession
    }

    public struct LeakCheck: Hashable, Sendable {
        public let issues: [Issue]
        /// Valor da métrica no export, na escala de `stats` (porcentagem com 1 casa, AF com 2).
        public let value: Double?
        /// Faixa-alvo como texto do export (ex.: "21-27%"); "0-6" para o gap VPIP-PFR.
        public let target: String?
        /// Amostra abaixo do mínimo: (amostra, mínimo).
        public let lowSample: LowSample?
        /// IDs citados que existem em `keyHands`, na ordem da resposta.
        public let validHandIDs: [String]
        /// IDs citados que não existem no export.
        public let unknownHandIDs: [String]

        public var isUncertain: Bool { !issues.isEmpty }
    }

    public struct LowSample: Hashable, Sendable {
        public let sample: Int
        public let minimum: Int
    }

    /// Avisos de forma e de números. Não mudam o status dos leaks; servem para a avaliação do prompt.
    public enum Warning: Hashable, Sendable {
        case tooManyLeaks(Int)
        case priorities([Int])
        case planSize(Int)
        /// Notas de mão cujo ID não existe no export (descartadas).
        case droppedHandNotes([String])
        /// O export tinha mãos-chave e nenhuma nota válida voltou.
        case noHandNotes
        /// Números citados em `evidence` ou `resultVsLuck` que não aparecem no export.
        case numbersNotFound([String])
    }

    /// Um por leak, na ordem de `advice.leaks`.
    public let leakChecks: [LeakCheck]
    /// Notas de mão com ID que existe no export.
    public let validHandNotes: [CoachAdvice.HandNote]
    public let warnings: [Warning]
    /// Notas de mão que contradizem o fato pré-flop do export (schema 3), numa mão em que o Hero só agiu uma vez:
    /// "good" com desvio do range, ou "mistake" num fold dentro do range. A UI marca como incerta.
    public var contradictedNoteIDs: Set<String> = []

    public var uncertainCount: Int { leakChecks.filter(\.isUncertain).count }
}

public enum CoachVerifier {
    /// Limites da regra de forma (os mesmos do prompt).
    static let maxLeaks = 4
    static let planRange = 2...4

    public static func verify(_ advice: CoachAdvice, export: CoachExport) -> CoachVerification {
        let known = Set(export.keyHands.map(\.id))
        let previousKeys = Set(export.previousLeaks?.map(\.leakKey) ?? [])

        let checks = advice.leaks.map { leak in
            check(leak, export: export, knownHands: known, previousKeys: previousKeys)
        }

        var warnings: [CoachVerification.Warning] = []
        if advice.leaks.count > maxLeaks { warnings.append(.tooManyLeaks(advice.leaks.count)) }
        let priorities = advice.leaks.map(\.priority).sorted()
        if !priorities.isEmpty, priorities != Array(1...priorities.count) { warnings.append(.priorities(priorities)) }
        if !planRange.contains(advice.nextSessionPlan.count) { warnings.append(.planSize(advice.nextSessionPlan.count)) }
        let notes = advice.handNotes.filter { known.contains($0.handID) }
        let dropped = advice.handNotes.map(\.handID).filter { !known.contains($0) }
        if !dropped.isEmpty { warnings.append(.droppedHandNotes(dropped)) }
        if notes.isEmpty, !known.isEmpty { warnings.append(.noHandNotes) }
        let texts = advice.leaks.map { (text: $0.evidence, handIDs: $0.handIDs) } + [(text: advice.resultVsLuck, handIDs: [])]
        let missing = numbersNotFound(in: texts, export: export)
        if !missing.isEmpty { warnings.append(.numbersNotFound(missing)) }

        var result = CoachVerification(leakChecks: checks, validHandNotes: notes, warnings: warnings)
        result.contradictedNoteIDs = contradictedNotes(notes, export: export)
        return result
    }

    // MARK: Leaks

    static func check(_ leak: CoachAdvice.Leak, export: CoachExport, knownHands: Set<String>,
                      previousKeys: Set<String>) -> CoachVerification.LeakCheck {
        let valid = leak.handIDs.filter { knownHands.contains($0) }
        let unknown = leak.handIDs.filter { !knownHands.contains($0) }
        // Relatórios antigos (sem leakKey) e `other` não têm stat para conferir.
        guard let key = leak.leakKey, key != .other else {
            return .init(issues: [], value: nil, target: nil, lowSample: nil, validHandIDs: valid, unknownHandIDs: unknown)
        }

        let line: CoachExport.StatLine? = switch key {
        case let .stat(stat, _): export.stats.first { $0.id == stat.id }
        case .vpipPfrGap: export.stats.first { $0.id == Stat.vpip.id }
        case .other: nil
        }
        let lowSample = line.flatMap { $0.sample < $0.minimumSample ? CoachVerification.LowSample(sample: $0.sample, minimum: $0.minimumSample) : nil }
        let value = export.value(for: key)
        let scale: Double = isPercentage(key) ? 100 : 1
        let shownValue = value.map { CoachExport.round($0 * scale, isPercentage(key) ? 1 : 2) }
        let targetText: String? = switch key {
        case .vpipPfrGap: "0-\(CoachExport.trim(LeakKey.gapTarget.upperBound * 100))"
        default: line?.target
        }

        var issues: [CoachVerification.Issue] = []
        // A faixa é a do export (limite jogado, tabela da época), não a tabela atual.
        if let value, let target = export.target(for: key) {
            // Compara na escala do export (já arredondada), para não marcar como fora um valor que o usuário vê na borda.
            let lower = CoachExport.round(target.lowerBound * scale, 2), upper = CoachExport.round(target.upperBound * scale, 2)
            let shown = shownValue ?? value
            switch key.direction {
            case .high: if shown < lower { issues.append(.oppositeSide) } else if shown <= upper { issues.append(.statInRange) }
            case .low: if shown > upper { issues.append(.oppositeSide) } else if shown >= lower { issues.append(.statInRange) }
            case nil: break
            }
        } else {
            issues.append(.statMissing)
        }
        if export.isSession, !previousKeys.contains(key.rawValue) { issues.append(.newFromSingleSession) }

        return .init(issues: issues, value: shownValue, target: targetText, lowSample: lowSample,
                     validHandIDs: valid, unknownHandIDs: unknown)
    }

    private static func isPercentage(_ key: LeakKey) -> Bool {
        switch key {
        case let .stat(stat, _): stat.kind == .percentage
        case .vpipPfrGap: true
        case .other: false
        }
    }

    // MARK: Notas de mão x range pré-flop

    static func contradictedNotes(_ notes: [CoachAdvice.HandNote], export: CoachExport) -> Set<String> {
        let hands = Dictionary(export.keyHands.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var result: Set<String> = []
        for note in notes {
            guard let hand = hands[note.handID], let preflop = hand.preflop, endsAtFirstDecision(hand.line) else { continue }
            let contradicts = (note.verdict == "good" && preflop.verdict.isDeviation)
                || (note.verdict == "mistake" && preflop.action == .fold && preflop.verdict == .inRange)
            if contradicts { result.insert(note.handID) }
        }
        return result
    }

    /// O Hero agiu uma vez só na mão: a nota só pode ser sobre a primeira decisão pré-flop.
    static func endsAtFirstDecision(_ line: String) -> Bool {
        line.components(separatedBy: "H(").count - 1 == 1
    }

    // MARK: Números no texto

    /// Números de `texts` que não aparecem no export (nem no prompt), com tolerância de arredondamento.
    /// Só confere decimais e inteiros com unidade ("12%", "45 bb", "-90bb"): inteiros soltos costumam ser
    /// contagens, prioridades ou cartas ("T73", set de 77). Além dos números do JSON, aceita:
    /// - tamanhos de aposta das linhas das mãos ("b70.5", "r76", "cb5.5");
    /// - as diferenças real − EV (bb e bb/100);
    /// - a soma do resultado de 2 ou mais mãos que o próprio texto cita (pelo ID no leak ou pela mão, "JTo", "66").
    /// Uma regra mais larga (qualquer diferença entre dois números do export) aceitava quase todo decimal
    /// pequeno, inclusive inventado.
    static func numbersNotFound(in texts: [(text: String, handIDs: [String])], export: CoachExport) -> [String] {
        let results = export.results
        var available = numbers(in: export.jsonString()).map(\.value) + numbers(in: CoachPrompt.system).map(\.value)
        available += export.keyHands.flatMap { betSizes(in: $0.line) }
        available.append(results.netBB - results.evNetBB)
        if let real = results.bbPer100, let ev = results.evBBPer100 { available.append(real - ev) }
        // EV de uma mão de all-in (net − luck) e o EV do período sem ela: "essa mão tinha EV de -65.7bb; fora dela, +20.5bb".
        for hand in export.keyHands {
            guard let luck = hand.luckBB else { continue }
            available += [hand.netBB - luck, results.evNetBB - (hand.netBB - luck)]
        }
        func matches(_ value: Double, _ candidates: [Double]) -> Bool {
            candidates.contains { abs(abs($0) - value) <= max(0.051, abs($0) * 0.005) }
        }
        var missing: [String] = []
        for (text, handIDs) in texts {
            let cited = export.keyHands.filter { handIDs.contains($0.id) || mentions(text, cards: $0.cards) }
            let sums = subsetSums(cited.prefix(10).map(\.netBB))
            for number in numbers(in: text) where !number.isInteger || number.hasUnit {
                let value = abs(number.value)
                if number.isInteger, value <= 10 { continue }
                if !matches(value, available), !matches(value, sums), !missing.contains(number.text) {
                    missing.append(number.text)
                }
            }
        }
        return missing
    }

    /// Mesma conferência para textos sem mãos citadas por ID.
    static func numbersNotFound(in texts: [String], export: CoachExport) -> [String] {
        numbersNotFound(in: texts.map { (text: $0, handIDs: [String]()) }, export: export)
    }

    /// Valores colados nas ações de uma linha de mão: "UTG b70.5" → 70.5, "H 3b8" → 8.
    static func betSizes(in line: String) -> [Double] {
        var result: [Double] = []
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            guard chars[i].isLetter else { i += 1; continue }
            while i < chars.count, chars[i].isLetter { i += 1 }
            let start = i
            while i < chars.count, chars[i].isASCII, chars[i].isNumber || chars[i] == "." { i += 1 }
            if i > start, let value = Double(String(chars[start..<i])) { result.append(value) }
        }
        return result
    }

    /// O texto cita a mão pelas cartas ("Jh Td", "JhTd") ou pela combinação ("JTo", "JT", "66").
    static func mentions(_ text: String, cards: String) -> Bool {
        let parts = cards.split(separator: " ").map(String.init)
        guard parts.count == 2, parts.allSatisfy({ $0.count == 2 }) else { return false }
        let order = Array("23456789TJQKA")
        let ranked = parts.sorted { (order.firstIndex(of: $0.first!) ?? 0) > (order.firstIndex(of: $1.first!) ?? 0) }
        let ranks = String(ranked.map { $0.first! })
        let combos: [String]
        if ranks.first == ranks.last {
            combos = [ranks]
        } else {
            combos = [ranks + (ranked[0].last == ranked[1].last ? "s" : "o"), ranks]
        }
        let raw = [parts.joined(separator: " "), parts.joined(), ranked.joined(separator: " "), ranked.joined()]
        return (combos + raw).contains { token in
            var search = text.startIndex..<text.endIndex
            while let range = text.range(of: token, range: search) {
                let before = range.lowerBound > text.startIndex ? text[text.index(before: range.lowerBound)] : " "
                let after = range.upperBound < text.endIndex ? text[range.upperBound] : " "
                // "JT" não pode ser pedaço de "AJTs"; "JTo" já cobre o caso com sufixo.
                if !before.isLetter, !before.isNumber, !(after.isLetter && token.count == 2 && after != "o" && after != "s"),
                   !after.isNumber {
                    return true
                }
                search = range.upperBound..<text.endIndex
            }
            return false
        }
    }

    /// Somas de 2 ou mais valores (até 10 valores, 1013 somas).
    static func subsetSums(_ values: [Double]) -> [Double] {
        guard values.count >= 2 else { return [] }
        var sums: [Double] = []
        for mask in 1..<(1 << values.count) where mask & (mask - 1) != 0 {
            var total = 0.0
            for (index, value) in values.enumerated() where mask & (1 << index) != 0 { total += value }
            sums.append(total)
        }
        return sums
    }

    /// Números soltos de um texto: aceita sinal, decimal com ponto ou vírgula, e ignora números colados em
    /// letras ("3bet", "HD123"), exceto "bb" ("-90bb"). O hífen entre dois números é faixa ("43-48"), não sinal.
    /// `hasUnit`: seguido de "%" ou "bb" (com ou sem espaço).
    static func numbers(in text: String) -> [(text: String, value: Double, isInteger: Bool, hasUnit: Bool)] {
        let chars = Array(text)
        var result: [(String, Double, Bool, Bool)] = []
        var i = 0
        while i < chars.count {
            guard chars[i].isASCII, chars[i].isNumber else { i += 1; continue }
            let start = i
            let precededByWord = start > 0 && (chars[start - 1].isLetter || chars[start - 1].isNumber || chars[start - 1] == "_")
            while i < chars.count, chars[i].isASCII, chars[i].isNumber { i += 1 }
            var isInteger = true
            if i + 1 < chars.count, chars[i] == "." || chars[i] == ",", chars[i + 1].isASCII, chars[i + 1].isNumber {
                isInteger = false
                i += 1
                while i < chars.count, chars[i].isASCII, chars[i].isNumber { i += 1 }
            }
            let gluedBB = i + 1 < chars.count && chars[i].lowercased() == "b" && chars[i + 1].lowercased() == "b"
                && !(i + 2 < chars.count && chars[i + 2].isLetter)
            let followedByLetter = i < chars.count && chars[i].isLetter && !gluedBB
            guard !precededByWord, !followedByLetter else { continue }
            var literal = String(chars[start..<i])
            let isRange = start > 1 && chars[start - 2].isASCII && chars[start - 2].isNumber
            if start > 0, chars[start - 1] == "-" || chars[start - 1] == "−", !isRange { literal = "-" + literal }
            var j = i
            while j < chars.count, chars[j] == " " { j += 1 }
            let rest = String(chars[j..<min(j + 2, chars.count)]).lowercased()
            let hasUnit = rest.hasPrefix("%") || rest == "bb"
            if let value = Double(literal.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "−", with: "-")) {
                result.append((literal, value, isInteger, hasUnit))
            }
        }
        return result
    }
}
