import KarakeepKit
import SwiftUI

/// Title over where it is from or what it is, and a small picture if there is one, in a rounded box that lifts when selected. Every row is the same height. The dotted rule between rows is
/// drawn by the list, outside the box.
struct BookmarkRow: View {
    let bookmark: Bookmark
    var isSelected = false
    /// Without these the row is words only.
    var library: Library?
    var thumbnails: Thumbnails?
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        WordsAndPicture {
            words
            // The largest text needs the width.
            if !textSize.isAccessibilitySize, let library, let thumbnails, let thumbnail = bookmark.thumbnail {
                RowThumbnail(thumbnail: thumbnail, library: library, thumbnails: thumbnails)
            }
        }
        .padding(Metrics.space2)
        .background { if isSelected { LiftedBox() } }
        .accessibilityElement(children: .combine)
    }

    private var words: some View {
        ZStack(alignment: .leading) {
            // Sizes every row alike: two title lines and one below, at the current text size.
            lines(title: " ", origin: " ", isFavourite: true, reservesSpace: true)
                .hidden()
            lines(title: bookmark.displayTitle, origin: bookmark.origin, isFavourite: bookmark.favourited, reservesSpace: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func lines(title: String, origin: String, isFavourite: Bool, reservesSpace: Bool) -> some View {
        VStack(alignment: .leading, spacing: Metrics.space1) {
            Text(title)
                .font(.kk.headline)
                .foregroundStyle(Color.kk.ink)
                .lineLimit(2, reservesSpace: reservesSpace)
            HStack(spacing: Metrics.space1) {
                if isFavourite {
                    Image(systemName: MarkSymbol.favourite(true))
                        .foregroundStyle(Color.kk.yellowInk)
                        .accessibilityLabel("Favourite")
                }
                Text(origin)
                    .textCase(.uppercase)
                    .tracking(0.88)
                    .foregroundStyle(Color.kk.inkMuted)
                    .lineLimit(1)
            }
            .font(.kk.kicker)
        }
    }
}

/// The words, then the picture as a square just as tall, at any text size. A picture that takes no room leaves it to the words.
private struct WordsAndPicture: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // The words are as tall at any width.
        let words = subviews[0].sizeThatFits(proposal)
        return CGSize(width: proposal.width ?? words.width, height: words.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var width = bounds.width
        if subviews.count > 1 {
            let square = ProposedViewSize(width: bounds.height, height: bounds.height)
            let taken = subviews[1].sizeThatFits(square).width
            subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.minY), anchor: .topTrailing, proposal: square)
            if taken > 0 { width -= taken + Metrics.space3 }
        }
        // Offered a height, a title that just fits in two lines may be cut to one.
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: width, height: nil))
    }
}

/// The chosen row: a frosted pane with a hairline edge and a solid 2 pt lip.
struct LiftedBox: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusMd, style: .continuous)
        ZStack {
            // Only the part that shows, or it would darken the pane from behind.
            shape.offset(y: 2).subtracting(shape).fill(Color.kk.keyEdge)
            Frost(shape: shape)
            // In the dark the hairline is as dark as the ground.
            shape.strokeBorder(scheme == .dark ? Color.kk.ink.opacity(0.45) : Color.kk.hairline, lineWidth: 1)
        }
    }
}

#Preview("BookmarkRow, light") { BookmarkRowPreview() }
#Preview("BookmarkRow, dark") { BookmarkRowPreview().preferredColorScheme(.dark) }

private struct BookmarkRowPreview: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(PreviewBookmarks.all) { BookmarkRow(bookmark: $0, isSelected: $0.id == "b2") }
        }
        .padding(Metrics.space4)
        .frame(width: 320)
        .background(Color.kk.paper)
    }
}
