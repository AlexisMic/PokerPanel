#if DEBUG
import SwiftUI

// TEMPORÁRIO (PR 36): opções de ícone para o selo de resultado da sessão.
// Abra este arquivo no Xcode e veja o canvas. Removo depois da escolha.

private struct ResultIconOption: Identifiable {
    let id: Int
    let name: String
    let win: AnyView
    let lose: AnyView
}

/// Símbolo base com um selo pequeno no canto inferior direito (ex.: $ com seta).
private struct BadgedSymbol: View {
    let base: String
    let badge: String

    var body: some View {
        Image(systemName: base)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: badge)
                    .font(.system(size: 9, weight: .black))
                    .padding(2)
                    .background(.background, in: Circle())
                    .offset(x: 4, y: 4)
            }
    }
}

private let options: [ResultIconOption] = [
    .init(id: 1, name: "Seta (atual no PR)",
          win: AnyView(Image(systemName: "arrow.up.right.circle.fill")),
          lose: AnyView(Image(systemName: "arrow.down.right.circle.fill"))),
    .init(id: 2, name: "$ com seta",
          win: AnyView(BadgedSymbol(base: "dollarsign.circle.fill", badge: "arrow.up")),
          lose: AnyView(BadgedSymbol(base: "dollarsign.circle.fill", badge: "arrow.down"))),
    .init(id: 3, name: "$ com + / −",
          win: AnyView(BadgedSymbol(base: "dollarsign.circle.fill", badge: "plus")),
          lose: AnyView(BadgedSymbol(base: "dollarsign.circle.fill", badge: "minus"))),
    .init(id: 4, name: "Só $ (cor diz tudo)",
          win: AnyView(Image(systemName: "dollarsign.circle.fill")),
          lose: AnyView(Image(systemName: "dollarsign.circle.fill"))),
    .init(id: 5, name: "Gráfico de tendência",
          win: AnyView(Image(systemName: "chart.line.uptrend.xyaxis.circle.fill")),
          lose: AnyView(Image(systemName: "chart.line.downtrend.xyaxis.circle.fill"))),
    .init(id: 6, name: "Nota de dinheiro com seta",
          win: AnyView(BadgedSymbol(base: "banknote.fill", badge: "arrow.up")),
          lose: AnyView(BadgedSymbol(base: "banknote.fill", badge: "arrow.down"))),
    .init(id: 7, name: "+ / −",
          win: AnyView(Image(systemName: "plus.circle.fill")),
          lose: AnyView(Image(systemName: "minus.circle.fill"))),
]

#Preview("Opções de ícone de resultado") {
    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 14) {
        ForEach(options) { option in
            GridRow {
                Text(verbatim: "\(option.id). \(option.name)").font(.callout)
                HStack(spacing: 4) {
                    option.win
                    Text(verbatim: "$12.40").monospacedDigit()
                }
                .foregroundStyle(Color.result(12.4))
                HStack(spacing: 4) {
                    option.lose
                    Text(verbatim: "-$8.10").monospacedDigit()
                }
                .foregroundStyle(Color.result(-8.1))
                HStack(spacing: 10) {
                    option.win.foregroundStyle(Color.result(1)).font(.title)
                    option.lose.foregroundStyle(Color.result(-1)).font(.title)
                }
            }
        }
    }
    .padding(24)
}
#endif
