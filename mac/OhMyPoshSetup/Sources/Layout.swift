import AppKit
import SwiftUI

/// Tamaños de la ventana y medidas que dependen del espacio disponible.
enum Layout {
    static let minWindow = CGSize(width: 640, height: 420)
    /// Desde este ancho las pantallas Colores y Fondo usan dos columnas.
    static let twoColumns: CGFloat = 700

    /// Tamaño inicial: cabe en la pantalla (sin menú ni Dock) y no crece de más en monitores grandes.
    @MainActor static var initialWindow: CGSize {
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1280, height: 720)
        return CGSize(width: clamp(screen.width * 0.85, minWindow.width, 1280),
                      height: clamp(screen.height * 0.92, minWindow.height, 860))
    }

    static func clamp(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat { max(lo, min(v, hi)) }
}

/// Pantalla de un paso: el contenido se desplaza si no cabe y los botones quedan siempre visibles abajo.
/// `content` recibe el espacio útil (sin márgenes) para repartirlo.
struct StepPage<Content: View, Footer: View>: View {
    @ViewBuilder let content: (CGSize) -> Content
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { g in
                let pad: CGFloat = g.size.width < 560 ? 14 : 24
                let space = CGSize(width: max(0, g.size.width - pad * 2), height: max(0, g.size.height - pad * 2))
                ScrollView(.vertical) {
                    content(space)
                        .frame(width: space.width, alignment: .topLeading)
                        .padding(pad)
                }
            }
            Divider()
            footer()
                .padding(.horizontal, 20).padding(.vertical, 12)
        }
    }
}

/// En fila si cabe; si no, en columna.
struct RowOrColumn<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder let content: () -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: spacing) { content() }
            VStack(alignment: .leading, spacing: 8) { content() }
        }
    }
}
