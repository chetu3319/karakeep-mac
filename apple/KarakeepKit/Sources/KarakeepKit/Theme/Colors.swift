import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Namespace for the design tokens as dynamic light/dark colours: `Color.kk.paper`.
public struct KKColors: Sendable {
    fileprivate init() {}

    static let shared = KKColors()

    static func dynamic(_ name: String) -> Color {
        guard let token = Palette.tokens[name] else { preconditionFailure("Unknown colour token \(name)") }
        return dynamic(light: token.light, dark: token.dark)
    }

    static func dynamic(light: String, dark: String) -> Color {
        guard let light = Palette.parse(light), let dark = Palette.parse(dark) else {
            preconditionFailure("Malformed colour \(light) / \(dark)")
        }
        #if os(macOS)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return (isDark ? dark : light).nsColor
        })
        #else
        return Color(uiColor: UIColor { traits in
            (traits.userInterfaceStyle == .dark ? dark : light).uiColor
        })
        #endif
    }

    public let paper: Color = KKColors.dynamic("paper")
    public let paperRaised: Color = KKColors.dynamic("paper-raised")
    public let paperSunk: Color = KKColors.dynamic("paper-sunk")
    public let ground1: Color = KKColors.dynamic("ground-1")
    public let ground2: Color = KKColors.dynamic("ground-2")
    public let ground3: Color = KKColors.dynamic("ground-3")
    public let ink: Color = KKColors.dynamic("ink")
    public let inkMuted: Color = KKColors.dynamic("ink-muted")
    public let hairline: Color = KKColors.dynamic("hairline")
    public let keyEdge: Color = KKColors.dynamic("key-edge")
    public let signal: Color = KKColors.dynamic("signal")
    public let onSignal: Color = KKColors.dynamic("on-signal")
    public let signalSoft: Color = KKColors.dynamic("signal-soft")
    public let blue: Color = KKColors.dynamic("blue")
    public let blueInk: Color = KKColors.dynamic("blue-ink")
    public let green: Color = KKColors.dynamic("green")
    public let greenInk: Color = KKColors.dynamic("green-ink")
    public let yellow: Color = KKColors.dynamic("yellow")
    public let yellowInk: Color = KKColors.dynamic("yellow-ink")
    public let pink: Color = KKColors.dynamic("pink")
    public let pinkInk: Color = KKColors.dynamic("pink-ink")
    public let violet: Color = KKColors.dynamic("violet")
    public let violetInk: Color = KKColors.dynamic("violet-ink")
    public let blueSoft: Color = KKColors.dynamic("blue-soft")
    public let greenSoft: Color = KKColors.dynamic("green-soft")
    public let yellowSoft: Color = KKColors.dynamic("yellow-soft")
    public let pinkSoft: Color = KKColors.dynamic("pink-soft")
    public let violetSoft: Color = KKColors.dynamic("violet-soft")
    public let cardRule: Color = KKColors.dynamic("card-rule")
    public let onTile: Color = KKColors.dynamic("on-tile")
    public let onYellow: Color = KKColors.dynamic("on-yellow")
    public let red: Color = KKColors.dynamic("red")
    public let markYellow: Color = KKColors.dynamic("mark-yellow")
    public let markRed: Color = KKColors.dynamic("mark-red")
    public let markGreen: Color = KKColors.dynamic("mark-green")
    public let markBlue: Color = KKColors.dynamic("mark-blue")

    /// Every colour keyed by its token name; used to check the getters against `Palette`.
    public var allByName: [String: Color] {
        [
            "paper": paper,
            "paper-raised": paperRaised,
            "paper-sunk": paperSunk,
            "ground-1": ground1,
            "ground-2": ground2,
            "ground-3": ground3,
            "ink": ink,
            "ink-muted": inkMuted,
            "hairline": hairline,
            "key-edge": keyEdge,
            "signal": signal,
            "on-signal": onSignal,
            "signal-soft": signalSoft,
            "blue": blue,
            "blue-ink": blueInk,
            "green": green,
            "green-ink": greenInk,
            "yellow": yellow,
            "yellow-ink": yellowInk,
            "pink": pink,
            "pink-ink": pinkInk,
            "violet": violet,
            "violet-ink": violetInk,
            "blue-soft": blueSoft,
            "green-soft": greenSoft,
            "yellow-soft": yellowSoft,
            "pink-soft": pinkSoft,
            "violet-soft": violetSoft,
            "card-rule": cardRule,
            "on-tile": onTile,
            "on-yellow": onYellow,
            "red": red,
            "mark-yellow": markYellow,
            "mark-red": markRed,
            "mark-green": markGreen,
            "mark-blue": markBlue,
        ]
    }
}

extension Color {
    public static var kk: KKColors { .shared }
}

private extension Palette.RGBA {
    #if os(macOS)
    var nsColor: NSColor {
        NSColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
    }
    #else
    var uiColor: UIColor {
        UIColor(red: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
    }
    #endif
}
