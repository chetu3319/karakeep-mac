import KarakeepKit
import SwiftUI

/// Title over domain, in a rounded box that lifts when selected. Every row is the same height. The dotted rule between rows is
/// drawn by the list, outside the box.
struct BookmarkRow: View {
    let bookmark: Bookmark
    var isSelected = false

    var body: some View {
        ZStack(alignment: .leading) {
            // Sizes every row alike: two title lines and a domain, at the current text size.
            lines(title: " ", domain: " ", isFavourite: true, reservesSpace: true)
                .hidden()
            lines(title: bookmark.displayTitle, domain: bookmark.domain, isFavourite: bookmark.favourited, reservesSpace: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Metrics.space2)
        .background { if isSelected { LiftedBox() } }
        .accessibilityElement(children: .combine)
    }

    private func lines(title: String, domain: String?, isFavourite: Bool, reservesSpace: Bool) -> some View {
        VStack(alignment: .leading, spacing: Metrics.space1) {
            Text(title)
                .font(.kk.headline)
                .foregroundStyle(Color.kk.ink)
                .lineLimit(2, reservesSpace: reservesSpace)
            if domain != nil || isFavourite {
                HStack(spacing: Metrics.space1) {
                    if isFavourite {
                        Image(systemName: MarkSymbol.favourite(true))
                            .foregroundStyle(Color.kk.yellowInk)
                            .accessibilityLabel("Favourite")
                    }
                    if let domain {
                        Text(domain)
                            .textCase(.uppercase)
                            .tracking(0.88)
                            .foregroundStyle(Color.kk.inkMuted)
                            .lineLimit(1)
                    }
                }
                .font(.kk.kicker)
            }
        }
    }
}

/// The guide's "raised" surface: `paper-raised`, a hairline edge and a solid 2 pt lip.
private struct LiftedBox: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusMd, style: .continuous)
        ZStack {
            shape.fill(Color.kk.keyEdge).offset(y: 2)
            shape.fill(Color.kk.paperRaised)
            shape.strokeBorder(Color.kk.hairline, lineWidth: 1)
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
