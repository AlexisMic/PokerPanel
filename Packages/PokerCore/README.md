# PokerCore

Pacote puro (só Foundation) do Poker Review App: domínio, parser de hand histories do GGPoker e, a partir do M2, stats.

- `Sources/PokerCore/Domain`: Cents, Card, Position, Action, Post, ParsedHand
- `Sources/PokerCore/Parser`: GGParser (texto -> ParseOutput), avisos e rejeições
- `Sources/PokerCore/Stats`: HandFacts (contadores por mão), StatCounts (soma), Stat (definições da v0)
- `Sources/ggtool`: `swift run ggtool parse|stats|facts [--strict] [--verbose] [--month=AAAA-MM] <arquivo ou pasta>...`

Testes: `swift test`. Regressão no histórico completo (fora do repositório):
`POKER_HISTORY_DIR=~/Documents/Poker/_GGPoker/_AllHandHistoryGGPoker swift test --filter FullHistory`

## Avaliação do coach (`ggtool eval`)

Conjunto pequeno de exports reais congelados, rodado a cada mudança de prompt ou de export.
Os exports e as respostas ficam fora do git (ex.: `~/Documents/PokerPanel-eval/`).

```sh
H=~/Documents/Poker/_GGPoker/_AllHandHistoryGGPoker
E=~/Documents/PokerPanel-eval
swift run ggtool eval manifest --out $E/manifest.json $H     # escolhe 10 sessões/períodos (editável)
swift run ggtool eval build --manifest $E/manifest.json --dir $E $H
swift run ggtool eval run --dir $E --tag baseline --dry-run  # só grava o corpo do lote
pbpaste | swift run ggtool eval key                           # macOS: guarda a chave copiada no Keychain (uma vez)
swift run ggtool eval run --dir $E --tag baseline              # lote pago (metade do preço); ANTHROPIC_API_KEY tem prioridade
swift run ggtool eval report --dir $E --tag ranges --compare baseline
```
