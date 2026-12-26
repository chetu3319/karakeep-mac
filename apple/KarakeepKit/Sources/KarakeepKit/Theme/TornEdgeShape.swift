import SwiftUI

/// A newspaper clipping: straight sides, with the top and bottom edges torn in a fixed gentle zigzag.
public struct TornEdgeShape: InsettableShape {
    /// How far each successive point bites into the edge. Repeats; the same every time.
    private static let bites: [CGFloat] = [0, 3.5, 1, 4, 0.5, 3, 0, 2.5, 1, 3.5, 0.5, 4, 1.5]
    private static let toothWidth: CGFloat = 8

    private var insetAmount: CGFloat = 0

    public init() {}

    public func inset(by amount: CGFloat) -> TornEdgeShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        // Counted before the inset, or an outline can have one tooth fewer than the shape it goes round.
        let teeth = max(1, Int(rect.width / Self.toothWidth))
        let step = r.width / CGFloat(teeth)
        func bite(_ i: Int) -> CGFloat { min(Self.bites[i % Self.bites.count], r.height / 2) }
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + bite(0)))
        for i in 1...teeth {
            p.addLine(to: CGPoint(x: min(r.minX + CGFloat(i) * step, r.maxX), y: r.minY + bite(i)))
        }
        // Back along the bottom, out of step with the top.
        for i in stride(from: teeth, through: 0, by: -1) {
            p.addLine(to: CGPoint(x: min(r.minX + CGFloat(i) * step, r.maxX), y: r.maxY - bite(i + 5)))
        }
        p.closeSubpath()
        return p
    }
}
