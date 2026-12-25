import AppKit
import CoreImage
import KarakeepKit

/// A PDF's pages in the app's colours: white becomes the pane's paper, and in dark mode light and dark change places. Hues stay,
/// so a red line in a chart is still red and a yellow mark is still yellow. It is a filter over the pages as they are drawn; the
/// file and what is copied from it are not changed.
struct PageTint: Equatable {
    let paper: SIMD3<Double>
    let ink: SIMD3<Double>
    let isDark: Bool

    init(isDark: Bool) {
        func shade(_ token: String) -> SIMD3<Double> {
            guard let shades = Palette.tokens[token], let value = Palette.parse(isDark ? shades.dark : shades.light) else {
                return isDark ? .zero : .one
            }
            return SIMD3(value.red, value.green, value.blue) / 255
        }
        self.isDark = isDark
        paper = shade("paper-raised")
        // In light, black stays black: print is darker than the app's ink, and small type needs it.
        ink = isDark ? shade("ink") : .zero
    }

    /// How much of each colour counts towards how light it looks.
    private static let luminance = SIMD3(0.2126, 0.7152, 0.0722)

    /// What a colour of the page becomes.
    func applied(to colour: SIMD3<Double>) -> SIMD3<Double> {
        // In dark, its lightness is turned over and the rest of it kept, which is to add 1 - 2 × its lightness to each part.
        let turned = isDark ? colour + (1 - 2 * (colour * Self.luminance).sum()) : colour
        let part = turned.clamped(lowerBound: .zero, upperBound: .one)
        // Then 0…1 is stretched from one end to the other: black to white in the file, paper to ink once turned over.
        return isDark ? paper + (ink - paper) * part : ink + (paper - ink) * part
    }

    /// As a table, which says what space its colours are in: arithmetic in a filter is done on light, not on colours as written.
    var filter: CIFilter? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let size = 32
        var table: [Float] = []
        table.reserveCapacity(size * size * size * 4)
        for blue in 0..<size {
            for green in 0..<size {
                for red in 0..<size {
                    let new = applied(to: SIMD3(Double(red), Double(green), Double(blue)) / Double(size - 1))
                    table += [Float(new.x), Float(new.y), Float(new.z), 1]
                }
            }
        }
        return CIFilter(name: "CIColorCubeWithColorSpace", parameters: [
            "inputCubeDimension": size, "inputCubeData": table.withUnsafeBufferPointer { Data(buffer: $0) }, "inputColorSpace": space,
        ])
    }
}
