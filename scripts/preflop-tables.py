#!/usr/bin/env python3
"""Gera PreflopSolverTables.swift a partir da saída de um solver pré-flop.

Uso: scripts/preflop-tables.py solver_ranges.json > Packages/PokerCore/Sources/PokerCore/Ranges/PreflopSolverTables.swift

O JSON tem, por spot ("BTN RFI", "BB vs CO"): `actions` (kind fold/call/raise/jam), `freq` (mão -> frequência de cada
ação) e `evs` (ação * 169 + mão, em bb, na ordem das mãos de `freq`).
"""
import json
import sys

# Mão que o solver joga: foldar só é desvio se custar pelo menos isto, em bb.
WORTH_PLAYING = 0.03
# Mão que o solver não joga: jogar só deixa de ser desvio se custar no máximo isto, em bb. É mais apertado que o de cima
# para a borda não engolir metade do baralho: com 0,03 o open de UTG aceitaria 33% das mãos.
NEAR_TIE = 0.01
# Frequência que ainda conta como ação do solver; abaixo disso é ruído de convergência.
NOISE = 0.05
RANKS = "23456789TJQKA"


def notation(hands):
    """{mão: porcentagem} -> "88+, K9s-KJs, A5s:87", juntando mãos vizinhas de mesma porcentagem."""
    items = []

    def runs(names):
        run = []
        for name in names + [None]:
            if run and (name is None or name not in hands or hands[name] != hands[run[0]]):
                yield run
                run = []
            if name in hands:
                run.append(name)

    def emit(names):
        for run in runs(names):
            text = run[0] if len(run) == 1 else run[0] + "+" if run[-1] == names[-1] else f"{run[0]}-{run[-1]}"
            items.append(text + ("" if hands[run[0]] == 100 else f":{hands[run[0]]}"))

    emit([rank * 2 for rank in RANKS])
    for suffix in "so":
        for i in range(12, 0, -1):
            emit([RANKS[i] + RANKS[j] + suffix for j in range(i)])
    return ", ".join(items)


def table(spot):
    kinds = [action["kind"] for action in spot["actions"]]
    fold = kinds.index("fold")
    call = kinds.index("call") if "call" in kinds else None
    raises = [i for i, kind in enumerate(kinds) if kind not in ("fold", "call")]
    core, borderline, flat, flat_borderline = {}, {}, {}, {}
    for index, (hand, freq) in enumerate(spot["freq"].items()):
        ev = [spot["evs"][action * 169 + index] for action in range(len(kinds))]
        frequency = sum(freq[i] for i in raises)
        value = max(ev[i] for i in raises)
        weight = 100 if frequency > 1 - NOISE else round(frequency * 100) if frequency >= NOISE else 0
        if frequency >= 0.5 and value - ev[fold] >= WORTH_PLAYING:
            core[hand] = weight
        elif weight > 0 or max(ev) - value <= NEAR_TIE:
            borderline[hand] = weight
        if call is not None and weight > 0 and NOISE <= freq[call]:
            always = ev[call] - ev[fold] >= WORTH_PLAYING
            (flat if always else flat_borderline)[hand] = min(round(freq[call] * 100), 100 - weight)
    return core, borderline, flat, flat_borderline


def swift(name, ranges):
    core, borderline = (notation(r) for r in ranges)
    return f'{name}.init(weightedCore: "{core}",\n                  borderline: "{borderline}")'


def main():
    spots = json.load(open(sys.argv[1]))
    print("// Gerado por scripts/preflop-tables.py; não edite à mão.")
    print("// Fonte: GTOpen (Apache 2.0) commit 818e7be, 6-max 100bb, rake 5% com cap de 10bb no modo GG Network, open 2,5bb")
    print("// (SB 3bb), 3bet 3x em posição e 4,2x fora. 1.039 iterações, gap somado de 0,0085bb.")
    print("\nextension PreflopRanges {")
    print("    /// Open de cada posição.")
    print("    static let rfiTable: [Position: PreflopRange] = [")
    for name, spot in spots.items():
        position, _, opener = name.partition(" vs ")
        if not opener:
            core, borderline, _, _ = table(spot)
            print(" " * 8 + swift(f".{position.split()[0].lower()}: ", (core, borderline)) + ",")
    print("    ]\n")
    print("    /// 3bet contra um open sem callers. `flat` é o que o solver paga das mãos que também dão 3bet.")
    print("    static let threeBetTable: [Matchup: (threeBet: PreflopRange, flat: PreflopRange)] = [")
    for name, spot in spots.items():
        position, _, opener = name.partition(" vs ")
        if opener:
            core, borderline, flat, flat_borderline = table(spot)
            print(f"        Matchup(hero: .{position.lower()}, opener: .{opener.lower()}): (")
            print(" " * 12 + swift("", (core, borderline)) + ",")
            print(" " * 12 + swift("", (flat, flat_borderline)))
            print("        ),")
    print("    ]\n}")


main()
