import Foundation
import PokerCore
import Testing
@testable import PokerPanel

@Suite("Explicações das stats")
struct StatInfoTests {
    private static let explained: [Stat] = Stat.v0 + [.rfi]

    @Test(arguments: explained)
    func todaStatTemNomeEExplicacao(stat: Stat) {
        let info = StatInfo.info(for: stat, reference: .standard)
        // O `default` do catálogo usa a própria sigla: stat nova sem texto cai aqui.
        #expect(info.fullName.key != stat.name, "\(stat.id) sem nome completo")
        #expect(info.summary.key != stat.name, "\(stat.id) sem explicação")
        #expect(info.abbreviation == stat.name)
        #expect(StatInfo.info(id: stat.id) != nil, "\(stat.id) fora do glossário")
    }

    @Test(arguments: Stat.v0, StakeTier.allCases)
    func faixaEAmostraVemDosMesmosBenchmarksDoDashboard(stat: Stat, tier: StakeTier) {
        let info = StatInfo.info(for: stat, reference: BenchmarkSet(tier: tier))
        #expect(info.benchmark == tier.benchmarks[stat.id])
        #expect(info.plainText.contains(tier.displayName))
        #expect(info.minimumSample == stat.minimumSample)
        #expect(info.kind == stat.kind)
        #expect(info.rangeText != nil)
    }

    @Test func glossarioSemRepeticao() {
        let ids = StatInfo.catalog.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(ids.count == Self.explained.count + 1)
    }

    @Test func redFlagsDoArquivoDeBenchmarks() throws {
        let vpip = try #require(StatInfo.info(for: .vpip, reference: .standard).redFlagText)
        #expect(vpip.contains("18") && vpip.contains("30"))
        let bbFold = try #require(StatInfo.info(for: .bbFoldVsSteal, reference: .standard).redFlagText)
        #expect(bbFold.contains("65") && !bbFold.contains("45"))
        #expect(StatInfo.info(for: .pfr, reference: .standard).redFlagText == nil)
        #expect(StatInfo.info(for: .rfi, reference: .standard).rangeText == nil)
    }

    @Test func textoCorridoParaTooltip() {
        let text = StatInfo.info(for: .wsd, reference: .standard).plainText
        #expect(text.hasPrefix("W$SD · "))
        #expect(text.contains("52") && text.contains("59") && text.contains("48"))
    }

    /// Todo texto do catálogo tem pt-BR de verdade no String Catalog compilado do app.
    @Test func textosTraduzidosParaPortugues() throws {
        let path = try #require(Bundle.main.path(forResource: "pt-BR", ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        let missing = "__missing__"
        let keys = StatInfo.catalog.flatMap { [$0.fullName.key, $0.summary.key] } + [
            "Winning %@ range: %@", "All stakes", "By stakes", "Stakes", "Red flag below %@ or above %@", "Red flag below %@", "Red flag above %@",
            "Reliable after %@ hands", "Reliable after %@ opportunities", "Reliable after %@ showdowns",
            "Reliable after %@ postflop calls", "About %@", "Stat Glossary", "Stat Glossary…",
        ]
        for key in keys {
            let value = bundle.localizedString(forKey: key, value: missing, table: nil)
            #expect(value != missing && value != key, "sem pt-BR: \(key)")
        }
    }
}
