extension StakeTier {
    /// O que o coach pode assumir dos adversários (texto para o LLM, não para a UI). Fica no export, e não no
    /// prompt fixo, para o prompt ser igual em qualquer limite (cache). De NL50 para cima só afirma o que há em
    /// dado aberto (regulares do GG, Bluffaces MDA, dezembro de 2026).
    var poolNote: String {
        switch self {
        case .micro:
            "NL2 a NL5: o pool folda demais para steals e paga demais pós-flop com mãos fracas."
        case .low:
            "NL10 a NL25: o pool folda demais para steals e paga demais pós-flop com mãos fracas."
        case .mid:
            "NL50 a NL100: mais regulares, com 3bet mais frequente que nos limites menores. Não presuma que o pool "
                + "folda ou paga demais; baseie os exploits nas mãos do JSON."
        case .high:
            "NL200 ou mais: maioria de regulares, com 3bet frequente. Não presuma que o pool folda ou paga demais; "
                + "baseie os exploits nas mãos do JSON. O rake é menor que nos limites baixos: a defesa do BB pode "
                + "aparecer como too_loose em `preflop` sem ser erro."
        }
    }
}
