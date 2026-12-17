import SwiftUI

/// The seven dotted and dashed line kinds (`dots` in tokens.json). Each means one thing.
public enum Dots: CaseIterable, Sendable {
    case section, sub, leader, note, pending, ai, drop

    /// Round-dot size, or stroke width for the dashed kinds.
    public var dotSize: CGFloat {
        switch self {
        case .section, .note: 2
        case .sub, .leader, .pending, .drop: 1.5
        case .ai: 1
        }
    }

    /// Centre-to-centre pitch for dotted kinds; dash length plus gap for dashed kinds.
    public var pitch: CGFloat {
        switch self {
        case .section: 6
        case .sub, .leader, .note: 4
        case .ai: 3
        case .pending: 7
        case .drop: 10
        }
    }

    public var style: StrokeStyle {
        switch self {
        case .pending: StrokeStyle(lineWidth: dotSize, lineCap: .butt, dash: [4, 3])
        case .drop: StrokeStyle(lineWidth: dotSize, lineCap: .butt, dash: [6, 4])
        default: StrokeStyle(lineWidth: dotSize, lineCap: .round, dash: [0, pitch])
        }
    }
}

/// A horizontal line stroked with one of the dot styles.
public struct DottedRule: View {
    private let dots: Dots
    private let color: Color

    public init(_ dots: Dots = .sub, color: Color = .kk.inkMuted) {
        self.dots = dots
        self.color = color
    }

    public var body: some View {
        RuleLine(inset: dots.style.lineCap == .round ? dots.dotSize / 2 : 0)
            .stroke(color, style: dots.style)
            .frame(height: dots.dotSize)
            .accessibilityHidden(true)
    }
}

private struct RuleLine: Shape {
    /// Half the dot size, so the first and last round dots are not clipped.
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + inset, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.midY))
        return p
    }
}
