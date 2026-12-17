import KarakeepKit
import SwiftUI

/// Title over domain. The dotted rule below it is drawn by the list, so the last row can go without.
struct BookmarkRow: View {
    let bookmark: Bookmark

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
        .padding(.vertical, Metrics.space2)
        .accessibilityElement(children: .combine)
    }
}

#Preview("BookmarkRow, light") { BookmarkRowPreview() }
#Preview("BookmarkRow, dark") { BookmarkRowPreview().preferredColorScheme(.dark) }

private struct BookmarkRowPreview: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(PreviewBookmarks.all) { BookmarkRow(bookmark: $0) }
        }
        .padding(Metrics.space4)
        .frame(width: 320)
        .background(Color.kk.paper)
    }
}
