import SwiftUI

/// A rounded rectangle with half-round notches top and bottom where the stub on the right begins.
public struct TicketShape: InsettableShape {
    public var stubWidth: CGFloat
    public var notchRadius: CGFloat
    public var cornerRadius: CGFloat
    private var insetAmount: CGFloat = 0

    public init(stubWidth: CGFloat = 108, notchRadius: CGFloat = 8, cornerRadius: CGFloat = Metrics.radiusMd) {
        self.stubWidth = stubWidth
        self.notchRadius = notchRadius
        self.cornerRadius = cornerRadius
    }

    public func inset(by amount: CGFloat) -> TicketShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let c = min(cornerRadius, r.height / 2)
        let n = notchRadius
        let px = r.maxX - stubWidth
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: px - n, y: r.minY))
        // Top notch bulges down into the ticket.
        p.addArc(center: CGPoint(x: px, y: r.minY), radius: n,
                 startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + c), radius: c)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX - c, y: r.maxY), radius: c)
        p.addLine(to: CGPoint(x: px + n, y: r.maxY))
        // Bottom notch bulges up.
        p.addArc(center: CGPoint(x: px, y: r.maxY), radius: n,
                 startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true)
        p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY - c), radius: c)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + c, y: r.minY), radius: c)
        p.closeSubpath()
        return p
    }

    /// The vertical perforation line at the stub's edge, between the notches.
    /// Inset 10 pt from top and bottom, as in the design guide. Stroke it with `Dots.sub.style`.
    public func perforation(in rect: CGRect) -> Path {
        let x = rect.maxX - stubWidth
        var p = Path()
        p.move(to: CGPoint(x: x, y: rect.minY + 10))
        p.addLine(to: CGPoint(x: x, y: rect.maxY - 10))
        return p
    }
}

#Preview("TicketShape, light") { TicketPreview() }
#Preview("TicketShape, dark") { TicketPreview().preferredColorScheme(.dark) }

private struct TicketPreview: View {
    var body: some View {
        ZStack {
            Color.kk.paper
            GeometryReader { geo in
                let rect = CGRect(origin: .zero, size: geo.size)
                let shape = TicketShape()
                shape.fill(Color.kk.paperRaised)
                shape.inset(by: 0.5).stroke(Color.kk.hairline)
                shape.perforation(in: rect).stroke(Color.kk.inkMuted, style: Dots.sub.style)
            }
            .frame(width: 320, height: 120)
        }
        .frame(width: 380, height: 180)
    }
}
