import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Namespace for the design tokens as dynamic light/dark colours: `Color.kk.paper`.
public struct KKColors: Sendable {
    fileprivate init() {}

    private static func dynamic(_ name: String) -> Color {
        guard let token = Palette.tokens[name],
              let light = Palette.parse(token.light), let dark = Palette.parse(token.dark) else {
            preconditionFailure("Unknown or malformed colour token \(name)")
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

    public var paper: Color { Self.dynamic("paper") }
    public var paperRaised: Color { Self.dynamic("paper-raised") }
    public var paperSunk: Color { Self.dynamic("paper-sunk") }
    public var ink: Color { Self.dynamic("ink") }
    public var inkMuted: Color { Self.dynamic("ink-muted") }
    public var hairline: Color { Self.dynamic("hairline") }
    public var keyEdge: Color { Self.dynamic("key-edge") }
    public var signal: Color { Self.dynamic("signal") }
    public var onSignal: Color { Self.dynamic("on-signal") }
    public var signalSoft: Color { Self.dynamic("signal-soft") }
    public var blue: Color { Self.dynamic("blue") }
    public var blueInk: Color { Self.dynamic("blue-ink") }
    public var green: Color { Self.dynamic("green") }
    public var greenInk: Color { Self.dynamic("green-ink") }
    public var yellow: Color { Self.dynamic("yellow") }
    public var yellowInk: Color { Self.dynamic("yellow-ink") }
    public var pink: Color { Self.dynamic("pink") }
    public var pinkInk: Color { Self.dynamic("pink-ink") }
    public var violet: Color { Self.dynamic("violet") }
    public var violetInk: Color { Self.dynamic("violet-ink") }
    public var blueSoft: Color { Self.dynamic("blue-soft") }
    public var greenSoft: Color { Self.dynamic("green-soft") }
    public var yellowSoft: Color { Self.dynamic("yellow-soft") }
    public var pinkSoft: Color { Self.dynamic("pink-soft") }
    public var violetSoft: Color { Self.dynamic("violet-soft") }
    public var cardRule: Color { Self.dynamic("card-rule") }
    public var onTile: Color { Self.dynamic("on-tile") }
    public var onYellow: Color { Self.dynamic("on-yellow") }
    public var markYellow: Color { Self.dynamic("mark-yellow") }
    public var markRed: Color { Self.dynamic("mark-red") }
    public var markGreen: Color { Self.dynamic("mark-green") }
    public var markBlue: Color { Self.dynamic("mark-blue") }
}

extension Color {
    public static var kk: KKColors { KKColors() }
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
