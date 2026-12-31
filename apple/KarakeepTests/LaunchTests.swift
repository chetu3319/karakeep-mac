import AppKit
import SwiftUI
import Testing
import KarakeepKit
@testable import Karakeep

@MainActor @Suite struct LaunchTests {
    /// iPadOS shows the launch colour before the app runs, so it cannot come from the palette itself.
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func theLaunchColourIsTheGrounds(_ name: NSAppearance.Name) throws {
        let launch = try #require(NSColor(named: "LaunchGround"))
        try #require(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
            let (shown, ground) = (launch.usingColorSpace(.sRGB), NSColor(Color.kk.ground1).usingColorSpace(.sRGB))
            for part in [\NSColor.redComponent, \.greenComponent, \.blueComponent] {
                #expect(abs((shown?[keyPath: part] ?? 0) - (ground?[keyPath: part] ?? 1)) < 0.003)
            }
        }
    }
}
