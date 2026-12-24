import KarakeepKit
import SwiftUI

/// Summary, note and tags, numbered over those the bookmark has.
struct DetailSections: View {
    let bookmark: Bookmark
    let library: Library
    var showsSummary = true

    private enum Part: String {
        case summary = "Summary", note = "Note", tags = "Tags"

        var color: Color {
            switch self {
            case .summary: .kk.blueInk
            case .note: .kk.inkMuted
            case .tags: .kk.pinkInk
            }
        }
    }

    private var parts: [Part] {
        var parts: [Part] = []
        if showsSummary, bookmark.summary?.nonBlank != nil { parts.append(.summary) }
        if bookmark.note?.nonBlank != nil { parts.append(.note) }
        if !bookmark.tags.isEmpty { parts.append(.tags) }
        return parts
    }

    var body: some View {
        ForEach(Array(parts.enumerated()), id: \.element) { index, part in
            VStack(alignment: .leading, spacing: Metrics.space3) {
                SectionHeader(number: index + 1, kicker: part.rawValue, color: part.color)
                switch part {
                case .summary: reading(bookmark.summary?.nonBlank ?? "")
                case .note: reading(bookmark.note?.nonBlank ?? "")
                case .tags: tags
                }
            }
        }
    }

    private func reading(_ text: String) -> some View {
        Text(text)
            .font(.kk.reading)
            .foregroundStyle(Color.kk.ink)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var tags: some View {
        FlowLayout(spacing: Metrics.space2) {
            ForEach(bookmark.tags, id: \.id) { tag in
                Button {
                    library.showTag(id: tag.id)
                } label: {
                    HStack(spacing: Metrics.space1) {
                        Circle()
                            .fill(TagColor.forTag(id: tag.id).color)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                        Text(tag.name)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(KeyButtonStyle())
                .controlSize(.small)
                .help(tag.name)
            }
        }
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
