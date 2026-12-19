# PokerPanel

App macOS (depois iOS) para importar hand histories do GGPoker (NLHE cash), acompanhar stats e resultado por posição e, mais tarde, receber conselhos de IA a cada sessão.

Stack: SwiftUI + SwiftData, Swift 6 com strict concurrency, sem dependências externas.

## Estrutura

- `Packages/PokerCore`: pacote puro (só Foundation) com domínio, parser do GGPoker e stats. Inclui o `ggtool` de linha de comando.
- App macOS (target `PokerPanel`, com Persistence e UI): entra no M3/M4.

## Marcos

- [x] M1: domínio + parser (44.139 mãos reais sem avisos)
- [x] M2: stats (contadores batem com o summary JSON antigo)
- [ ] M3: persistência e importação (SwiftData)
- [ ] M4: UI de importação e dashboard

## Testes

```
cd Packages/PokerCore
swift test
POKER_HISTORY_DIR=~/Documents/Poker/_GGPoker/_AllHandHistoryGGPoker swift test --filter FullHistory
```
