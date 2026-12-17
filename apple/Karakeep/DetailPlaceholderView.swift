import KarakeepKit
import SwiftUI

struct DetailPlaceholderView: View {
    let library: Library

    var body: some View {
        Group {
            if let bookmark = library.selectedBookmark {
                Text(bookmark.displayTitle)
                    .font(.system(size: 28, weight: .semibold, design: .serif))
                    .foregroundStyle(Color.kk.ink)
                    .frame(maxWidth: 680, alignment: .leading)
                    .padding(Metrics.space8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                Text("Select a bookmark")
                    .font(.kk.body)
                    .foregroundStyle(Color.kk.inkMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.kk.paperRaised)
    }
}
