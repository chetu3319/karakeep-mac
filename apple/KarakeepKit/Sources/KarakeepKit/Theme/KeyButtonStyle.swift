import SwiftUI

/// The guide's Key: a raised key with a solid 2 pt lip that drops flat when pressed. For the reading
/// surface only. `.controlSize(.small)` gives the small key used for tags.
public struct KeyButtonStyle: ButtonStyle {
    /// `key-lip-signal` in `apple/design/tokens.json`; `ThemeTests` checks it.
    nonisolated static let signalLip = (light: "#8a2e07", dark: "#a8461a")

    /// `key-lip-red`, likewise.
    nonisolated static let redLip = (light: "#7d0f18", dark: "#9c2f35")

    private enum Fill { case plain, signal, red }
    private let fill: Fill

    public init(prominent: Bool = false) {
        fill = prominent ? .signal : .plain
    }

    private init(fill: Fill) { self.fill = fill }

    /// For what deletes for good.
    public static var red: KeyButtonStyle { KeyButtonStyle(fill: .red) }

    /// What a key adds around its label. On iPad it is a finger's size: about 44 pt high, and a small one 32.
    public static func padding(small: Bool) -> (across: CGFloat, down: CGFloat) {
        #if os(macOS)
        small ? (Metrics.space2, Metrics.space1) : (Metrics.space3, 6)
        #else
        small ? (Metrics.space3, Metrics.space2) : (Metrics.space4, 9)
        #endif
    }

    public func makeBody(configuration: Configuration) -> some View {
        KeyFace(configuration: configuration, fill: fill)
    }

    private struct KeyFace: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.controlSize) private var controlSize
        let configuration: Configuration
        let fill: Fill

        private static let lip: CGFloat = 2
        #if os(macOS)
        private static let labelHeight: CGFloat = 20
        #else
        private static let labelHeight: CGFloat = 26
        #endif

        var body: some View {
            let small = controlSize == .small || controlSize == .mini
            let shape = RoundedRectangle(cornerRadius: Metrics.radiusSm)
            let pressed = configuration.isPressed
            let flat = pressed || !isEnabled
            configuration.label
                .font(small ? .kk.caption : .kk.headline)
                .foregroundStyle(!isEnabled ? Color.kk.inkMuted : inkColor)
                // Symbols differ in height, which would show between keys side by side.
                .frame(minHeight: small ? nil : Self.labelHeight)
                .padding(.horizontal, KeyButtonStyle.padding(small: small).across)
                .padding(.vertical, KeyButtonStyle.padding(small: small).down)
                .background {
                    ZStack {
                        if !flat {
                            shape.fill(lipColor).offset(y: Self.lip)
                        }
                        shape.fill(isEnabled ? faceColor : .kk.paperRaised)
                        if fill == .plain || !isEnabled {
                            shape.strokeBorder(Color.kk.hairline, lineWidth: 1)
                        }
                    }
                }
                .contentShape(shape)
                .offset(y: pressed && !reduceMotion ? Self.lip : 0)
                .animation(reduceMotion ? nil : .linear(duration: 0.08), value: pressed)
                // Room for the lip, so it never overlaps what is below.
                .padding(.bottom, Self.lip)
        }

        private var lipColor: Color {
            switch fill {
            case .plain: .kk.keyEdge
            case .signal: KKColors.dynamic(light: KeyButtonStyle.signalLip.light, dark: KeyButtonStyle.signalLip.dark)
            case .red: KKColors.dynamic(light: KeyButtonStyle.redLip.light, dark: KeyButtonStyle.redLip.dark)
            }
        }

        private var faceColor: Color {
            switch fill {
            case .plain: .kk.paperRaised
            case .signal: .kk.signal
            case .red: .kk.red
            }
        }

        private var inkColor: Color {
            switch fill {
            case .plain: .kk.ink
            case .signal: .kk.onSignal
            case .red: .kk.onTile
            }
        }
    }
}

#Preview("Keys, light") { KeyPreview() }
#Preview("Keys, dark") { KeyPreview().preferredColorScheme(.dark) }

private struct KeyPreview: View {
    var body: some View {
        HStack(spacing: Metrics.space3) {
            Button("Open original", systemImage: "safari") {}.buttonStyle(KeyButtonStyle(prominent: true))
            Button("Copy link", systemImage: "doc.on.doc") {}.buttonStyle(KeyButtonStyle())
            Button("Delete", systemImage: "trash") {}.labelStyle(.iconOnly).buttonStyle(KeyButtonStyle.red)
            Button("design") {}.buttonStyle(KeyButtonStyle()).controlSize(.small)
        }
        .padding(Metrics.space6)
        .background(Color.kk.paperRaised)
    }
}
