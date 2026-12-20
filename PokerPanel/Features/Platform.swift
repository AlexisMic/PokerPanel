import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Diferenças entre macOS e iOS concentradas aqui, para as telas não encherem de `#if`.
enum Pasteboard {
    @MainActor
    static func copy(_ string: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #else
        UIPasteboard.general.string = string
        #endif
    }
}

extension View {
    /// `.link` só existe no macOS.
    func linkButtonStyle() -> some View {
        #if os(macOS)
        buttonStyle(.link)
        #else
        buttonStyle(.borderless)
        #endif
    }

    /// `.checkbox` só existe no macOS; no iOS fica o switch padrão.
    func checkboxToggleStyle() -> some View {
        #if os(macOS)
        toggleStyle(.checkbox)
        #else
        self
        #endif
    }

    /// Tamanho mínimo que só faz sentido em janela de Mac.
    func macFrame(minWidth: CGFloat? = nil, minHeight: CGFloat? = nil) -> some View {
        #if os(macOS)
        frame(minWidth: minWidth, minHeight: minHeight)
        #else
        self
        #endif
    }
}

/// Destino de navegação para o replayer (iOS empilha; macOS usa seleção na tabela).
struct HandLink: Hashable {
    let id: String
}
