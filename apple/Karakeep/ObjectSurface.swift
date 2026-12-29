import KarakeepKit
import SwiftUI

/// What every object is made of: `paper` tinted by the ground, a hairline edge and a flat 2 pt lip.
struct ObjectSurface<S: InsettableShape>: View {
    let shape: S

    init(_ shape: S) { self.shape = shape }

    var body: some View {
        ZStack {
            shape.fill(Color.kk.keyEdge).offset(y: 2)
            shape.fill(Color.kk.paperRaised)
            Ground(isWhole: true).opacity(0.4).clipShape(shape)
            shape.inset(by: 0.5).stroke(Color.kk.hairline, lineWidth: 1)
        }
    }
}

extension View {
    /// One line of a ruled card: at least `height` tall, with a 1 pt rule along its bottom edge.
    func ruledLine(height: CGFloat) -> some View {
        padding(.bottom, 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: height, alignment: .bottomLeading)
            .overlay(alignment: .bottom) { Color.kk.cardRule.frame(height: 1) }
    }
}

/// Text of any length sitting on ruled lines, one line of text to each.
struct RuledText: View {
    let text: String
    @ScaledMetric(relativeTo: .body) private var pitch = 24

    var body: some View {
        Text(text)
            .font(.kk.reading)
            .lineHeight(.exact(points: pitch))
            .foregroundStyle(Color.kk.ink)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            // The exact line height centres each line; this sets it down onto its rule.
            .offset(y: pitch / 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { Rules(pitch: pitch).fill(Color.kk.cardRule) }
    }

    struct Rules: Shape {
        let pitch: CGFloat
        var offset: CGFloat = 0

        func path(in rect: CGRect) -> Path {
            var path = Path()
            let first = pitch - offset.truncatingRemainder(dividingBy: pitch)
            for y in stride(from: first, through: rect.height, by: pitch) {
                path.addRect(CGRect(x: rect.minX, y: rect.minY + y - 1, width: rect.width, height: 1))
            }
            return path
        }
    }
}

/// A printed-form row: mono label, then the value on one line.
struct FactRow: View {
    let label: String
    let value: String
    var help: String?
    @ScaledMetric(relativeTo: .caption) private var labelWidth = 84

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Metrics.space2) {
            Text(label)
                .font(.kk.kicker)
                .textCase(.uppercase)
                .tracking(0.88)
                .foregroundStyle(Color.kk.inkMuted)
                .frame(width: labelWidth, alignment: .leading)
            Text(value)
                .font(.kk.body)
                .foregroundStyle(Color.kk.ink)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .help(help ?? "")
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
