import Foundation

/// Colour tokens from `apple/design/tokens.json`, values verbatim.
/// `ThemeTests` checks this table against the JSON.
public enum Palette {
    public static let tokens: [String: (light: String, dark: String)] = [
        "paper": (light: "#f3f0e8", dark: "#1b1a18"),
        "paper-raised": (light: "#fbfaf6", dark: "#262522"),
        "paper-sunk": (light: "#e8e4d9", dark: "#121110"),
        "ink": (light: "#1d1c1a", dark: "#f1ede4"),
        "ink-muted": (light: "#5e5a52", dark: "#a9a397"),
        "hairline": (light: "#d8d2c4", dark: "#3a3833"),
        "key-edge": (light: "#cfc8b8", dark: "#0c0b0a"),
        "signal": (light: "#c8460f", dark: "#ff7a3d"),
        "on-signal": (light: "#ffffff", dark: "#1b1a18"),
        "signal-soft": (light: "#f6dccd", dark: "#4a2414"),
        "blue": (light: "#3d7bf0", dark: "#5b93ff"),
        "blue-ink": (light: "#1f5fd1", dark: "#8db4ff"),
        "green": (light: "#2fa066", dark: "#45be7e"),
        "green-ink": (light: "#1e7a4c", dark: "#6fd39c"),
        "yellow": (light: "#f2c230", dark: "#f5cb45"),
        "yellow-ink": (light: "#8a6300", dark: "#f2c94c"),
        "pink": (light: "#e9568a", dark: "#ff6e9f"),
        "pink-ink": (light: "#b52a5e", dark: "#ff8db5"),
        "violet": (light: "#7a5fe0", dark: "#9580ff"),
        "violet-ink": (light: "#5b3fc4", dark: "#b3a2ff"),
        "blue-soft": (light: "#d6e4fc", dark: "#1f2b45"),
        "green-soft": (light: "#d3eedf", dark: "#18332a"),
        "yellow-soft": (light: "#fbecbf", dark: "#3b3216"),
        "pink-soft": (light: "#fadbe6", dark: "#3e1f2b"),
        "violet-soft": (light: "#e2dcfa", dark: "#2a2445"),
        "card-rule": (light: "#cddcf2", dark: "#2f3a4d"),
        "on-tile": (light: "#ffffff", dark: "#1b1a18"),
        "on-yellow": (light: "#1d1c1a", dark: "#1b1a18"),
        "mark-yellow": (light: "#fce38a", dark: "rgba(245, 203, 69, 0.38)"),
        "red": (light: "#c4202b", dark: "#f4555a"),
        "mark-red": (light: "#f9b8b0", dark: "rgba(255, 110, 100, 0.38)"),
        "mark-green": (light: "#b8e6c4", dark: "rgba(69, 190, 126, 0.38)"),
        "mark-blue": (light: "#bcd5fb", dark: "rgba(91, 147, 255, 0.42)"),
    ]

    /// RGBA components: r, g, b in 0...255, a in 0...1.
    public struct RGBA: Equatable, Sendable {
        public var red: Double, green: Double, blue: Double, alpha: Double
    }

    /// Parses `#rrggbb` or `rgba(r, g, b, a)`. Returns nil for anything else.
    public static func parse(_ string: String) -> RGBA? {
        let s = string.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#"), s.count == 7, let v = UInt32(s.dropFirst(), radix: 16) {
            return RGBA(red: Double((v >> 16) & 0xff), green: Double((v >> 8) & 0xff),
                        blue: Double(v & 0xff), alpha: 1)
        }
        if s.hasPrefix("rgba("), s.hasSuffix(")") {
            let parts = s.dropFirst(5).dropLast().split(separator: ",")
                .map { Double($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 4, let r = parts[0], let g = parts[1], let b = parts[2], let a = parts[3] {
                return RGBA(red: r, green: g, blue: b, alpha: a)
            }
        }
        return nil
    }
}
