# App icon

Ficha de poker (feltro verde, bordas vermelhas) com gráfico de barras e linha de tendência dourada subindo: poker + evolução.

- `ios.svg`, `ios-dark.svg`, `ios-tinted.svg`: fontes 1024×1024 full-bleed (o iOS aplica a máscara).
- `mac.svg`: fonte macOS no grid da Apple (corpo 824×824, raio 185, sombra).
- `generate_svg.py <ios|ios-dark|ios-tinted|mac>`: gera os SVGs. PNGs do `AppIcon.appiconset` foram renderizados com cairosvg.

Para Liquid Glass (Icon Composer, Xcode 26), importe as camadas: fundo verde, ficha, gráfico.
