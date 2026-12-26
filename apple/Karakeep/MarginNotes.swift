import KarakeepKit
import SwiftUI

// The closed notes beside a PDF's pages, on Mac and iPad.

/// All that changes how a note looks, so it is made again only for that.
struct NoteFace: Equatable {
    let note: String
    let color: HighlightColor
    let side: NoteGeometry.Side
    let width: CGFloat
    let failed: Bool
    let pending: Bool
    let floating: Bool
    let quote: String?
    /// A dot whose note shows.
    let isStrong: Bool
}

/// Paper, a hairline, and the highlight's colour on the edge its line arrives at.
private struct CardFace: ViewModifier {
    let color: HighlightColor
    let side: NoteGeometry.Side
    var pending = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusSm)
        content
            .background(Color.kk.paperRaised)
            .overlay(alignment: side == .right ? .leading : .trailing) { Swatch.shade(color).frame(width: 4) }
            .clipShape(shape)
            .overlay {
                // Dashed until the server has it, as its mark is.
                if pending {
                    shape.strokeBorder(Color.kk.inkMuted, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                } else {
                    shape.strokeBorder(Color.kk.hairline, lineWidth: 1)
                }
            }
    }
}

struct MarginNote: View {
    let shown: NoteFace

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space1) {
            Text(verbatim: shown.note)
                .font(.kk.callout)
                .foregroundStyle(Color.kk.ink)
                .lineLimit(4)
            if shown.failed {
                Text("Not saved")
                    .font(.kk.caption)
                    .foregroundStyle(Color.kk.signal)
            }
        }
        .padding(.horizontal, Metrics.space3)
        .padding(.vertical, Metrics.space2)
        .frame(width: shown.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(CardFace(color: shown.color, side: shown.side, pending: shown.pending))
    }
}

/// Where there is no room for a card.
struct NoteMarker: View {
    let shown: NoteFace

    var body: some View {
        Image(systemName: shown.failed ? "exclamationmark" : "text.alignleft")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(shown.failed ? Color.kk.signal : Color.kk.ink)
            .frame(width: NoteGeometry.marker.width, height: NoteGeometry.marker.height)
            .modifier(CardFace(color: shown.color, side: shown.side, pending: shown.pending))
    }
}
