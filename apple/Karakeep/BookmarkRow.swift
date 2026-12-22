import KarakeepKit
import SwiftUI

/// Title over domain, in a rounded box that lifts when selected. The dotted rule between rows is
/// drawn by the list, outside the box.
struct BookmarkRow: View {
    let bookmark: Bookmark
    var isSelected = false

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space1) {
            Text(bookmark.displayTitle)
                .font(.kk.headline)
                .foregroundStyle(Color.kk.ink)
                .lineLimit(2)
            if let domain = bookmark.domain {
                Text(domain)
                    .font(.kk.kicker)
                    .textCase(.uppercase)
                    .tracking(0.88)
                    .foregroundStyle(Color.kk.inkMuted)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Metrics.space2)
        .background { if isSelected { LiftedBox() } }
        .accessibilityElement(children: .combine)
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
