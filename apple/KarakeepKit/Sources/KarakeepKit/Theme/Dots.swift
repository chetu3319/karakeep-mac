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
        Group {
            if dots.style.lineCap == .round {
                DotLine(size: dots.dotSize, pitch: dots.pitch).fill(color)
            } else {
                RuleLine().stroke(color, style: dots.style)
            }
        }
        .frame(height: dots.dotSize)
        .accessibilityHidden(true)
    }
}

/// Round dots from edge to edge. The pitch gives a little, so that the last one is on the edge that everything above it ends on.
struct DotLine: Shape {
    let size: CGFloat
    let pitch: CGFloat

    func path(in rect: CGRect) -> Path {
        let length = rect.width - size
        guard length > 0 else { return Path() }
        let gaps = max(1, (length / pitch).rounded())
        return Path { path in
            for dot in 0...Int(gaps) {
                path.addEllipse(in: CGRect(x: rect.minX + length * CGFloat(dot) / gaps, y: rect.midY - size / 2, width: size, height: size))
            }
        }
    }
}

private struct RuleLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}
