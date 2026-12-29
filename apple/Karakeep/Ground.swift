import KarakeepKit
import SwiftUI

extension EnvironmentValues {
    /// The size of the window, which one gradient spans, whatever the panes over it.
    @Entry var windowSize = CGSize.zero
}

/// What the app rests on: mint, lime and teal melting into each other, with a light film grain. Each pane shows its own part of
/// the window's one gradient.
struct Ground: View {
    /// The whole gradient in this view's own bounds.
    var isWhole = false
    @Environment(\.windowSize) private var windowSize
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // Asked for more contrast, plain paper.
        if contrast == .increased {
            Color.kk.paper
        } else {
            GeometryReader { pane in
                let own = isWhole || windowSize == .zero
                let origin = own ? .zero : pane.frame(in: .global).origin
                let size = own ? pane.size : windowSize
                gradient
                    .frame(width: size.width, height: size.height)
                    .offset(x: -origin.x, y: -origin.y)
            }
            .overlay { Image(.grain).resizable(resizingMode: .tile) }
            .clipped()
            .accessibilityHidden(true)
        }
    }

    private var gradient: some View {
        let (mint, lime, teal) = (Color.kk.ground1, Color.kk.ground2, Color.kk.ground3)
        return MeshGradient(
            width: 3, height: 4,
            points: [[0, 0], [0.5, 0], [1, 0],
                     [0, 0.3], [0.42, 0.24], [1, 0.4],
                     [0, 0.66], [0.55, 0.6], [1, 0.74],
                     [0, 1], [0.5, 1], [1, 1]],
            colors: [teal, teal, teal,
                     mint, mint, teal,
                     mint, mint, mint,
                     lime, lime, lime])
    }
}

/// A frosted pane: the ground shows through it, out of focus and without its grain.
struct Frost<S: Shape>: View {
    let shape: S

    var body: some View {
        shape.fill(.ultraThinMaterial)
            .overlay { shape.fill(Color.kk.paperRaised.opacity(0.5)) }
    }
}

extension EdgeInsets {
    /// How far the page is set in from its pane.
    static let page = EdgeInsets(top: Metrics.space2, leading: Metrics.space1, bottom: Metrics.space2, trailing: Metrics.space2)
}

extension View {
    /// Makes this the page: a solid sheet with round corners, set a little in from the window's edges, on the ground. What runs to
    /// the pane's sides is cut there, so it needs margins of its own.
    func pageOnGround() -> some View {
        let sheet = RoundedRectangle(cornerRadius: Metrics.radiusPage, style: .continuous)
        let inset = EdgeInsets.page
        // The page goes on under the bars, so the sheet does too.
        return mask { sheet.padding(inset).ignoresSafeArea() }
            .background {
                ZStack {
                    Ground()
                    sheet.fill(Color.kk.paperRaised)
                        .shadow(color: .black.opacity(0.16), radius: 10, y: 2)
                        .padding(inset)
                }
                .ignoresSafeArea()
            }
    }
}

#Preview("Ground, light") { Ground().frame(width: 640, height: 480) }
#Preview("Ground, dark") { Ground().frame(width: 640, height: 480).preferredColorScheme(.dark) }
