#!/bin/bash
# Deixa o Localizable.xcstrings igual ao que o Xcode grava no build: comentários do código e ordem das chaves.
# Rode no Mac depois de editar o catálogo fora do Xcode. Não marca chaves como stale: o build de Mac não vê as de iOS.
set -euo pipefail
cd "$(dirname "$0")/.."

catalog=PokerPanel/Resources/Localizable.xcstrings
derived=$(mktemp -d)
trap 'rm -rf "$derived"' EXIT

xcodebuild -quiet -project PokerPanel.xcodeproj -scheme PokerPanel -destination 'platform=macOS' \
    -derivedDataPath "$derived" build

stringsdata=()
while IFS= read -r -d '' file; do stringsdata+=("$file"); done \
    < <(find "$derived/Build/Intermediates.noindex/PokerPanel.build" -name '*.stringsdata' -print0)

xcrun xcstringstool sync "$catalog" --skip-marking-strings-stale --stringsdata "${stringsdata[@]}"
swift scripts/sort-catalog.swift "$catalog"
git diff --stat -- "$catalog"
