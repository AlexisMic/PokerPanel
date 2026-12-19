/// Posições de 6-max. Com menos jogadores, somem primeiro UTG, depois HJ, depois CO.
public enum Position: String, Sendable, Codable, CaseIterable {
    case utg = "UTG", hj = "HJ", co = "CO", btn = "BTN", sb = "SB", bb = "BB"
}

enum PositionAssigner {
    /// - Parameters:
    ///   - dealtSeats: assentos com `Dealt to`, em ordem crescente.
    ///   - buttonSeat: assento do botão.
    ///   - smallBlindSeat / bigBlindSeat: quem postou os blinds normais (não missed blind).
    /// Heads-up: quem posta o SB é o botão; marcamos como `.sb`.
    static func assign(
        dealtSeats: [Int], buttonSeat: Int, smallBlindSeat: Int?, bigBlindSeat: Int?
    ) -> [Int: Position] {
        var result: [Int: Position] = [:]
        if let sb = smallBlindSeat { result[sb] = .sb }
        if let bb = bigBlindSeat { result[bb] = .bb }

        // Ordem horária começando no primeiro assento depois do BB (ou do botão, sem BB).
        let anchor = bigBlindSeat ?? smallBlindSeat ?? buttonSeat
        let sorted = dealtSeats.sorted()
        let after = sorted.filter { $0 > anchor } + sorted.filter { $0 <= anchor }
        let others = after.filter { result[$0] == nil }

        // Do último (mais perto do botão) para o primeiro: BTN, CO, HJ, UTG.
        let fromButton: [Position] = [.btn, .co, .hj, .utg]
        for (offset, seat) in others.reversed().enumerated() where offset < fromButton.count {
            result[seat] = fromButton[offset]
        }
        return result
    }
}
