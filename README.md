# PokerPanel

App macOS (depois iOS) para importar hand histories do GGPoker (NLHE cash), acompanhar stats e resultado por posição e, mais tarde, receber conselhos de IA a cada sessão.

Stack: SwiftUI + SwiftData, Swift 6 com strict concurrency, sem dependências externas.

## Estrutura

- `Packages/PokerCore`: pacote puro (só Foundation) com domínio, parser do GGPoker e stats. Inclui o `ggtool` de linha de comando.
- App macOS: `PokerPanel.xcodeproj` (target `PokerPanel` com `Persistence/` e `Features/`, testes em `PokerPanelTests`).

## Marcos

- [x] M1: domínio + parser (44.139 mãos reais sem avisos)
- [x] M2: stats (contadores batem com o summary JSON antigo)
- [x] M3: persistência e importação (SwiftData)
- [x] M4: UI de importação (arquivos, pastas e arrastar), dashboard com faixas NL10 e resultado por posição
- [x] M5: lista de mãos com filtros, replayer e all-in EV (curva real vs ajustada)
- [x] M6: coach com IA (Claude Opus 5.5 via API, chave no Keychain, relatórios salvos, export JSON copiável)

## Testes

```
cd Packages/PokerCore
swift test
POKER_HISTORY_DIR=~/Documents/Poker/_GGPoker/_AllHandHistoryGGPoker swift test --filter FullHistory
```
