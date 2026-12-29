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
    struct Shadow: Decodable {
        struct Token: Decodable {
            struct Value: Decodable { let light: String; let dark: String }
            let name: String
            let value: Value
        }
        let tokens: [Token]
    }
    let color: Color
    let dots: Dots
    let shadow: Shadow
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

    @Test func wordsAreReadableOnTheGround() throws {
        func light(_ text: String) throws -> Double {
            let c = try #require(Palette.parse(text))
            let parts = [c.red, c.green, c.blue].map { v -> Double in
                let v = Double(v) / 255
                return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        }
        for words in ["ink", "ink-muted"] {
            for ground in ["ground-1", "ground-2", "ground-3", "paper", "paper-raised", "paper-sunk"] {
                let (a, b) = (try #require(Palette.tokens[words]), try #require(Palette.tokens[ground]))
                for (one, other) in [(a.light, b.light), (a.dark, b.dark)] {
                    let both = [try light(one), try light(other)].sorted()
                    // A little over 4.5, for the grain.
                    #expect((both[1] + 0.05) / (both[0] + 0.05) >= 5, "\(words) on \(ground)")
                }
            }
        }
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

    @Test func signalKeyLipMatchesTokensJSON() throws {
        let lip = try #require(try loadTokens().shadow.tokens.first { $0.name == "key-lip-signal" })
        #expect(lip.value.light == "0 2px 0 \(KeyButtonStyle.signalLip.light)")
        #expect(lip.value.dark == "0 2px 0 \(KeyButtonStyle.signalLip.dark)")
    }

    @Test func redKeyLipMatchesTokensJSON() throws {
        let lip = try #require(try loadTokens().shadow.tokens.first { $0.name == "key-lip-red" })
        #expect(lip.value.light == "0 2px 0 \(KeyButtonStyle.redLip.light)")
        #expect(lip.value.dark == "0 2px 0 \(KeyButtonStyle.redLip.dark)")
    }

    @Test func tornEdgeStaysInBoundsAndNeverChanges() {
        for width in [1.0, 37, 320, 680] {
            let rect = CGRect(x: 10, y: 20, width: width, height: 200)
            let path = TornEdgeShape().path(in: rect)
            #expect(rect.insetBy(dx: -0.001, dy: -0.001).contains(path.boundingRect), "\(width)")
            #expect(path == TornEdgeShape().path(in: rect))
        }
    }

    @Test func tornEdgeIsTornTopAndBottomOnly() {
        let path = TornEdgeShape().path(in: CGRect(x: 0, y: 0, width: 300, height: 200))
        let across = stride(from: 1.0, to: 299, by: 1)
        #expect(across.contains { !path.contains(CGPoint(x: $0, y: 1)) })
        #expect(across.contains { !path.contains(CGPoint(x: $0, y: 199)) })
        #expect(across.allSatisfy { path.contains(CGPoint(x: $0, y: 100)) })
        #expect(path.contains(CGPoint(x: 0.5, y: 100)) && path.contains(CGPoint(x: 299.5, y: 100)))
    }

    @Test func tornOutlineFollowsItsShape() {
        func corners(_ path: Path) -> [CGPoint] {
            var points: [CGPoint] = []
            path.forEach { if case .line(let point) = $0 { points.append(point) } }
            return points
        }
        for width in stride(from: 300.0, through: 316, by: 0.5) {
            let rect = CGRect(x: 0, y: 0, width: width, height: 200)
            let (shape, outline) = (corners(TornEdgeShape().path(in: rect)), corners(TornEdgeShape().inset(by: 0.5).path(in: rect)))
            #expect(shape.count == outline.count, "\(width)")
            #expect(zip(shape, outline).allSatisfy { abs($0.x - $1.x) <= 0.51 && abs($0.y - $1.y) <= 0.51 }, "\(width)")
        }
    }

    @Test func foldedCornerIsCutAtTheTopRightOnly() {
        let path = FoldedCornerShape().path(in: CGRect(x: 0, y: 0, width: 300, height: 200))
        #expect(!path.contains(CGPoint(x: 296, y: 4)))
        #expect(path.contains(CGPoint(x: 250, y: 4)))
        #expect(path.contains(CGPoint(x: 296, y: 50)))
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

    /// The last dot is on the edge, whatever the width.
    @Test(arguments: [311.0, 312.5, 314, 400, 5]) func dotsEndOnTheEdge(_ width: Double) {
        let bounds = DotLine(size: 1.5, pitch: 4).path(in: CGRect(x: 10, y: 0, width: width, height: 1.5)).boundingRect
        #expect(abs(bounds.minX - 10) < 0.01)
        #expect(abs(bounds.maxX - (10 + width)) < 0.01)
    }
}
