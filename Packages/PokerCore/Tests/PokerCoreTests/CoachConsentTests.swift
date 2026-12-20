import Foundation
import Testing
@testable import PokerCore

@Suite("Consentimento do coach")
struct CoachConsentTests {
    private func defaults() -> UserDefaults {
        let name = "CoachConsentTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func semAceiteNaoEnvia() {
        #expect(!CoachConsent.allowsSending(nil))
        #expect(CoachConsent.load(from: defaults()) == nil)
    }

    @Test func aceiteDaVersaoAtualLibera() {
        let store = defaults()
        let consent = CoachConsent(acceptedAt: Date(timeIntervalSince1970: 1_797_000_000))
        consent.save(to: store)
        let loaded = CoachConsent.load(from: store)
        #expect(loaded == consent)
        #expect(loaded?.version == CoachConsent.currentVersion)
        #expect(CoachConsent.allowsSending(loaded))
    }

    @Test func versaoAntigaVoltaAPedir() {
        let old = CoachConsent(version: CoachConsent.currentVersion - 1, acceptedAt: .now)
        #expect(!old.isCurrent)
        #expect(!CoachConsent.allowsSending(old))
    }

    @Test func revogarApaga() {
        let store = defaults()
        CoachConsent(acceptedAt: .now).save(to: store)
        CoachConsent.revoke(in: store)
        #expect(!CoachConsent.allowsSending(CoachConsent.load(from: store)))
    }

    @Test func dadoCorrompidoContaComoSemAceite() {
        let store = defaults()
        store.set(Data("lixo".utf8), forKey: CoachConsent.defaultsKey)
        #expect(CoachConsent.load(from: store) == nil)
    }

    /// Sustenta o que a tela de consentimento promete: o export não leva hand history, nomes nem mesa.
    @Test func exportNaoLevaDadosExcluidos() throws {
        let hands = CoachTests.hands
        let json = CoachTests.export(keyHands: hands).jsonString()
        #expect(!json.contains("rawText"))
        #expect(!json.contains("*** "), "texto do hand history")
        #expect(!json.contains(ParsedHand.heroName), "nome do Hero")
        let tables = Set(hands.map(\.tableName))
        for table in tables { #expect(!json.contains(table), "mesa \(table)") }
        // Hashes dos oponentes (só os que têm letra, para não confundir com dígitos de IDs e valores).
        let opponents = Set(hands.flatMap(\.seats).map(\.player))
            .filter { $0 != ParsedHand.heroName && $0.contains(where: \.isLetter) }
        #expect(!opponents.isEmpty)
        let tokens = Set(json.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        for name in opponents { #expect(!tokens.contains(name), "oponente \(name)") }
    }
}
