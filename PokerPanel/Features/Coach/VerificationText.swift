import Foundation
import PokerCore

extension CoachVerification.Issue {
    /// Motivo do selo "Incerto", com o valor e a faixa da stat quando houver.
    func text(_ check: CoachVerification.LeakCheck) -> String {
        let value = check.value.map { v in
            let number = v.formatted(.number.precision(.fractionLength(0...2)))
            return check.target?.hasSuffix("%") == true ? "\(number)%" : number
        } ?? "–"
        let target = check.target ?? "–"
        switch self {
        case .statInRange:
            return String(localized: "The stat is \(value), inside the target range (\(target)): the numbers don't show this leak.",
                          comment: "Coach leak marked uncertain; value and target range of the stat")
        case .oppositeSide:
            return String(localized: "The stat is \(value), on the other side of the target range (\(target)).",
                          comment: "Coach leak marked uncertain; value and target range of the stat")
        case .statMissing:
            return String(localized: "There is no data for this stat in the analyzed hands.")
        case .newFromSingleSession:
            return String(localized: "New leak taken from a single session: confirm it over more hands.")
        }
    }
}
