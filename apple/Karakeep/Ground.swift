import KarakeepKit
import SwiftUI

extension EnvironmentValues {
    /// The size of the window, which one gradient spans, whatever the panes over it.
    @Entry var windowSize = CGSize.zero
    /// How far down the window its panels start: below the iPad's status bar, as the system's sidebar does.
    @Entry var panelTop: CGFloat = 0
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
                    // A pane that is sliding out is already said to be past the window's edge, where there is no gradient.
                    .offset(x: -min(max(origin.x, 0), max(size.width - pane.size.width, 0)), y: -origin.y)
            }
            .overlay { Image(.grain).resizable(resizingMode: .tile) }
            .clipped()
            #if os(iOS)
            .background { if !isWhole { runOn } }
            #endif
            .accessibilityHidden(true)
        }
    }

    #if os(iOS)
    /// A pane that slides is given its new width at once, and is still wider on screen, where the system's white would show. The
    /// column cuts off what is too much.
    private var runOn: some View {
        LinearGradient(stops: [.init(color: .kk.ground3, location: 0), .init(color: .kk.ground1, location: 0.24),
                               .init(color: .kk.ground1, location: 0.6), .init(color: .kk.ground2, location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .overlay { Image(.grain).resizable(resizingMode: .tile) }
            .padding(.trailing, -windowSize.width)
    }
    #endif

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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        shape.fill(.ultraThinMaterial)
            // Paper is lighter than the ground only in the light. In the dark, light itself is what lifts the pane.
            .overlay { shape.fill(scheme == .dark ? Color.kk.ink.opacity(0.12) : Color.kk.paperRaised.opacity(0.5)) }
    }
}

extension EdgeInsets {
    /// How far the page is set in from its pane: as far as the system sets in its sidebar, which on the Mac fills the window's edge.
    /// Its top is `panelTop`.
    #if os(macOS)
    static let page = EdgeInsets()
    #else
    static let page = EdgeInsets(top: 0, leading: Metrics.space1, bottom: 10, trailing: 10)
    #endif
}

extension View {
    /// Makes this the page: a solid sheet on the ground, the sidebar's mirror image. What runs to the pane's sides is cut there, so
    /// it needs margins of its own. With a head, what scrolls fades out before it reaches the buttons that lie bare at the top.
    func pageOnGround(hasHead: Bool = false) -> some View { modifier(PageOnGround(hasHead: hasHead)) }
}

private struct PageOnGround: ViewModifier {
    let hasHead: Bool
    @Environment(\.panelTop) private var top

    #if os(macOS)
    // The window rounds the other corners.
    private let sheet = UnevenRoundedRectangle(topLeadingRadius: Metrics.radiusPage, bottomLeadingRadius: Metrics.radiusPage, style: .continuous)
    #else
    private let sheet = RoundedRectangle(cornerRadius: Metrics.radiusPage, style: .continuous)
    #endif

    func body(content: Content) -> some View {
        let inset = EdgeInsets(top: top, leading: EdgeInsets.page.leading, bottom: EdgeInsets.page.bottom, trailing: EdgeInsets.page.trailing)
        content
            // A cover, not a fading mask: in one of those a PDF is not told of the bar, and starts under it.
            .overlay(alignment: .top) {
                if hasHead {
                    VStack(spacing: 0) {
                        Color.kk.paperRaised.frame(height: top + Self.head)
                        LinearGradient(colors: [Color.kk.paperRaised, Color.kk.paperRaised.opacity(0)], startPoint: .top, endPoint: .bottom)
                            .frame(height: Metrics.space2)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }
            }
            // The page goes on under the bars, so the sheet does too. It is cut only at the pane's top: a PDF counts the bar's height
            // from where it is cut. The ground is laid over what is above the sheet instead.
            .mask {
                sheet.padding(EdgeInsets(top: 0, leading: inset.leading, bottom: inset.bottom, trailing: inset.trailing)).ignoresSafeArea()
            }
            .overlay {
                if top > 0 {
                    backdrop(inset)
                        .mask(alignment: .top) {
                            Rectangle()
                                .overlay { sheet.padding(inset).blendMode(.destinationOut) }
                                .compositingGroup()
                                .mask(alignment: .top) { Rectangle().frame(height: top + Metrics.radiusPage * 2) }
                        }
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background { backdrop(inset).ignoresSafeArea() }
    }

    private func backdrop(_ inset: EdgeInsets) -> some View {
        ZStack {
            Ground()
            sheet.fill(Color.kk.paperRaised)
                .shadow(color: .black.opacity(0.16), radius: 10, y: 2)
                .padding(inset)
        }
    }

    /// A bar's buttons.
    private static let head: CGFloat = 44
}

#Preview("Ground, light") { Ground().frame(width: 640, height: 480) }
#Preview("Ground, dark") { Ground().frame(width: 640, height: 480).preferredColorScheme(.dark) }
