import KarakeepKit
import SwiftUI

/// Summary, if there is one, then what the reader adds: note, tags and lists.
struct DetailSections: View {
    let bookmark: Bookmark
    let library: Library
    var showsSummary = true

    private enum Part: String {
        case summary = "Summary", note = "Note", tags = "Tags", lists = "Lists"

        var color: Color {
            switch self {
            case .summary: .kk.blueInk
            case .note: .kk.inkMuted
            case .tags: .kk.pinkInk
            case .lists: .kk.greenInk
            }
        }
    }

    /// A bookmark that is a note is written on itself. One put on it elsewhere still shows.
    private var needsNote: Bool {
        if case .text = bookmark.content { return bookmark.note?.nonBlank != nil }
        return true
    }

    private var parts: [Part] {
        (showsSummary && bookmark.summary?.nonBlank != nil ? [.summary] : []) + (needsNote ? [.note] : []) + [.tags]
            // Lists are made in Karakeep itself, so without any there is nothing to choose.
            + (library.manualLists.isEmpty ? [] : [.lists])
    }

    var body: some View {
        ForEach(Array(parts.enumerated()), id: \.element) { index, part in
            VStack(alignment: .leading, spacing: Metrics.space3) {
                SectionHeader(number: index + 1, kicker: part.rawValue, color: part.color)
                switch part {
                case .summary: ReadingText(text: bookmark.summary?.nonBlank ?? "")
                case .note: BookmarkNote(bookmark: bookmark, library: library)
                case .tags: BookmarkTags(bookmark: bookmark, library: library)
                case .lists: BookmarkLists(bookmark: bookmark, library: library)
                }
            }
        }
    }
}

struct ReadingText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.kk.reading)
            .foregroundStyle(Color.kk.ink)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Left to right, wrapping onto new lines. Nothing is offered more than the full width.
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, in: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(subviews, in: bounds.width).frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, in width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width { size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            widest = max(widest, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (frames, CGSize(width: widest, height: y + rowHeight))
    }
}
