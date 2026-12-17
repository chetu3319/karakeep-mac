import KarakeepKit
import SwiftUI

struct BookmarkListView: View {
    @Bindable var library: Library

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.kk.paper)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Metrics.space2) {
            Text("All bookmarks")
                .font(.kk.display)
                .foregroundStyle(Color.kk.ink)
                .lineLimit(1)
            if let total = library.total {
                Text(total.formatted())
                    .font(.kk.numeral)
                    .foregroundStyle(Color.kk.inkMuted)
            }
        }
        .padding(.horizontal, Metrics.space4)
        .padding(.top, Metrics.space4)
        .padding(.bottom, Metrics.space3)
    }

    @ViewBuilder private var content: some View {
        if library.bookmarks.isEmpty, case .failed(let error) = library.phase {
            VStack(spacing: Metrics.space3) {
                Text(error.message)
                    .font(.kk.body)
                    .foregroundStyle(Color.kk.inkMuted)
                    .multilineTextAlignment(.center)
                Button("Retry") { Task { await library.load() } }
            }
            .padding(Metrics.space4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if library.bookmarks.isEmpty, library.phase == .loading || library.phase == .idle {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            list
        }
    }

    private var list: some View {
        List(selection: $library.selectedBookmarkID) {
            ForEach(library.bookmarks) { bookmark in
                VStack(spacing: 0) {
                    BookmarkRow(bookmark: bookmark)
                    if bookmark.id != library.bookmarks.last?.id {
                        DottedRule(.sub)
                    }
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            if library.hasMore {
                Text("More bookmarks load in a later step.")
                    .font(.kk.caption)
                    .foregroundStyle(Color.kk.inkMuted)
                    .padding(.vertical, Metrics.space3)
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
}

#Preview("List, light") {
    Loaded { BookmarkListView(library: $0) }.frame(width: 320, height: 420)
}
#Preview("List, dark") {
    Loaded { BookmarkListView(library: $0) }.frame(width: 320, height: 420)
        .preferredColorScheme(.dark)
}
#Preview("List, error") {
    Loaded(error: .unreachable) { BookmarkListView(library: $0) }.frame(width: 320, height: 420)
}
