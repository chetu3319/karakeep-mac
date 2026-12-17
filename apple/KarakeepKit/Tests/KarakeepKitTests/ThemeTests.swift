import Foundation
#if os(macOS)
import AppKit
#endif
import SwiftUI
import Testing
@testable import KarakeepKit

private struct TokensFile: Decodable {
    struct Color: Decodable {
        struct Token: Decodable {
            struct Value: Decodable { let light: String; let dark: String }
            let name: String
            let value: Value
        }
        let tokens: [Token]
    }
    struct Dots: Decodable {
        struct Token: Decodable { let name: String; let value: String }
        let tokens: [Token]
    }
    let color: Color
    let dots: Dots
}

private func loadTokens() throws -> TokensFile {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("../../../design/tokens.json")
        .standardized
    return try JSONDecoder().decode(TokensFile.self, from: Data(contentsOf: url))
}

@Suite struct ThemeTests {
    @Test func paletteMatchesTokensJSON() throws {
        let file = try loadTokens()
        for token in file.color.tokens {
            let entry = try #require(Palette.tokens[token.name], "missing \(token.name)")
            #expect(entry.light == token.value.light)
            #expect(entry.dark == token.value.dark)
        }
        #expect(Set(Palette.tokens.keys) == Set(file.color.tokens.map(\.name)))
    }

    @Test func everyPaletteValueParses() {
        for (name, value) in Palette.tokens {
            #expect(Palette.parse(value.light) != nil, "\(name) light")
            #expect(Palette.parse(value.dark) != nil, "\(name) dark")
        }
    }

    @Test func colorParserHandlesHexAndRGBA() {
        #expect(Palette.parse("#c8460f") == Palette.RGBA(red: 200, green: 70, blue: 15, alpha: 1))
        #expect(Palette.parse("rgba(242, 194, 48, 0.35)") == Palette.RGBA(red: 242, green: 194, blue: 48, alpha: 0.35))
        #expect(Palette.parse("nonsense") == nil)
    }

    @Test func dotsMatchTokensJSON() throws {
        let file = try loadTokens()
        let byName = Dictionary(uniqueKeysWithValues: file.dots.tokens.map { ($0.name, $0.value) })
        let names: [Dots: String] = [
            .section: "dots-section", .sub: "dots-sub", .leader: "dots-leader", .note: "dots-note",
            .pending: "dash-pending", .ai: "dots-ai", .drop: "dash-drop",
        ]
        for dots in Dots.allCases {
            let name = try #require(names[dots])
            let raw = try #require(byName[name])
            let nums = raw.split(separator: " ").map { CGFloat(Double($0.dropLast(2))!) }
            let (first, second) = (nums[0], nums[1])
            switch dots {
            case .pending, .drop:
                #expect(dots.style.dash == [first, second])
                #expect(dots.style.lineCap == .butt)
                #expect(dots.dotSize == 1.5)
            default:
                #expect(dots.dotSize == first)
                #expect(dots.pitch == second)
                #expect(dots.style.dash == [0, second])
                #expect(dots.style.lineCap == .round)
                #expect(dots.style.lineWidth == first)
            }
        }
    }

    @Test func ticketNotchesAreInPath() {
        let rect = CGRect(x: 0, y: 0, width: 400, height: 200)
        let path = TicketShape().path(in: rect)
        let px = rect.maxX - 108
        #expect(!path.contains(CGPoint(x: px, y: 2)))
        #expect(!path.contains(CGPoint(x: px, y: 198)))
        #expect(path.contains(CGPoint(x: px, y: 100)))
        #expect(path.contains(CGPoint(x: 200, y: 100)))
        #expect(path.contains(CGPoint(x: px - 20, y: 2)))
    }

    @Test func everyColorGetterMatchesAPaletteToken() {
        #expect(Set(Color.kk.allByName.keys) == Set(Palette.tokens.keys))
    }

    #if os(macOS)
    @Test func signalResolvesPerAppearance() throws {
        let file = try loadTokens()
        let signal = try #require(file.color.tokens.first { $0.name == "signal" })
        let color = NSColor(Color.kk.signal)
        func rgb(_ name: NSAppearance.Name) -> [Int] {
            var out: [Int] = []
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                let c = color.usingColorSpace(.sRGB)!
                out = [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
            }
            return out
        }
        let light = try #require(Palette.parse(signal.value.light))
        let dark = try #require(Palette.parse(signal.value.dark))
        #expect(rgb(.aqua) == [Int(light.red), Int(light.green), Int(light.blue)])
        #expect(rgb(.darkAqua) == [Int(dark.red), Int(dark.green), Int(dark.blue)])
    }
    #endif
}
