import KarakeepKit
import SwiftUI

struct BookmarkListView: View {
    @Bindable var library: Library
    @State private var swipe = RowSwipe()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.kk.paper)
        .alert("“\(library.deleteFailure?.title ?? "")” wasn't deleted.", isPresented: Binding(
            get: { library.deleteFailure != nil }, set: { if !$0 { library.deleteFailure = nil } }
        )) {
        } message: {
            Text(library.deleteFailure?.message ?? "")
        }
    }

    private static let alreadySaved = "Already in your library."

    private var header: some View {
        VStack(alignment: .leading, spacing: Metrics.space1) {
            HStack(alignment: .firstTextBaseline, spacing: Metrics.space2) {
                Text(library.title)
                    .font(.kk.display)
                    .foregroundStyle(Color.kk.ink)
                    .lineLimit(2)
                if let count = library.count {
                    Text(count.formatted())
                        .font(.kk.numeral)
                        .foregroundStyle(Color.kk.inkMuted)
                }
            }
            if library.alreadySaved != nil {
                Text(Self.alreadySaved)
                    .font(.kk.caption)
                    .foregroundStyle(Color.kk.inkMuted)
            }
        }
        .onChange(of: library.alreadySaved) {
            if $1 != nil { AccessibilityNotification.Announcement(Self.alreadySaved).post() }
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
                    .buttonStyle(KeyButtonStyle())
            }
            .padding(Metrics.space4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if library.bookmarks.isEmpty, library.phase == .loading || library.phase == .idle {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if library.bookmarks.isEmpty, library.phase == .loaded, !library.hasMore {
            Text("No bookmarks here yet.")
                .font(.kk.body)
                .foregroundStyle(Color.kk.inkMuted)
                .multilineTextAlignment(.center)
                .padding(Metrics.space4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            list
        }
    }

    /// The table insets its rows by 8 pt; with the row's own 8 pt, text lands on the title's 16 pt edge.
    private var list: some View {
        ScrollViewReader { proxy in
            rows
                // One added while scrolled down would arrive out of sight.
                .onChange(of: library.added?.id) { if let id = $1 { proxy.scrollTo(id) } }
        }
    }

    private var rows: some View {
        List(selection: $library.selectedBookmarkID) {
            ForEach(library.bookmarks) { bookmark in
                VStack(spacing: Metrics.space1) {
                    SwipedRow(id: bookmark.id, swipe: swipe, delete: { delete(bookmark) }) {
                        BookmarkRow(bookmark: bookmark, isSelected: bookmark.id == library.selectedBookmarkID)
                    }
                    // Outside the row's box, and lined up with its text. It stays where it is when the row is swiped.
                    DottedRule(.sub)
                        .padding(.horizontal, Metrics.space2)
                        .opacity(bookmark.id == library.bookmarks.last?.id ? 0 : 1)
                }
                .padding(.top, Metrics.space1)
                .background(SystemSelectionHidden())
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            if library.hasMore {
                Text("More bookmarks load in a later step.")
                    .font(.kk.caption)
                    .foregroundStyle(Color.kk.inkMuted)
                    .padding(.vertical, Metrics.space3)
                    .padding(.horizontal, Metrics.space2)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(RowSwipeReader(swipe: swipe, ids: library.bookmarks.map(\.id),
                                   animation: reduceMotion ? nil : .snappy(duration: 0.25)))
        .onChange(of: library.selection) { swipe.close() }
    }

    /// Deleting can't be undone, so it always takes a press: a long swipe only shows the key.
    private func delete(_ bookmark: Bookmark) {
        swipe.close()
        Task { await library.delete(bookmark) }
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
