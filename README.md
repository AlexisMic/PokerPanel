# PokerPanel

App macOS (depois iOS) para importar hand histories do GGPoker (NLHE cash), acompanhar stats e resultado por posição e, mais tarde, receber conselhos de IA a cada sessão.

Stack: SwiftUI + SwiftData, Swift 6 com strict concurrency, sem dependências externas.

## Estrutura

- `Packages/PokerCore`: pacote puro (só Foundation) com domínio, parser do GGPoker e stats. Inclui o `ggtool` de linha de comando.
- `Packages/PokerCore/Sources/PokerSolver`: solver de GTO heads-up pós-flop (CFR com desconto), sem dependências. O replayer e o coach
  usam para julgar cada decisão. `ggtool analyze <arquivo>` mostra a leitura no terminal; `ggtool solver-calibration` refaz
  as médias usadas em potes multiway e no preço do call pré-flop.
- `scripts/preflop-tables.py`: gera as tabelas de open e 3bet (`PreflopSolverTables.swift`) a partir da saída de um solver pré-flop.
  Os calls contra open continuam escritos à mão em `PreflopRanges.swift`.
- App macOS: `PokerPanel.xcodeproj` (target `PokerPanel` com `Persistence/` e `Features/`, testes em `PokerPanelTests`).

## Marcos

- [x] M1: domínio + parser (44.139 mãos reais sem avisos)
- [x] M2: stats (contadores batem com o summary JSON antigo)
- [x] M3: persistência e importação (SwiftData)
- [x] M4: UI de importação (arquivos, pastas e arrastar), dashboard com faixas NL10 e resultado por posição
- [x] M5: lista de mãos com filtros, replayer e all-in EV (curva real vs ajustada)
- [x] M6: coach com IA (Claude Opus 5.5 via API, chave no Keychain, relatórios salvos, export JSON copiável)
- [x] M7: iPhone/iPad (mesmo target, multiplataforma) e sync opcional pelo iCloud (SchemaV2 compatível com CloudKit)

- [x] Importação automática no Mac: vigia a pasta do PokerCraft (escolhida uma vez em Ajustes) e importa arquivos novos

## Idiomas

Inglês (base) e português do Brasil, num String Catalog (`PokerPanel/Resources/Localizable.xcstrings`).
O app segue o idioma do sistema (ou o escolhido em Ajustes do Sistema → Geral → Idioma e Região → Apps).

- Strings novas: escreva em inglês no código (`Text("Hands")`, `String(localized: "…")`) e traduza no catálogo.
  O Xcode acrescenta a chave sozinho no build; o pt-BR fica como "New" até ser traduzido.
- Editou o catálogo fora do Xcode? Rode `scripts/sync-catalog.sh` no Mac antes do commit. Ele copia para o catálogo
  os comentários do código. Se faltar um só, o próximo build no Xcode regrava o arquivo inteiro e deixa o checkout sujo.
- Contagens com plural (`"\(n) hands"`) usam variações por plural no catálogo.
- O PokerCore não tem texto de UI: o replayer devolve `HandReplay.Event` e o app monta a frase (`ReplayText`).
- O coach responde no idioma do app (`CoachLanguage`, vai na mensagem do usuário para não quebrar o cache do system).

## iCloud (M7)

O sync vem desligado e só funciona depois de ligar a capability com o seu time:

1. O Team já vem no projeto (`DEVELOPMENT_TEAM`, assinatura Apple Development; o `PokerPanel.entitlements` dá o keychain-access-group do Data Protection Keychain). CloudKit precisa de conta Apple Developer paga.
2. `+ Capability` → iCloud → marque CloudKit e crie o container `iCloud.com.alexismic.PokerPanel`
   (é o `PokerPanelStore.cloudKitContainerID`; se usar outro nome, mude a constante).
3. `+ Capability` → Background Modes (iOS) → Remote notifications, para receber mudanças com o app em segundo plano.
4. No app: Ajustes → iCloud → ligar, e reabrir o app. Repita no outro aparelho.

Sem a capability o app abre local e mostra o erro em Ajustes. Antes de publicar na App Store, faça
"Deploy Schema Changes" do ambiente Development para Production no CloudKit Console.

O que sincroniza: `HandRecord` e `ImportBatch`. Sessões e estatísticas são recalculadas em cada aparelho.
Mãos importadas em dois aparelhos antes do sync são deduplicadas pelo hand ID, mantendo a cópia com menor
`recordUUID` (regra igual em todos os aparelhos, então nenhum apaga a cópia que o outro manteve).
A chave da API do coach fica no Keychain de cada aparelho e não sincroniza.

## Testes

```
cd Packages/PokerCore
swift test
POKER_HISTORY_DIR=~/Documents/Poker/_GGPoker/_AllHandHistoryGGPoker swift test --filter FullHistory
```
