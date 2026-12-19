# PokerCore

Pacote puro (só Foundation) do Poker Review App: domínio, parser de hand histories do GGPoker e, a partir do M2, stats.

- `Sources/PokerCore/Domain`: Cents, Card, Position, Action, Post, ParsedHand
- `Sources/PokerCore/Parser`: GGParser (texto -> ParseOutput), avisos e rejeições
- `Sources/PokerCore/Stats`: HandFacts (contadores por mão), StatCounts (soma), Stat (definições da v0)
- `Sources/ggtool`: `swift run ggtool parse|stats|facts [--strict] [--verbose] [--month=AAAA-MM] <arquivo ou pasta>...`

Testes: `swift test`. Regressão no histórico completo (fora do repositório):
`POKER_HISTORY_DIR=~/Documents/Poker/_GGPoker/_AllHandHistoryGGPoker swift test --filter FullHistory`
