import SwiftUI

/// The guide's Key: a raised key with a solid 2 pt lip that drops flat when pressed. For the reading
/// surface only. `.controlSize(.small)` gives the small key used for tags.
public struct KeyButtonStyle: ButtonStyle {
    /// `key-lip-signal` in `apple/design/tokens.json`; `ThemeTests` checks it.
    nonisolated static let signalLip = (light: "#8a2e07", dark: "#a8461a")

    private let prominent: Bool

    public init(prominent: Bool = false) {
        self.prominent = prominent
    }

    public func makeBody(configuration: Configuration) -> some View {
        KeyFace(configuration: configuration, prominent: prominent)
    }

    private struct KeyFace: View {
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.controlSize) private var controlSize
        let configuration: Configuration
        let prominent: Bool

        private static let lip: CGFloat = 2

        var body: some View {
            let small = controlSize == .small || controlSize == .mini
            let shape = RoundedRectangle(cornerRadius: Metrics.radiusSm)
            let pressed = configuration.isPressed
            let flat = pressed || !isEnabled
            configuration.label
                .font(small ? .kk.caption : .kk.headline)
                .foregroundStyle(!isEnabled ? Color.kk.inkMuted : prominent ? .kk.onSignal : .kk.ink)
                .padding(.horizontal, small ? Metrics.space2 : Metrics.space3)
                .padding(.vertical, small ? Metrics.space1 : 6)
                .background {
                    ZStack {
                        if !flat {
                            shape.fill(lipColor).offset(y: Self.lip)
                        }
                        shape.fill(prominent && isEnabled ? Color.kk.signal : .kk.paperRaised)
                        if !prominent || !isEnabled {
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
            prominent ? KKColors.dynamic(light: KeyButtonStyle.signalLip.light, dark: KeyButtonStyle.signalLip.dark)
                : .kk.keyEdge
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
            Button("design") {}.buttonStyle(KeyButtonStyle()).controlSize(.small)
        }
        .padding(Metrics.space6)
        .background(Color.kk.paperRaised)
    }
}
