import Testing
@testable import PokerCore

@Suite("Cents e Card")
struct CentsAndCardTests {
    @Test(arguments: [
        ("$13.17", Int64(1317)), ("$0.1", 10), ("$10", 1000), ("0.05", 5), ("$1,234.5", 123_450), ("$0", 0),
    ])
    func parsesMoney(text: String, expected: Int64) {
        #expect(Cents(parsing: text) == Cents(expected))
    }

    @Test(arguments: ["", "$", "$1.234", "abc", "$1.2.3"])
    func rejectsInvalidMoney(text: String) {
        #expect(Cents(parsing: text) == nil)
    }

    @Test func formatsMoney() {
        #expect(Cents(132).description == "$1.32")
        #expect(Cents(-757).description == "-$7.57")
        #expect(Cents(5).description == "$0.05")
    }

    @Test func parsesCards() throws {
        let cards = try #require(Card.cards(inBrackets: "[Kh 3s 6h] [4c]"))
        #expect(cards.map(\.description) == ["Kh", "3s", "6h", "4c"])
        #expect(Card("Td") == Card(rank: .ten, suit: .diamonds))
        #expect(Card("1x") == nil)
    }
}
