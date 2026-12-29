import Foundation

/// Colour tokens from `apple/design/tokens.json`, values verbatim.
/// `ThemeTests` checks this table against the JSON.
public enum Palette {
    public static let tokens: [String: (light: String, dark: String)] = [
        "paper": (light: "#eef2ee", dark: "#141a17"),
        "paper-raised": (light: "#fafcfa", dark: "#1e2521"),
        "paper-sunk": (light: "#e0e7e0", dark: "#0d110f"),
        "ground-1": (light: "#bce0cc", dark: "#103225"),
        "ground-2": (light: "#e6eac4", dark: "#2c3819"),
        "ground-3": (light: "#b8dbdd", dark: "#103136"),
        "ink": (light: "#17201b", dark: "#e8efe9"),
        "ink-muted": (light: "#3b4a41", dark: "#b4c4ba"),
        "hairline": (light: "#cdd8cf", dark: "#333e37"),
        "key-edge": (light: "#bdcbc0", dark: "#070a08"),
        "signal": (light: "#1d6b49", dark: "#62c794"),
        "on-signal": (light: "#ffffff", dark: "#0f1713"),
        "signal-soft": (light: "#d2e8dc", dark: "#17392a"),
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
