import KarakeepKit
import SwiftUI

struct BookmarkListView: View {
    @Bindable var library: Library
    /// Brings the list back when a page has the whole window.
    var showList: () -> Void = {}
    @State private var swipe = RowSwipe()
    @State private var isNearEnd = false
    @State private var searchText = ""
    @FocusState private var isSearching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.kk.paper)
        .searchable(text: $searchText, prompt: "Search")
        .searchFocused($isSearching)
        // What it finds is in this list, which an expanded page has put away.
        .onChange(of: isSearching) { if $1 { showList() } }
        .focusedSceneValue(\.isSearching, Binding { isSearching } set: { isSearching = $0 })
        .task(id: searchText) {
            // Not for every letter. Emptied, it goes back at once.
            if !searchText.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            if !Task.isCancelled { await library.search(searchText) }
        }
        // Choosing a list, or adding a link, ends the search.
        .onChange(of: library.query) { if $1.isEmpty { searchText = "" } }
        .onChange(of: library.selection) { searchText = "" }
        .alert(library.actionFailure?.heading ?? "", isPresented: Binding(
            get: { library.actionFailure != nil }, set: { if !$0 { library.actionFailure = nil } }
        )) {
        } message: {
            Text(library.actionFailure?.message ?? "")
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
                if library.query != library.listedQuery {
                    ProgressView().controlSize(.small)
                        .accessibilityLabel("Searching")
                }
            }
            // The sidebar still shows the list there was before.
            if !library.listedQuery.isEmpty, library.selection != .all {
                Text("In all bookmarks")
                    .font(.kk.caption)
                    .foregroundStyle(Color.kk.inkMuted)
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
            Text(emptyMessage)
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
                // Other results start at their top.
                .id(library.listedQuery)
                // One added while scrolled down would arrive out of sight.
                .onChange(of: library.added?.id) { if let id = $1 { proxy.scrollTo(id) } }
        }
    }

    /// The Mac's table insets its rows by 8 pt itself.
    private static var rowInsets: EdgeInsets {
        #if os(macOS)
        EdgeInsets()
        #else
        EdgeInsets(top: 0, leading: Metrics.space2, bottom: 0, trailing: Metrics.space2)
        #endif
    }

    /// From a row's box to the dotted line below it. The box's lip takes up some of that.
    private static var ruleGap: CGFloat {
        #if os(macOS)
        Metrics.space1
        #else
        Metrics.space1 + 2
        #endif
    }

    private var swipeAnimation: Animation? { reduceMotion ? nil : .snappy(duration: 0.25) }

    private var rows: some View {
        List(selection: $library.selectedBookmarkID) {
            ForEach(library.bookmarks) { bookmark in
                VStack(spacing: Self.ruleGap) {
                    SwipedRow(id: bookmark.id, swipe: swipe, delete: { delete(bookmark) }) {
                        BookmarkRow(bookmark: bookmark, isSelected: bookmark.id == library.selectedBookmarkID)
                            #if os(iOS)
                            // While a row is open, a tap only puts it back.
                            .overlay {
                                if swipe.id != nil {
                                    Color.clear
                                        .contentShape(Rectangle())
                                        .onTapGesture { withAnimation(swipeAnimation) { swipe.close() } }
                                        .accessibilityHidden(true)
                                }
                            }
                            #endif
                    }
                    #if os(iOS)
                    .gesture(RowPan(id: bookmark.id, swipe: swipe, animation: swipeAnimation))
                    #endif
                    #if os(macOS)
                    // Not on iPad: there the system lifts the row's whole cell, which goes on under the sidebar, or leaves a
                    // stray shadow if only the row's box is asked for.
                    .contextMenu {
                        MarkButtons(bookmark: bookmark, library: library)
                        Divider()
                        Button("Delete", systemImage: "trash", role: .destructive) { delete(bookmark) }
                    }
                    #endif
                    // Outside the row's box, and lined up with its text. It stays where it is when the row is swiped.
                    DottedRule(.sub)
                        .padding(.horizontal, Metrics.space2)
                        .opacity(bookmark.id == library.bookmarks.last?.id ? 0 : 1)
                }
                .padding(.top, Metrics.space1)
                #if os(macOS)
                .background(SystemSelectionHidden())
                #endif
                // On iPad the clear row background is what hides the system's own selection.
                .listRowInsets(Self.rowInsets)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            if library.hasMore {
                end
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Metrics.space3)
                    .padding(.horizontal, Metrics.space2)
                    .listRowInsets(Self.rowInsets)
                    .listRowSeparator(.hidden)
                    #if os(iOS)
                    .listRowBackground(Color.clear)
                    #endif
                    .selectionDisabled()
            }
        }
        // Asked for a screen and a half ahead, so that the rows are there before the end is reached.
        .onScrollGeometryChange(for: Bool.self) {
            $0.visibleRect.maxY > $0.contentSize.height - 1.5 * $0.containerSize.height
        } action: { isNearEnd = $1 }
        // Again after each page and each reload, as the end can still be in sight.
        .onChange(of: NextPage(isWanted: isNearEnd && library.phase == .loaded, after: library.bookmarks.count), initial: true) {
            guard $1.isWanted else { return }
            Task {
                // A list that has just appeared has no height for a moment.
                try? await Task.sleep(for: .milliseconds(100))
                if isNearEnd { await library.loadMore() }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        #if os(macOS)
        .background(RowSwipeReader(swipe: swipe, ids: library.bookmarks.map(\.id), animation: swipeAnimation))
        #else
        .onScrollPhaseChange { if $1 == .interacting { withAnimation(swipeAnimation) { swipe.close() } } }
        .onChange(of: library.selectedBookmarkID) { swipe.close() }
        // In a task of its own: a redraw while it loads must not cancel it.
        .refreshable { await Task { await library.load() }.value }
        #endif
        .onChange(of: library.selection) { swipe.close() }
    }

    private var emptyMessage: String {
        guard library.listedQuery.isEmpty else { return "Nothing found for “\(library.listedQuery)”." }
        return switch library.selection {
        case .favourites: "No favourites yet."
        case .archive: "Nothing archived yet."
        case .all, .list, .tag: "No bookmarks here yet."
        }
    }

    private struct NextPage: Equatable {
        let isWanted: Bool
        let after: Int
    }

    /// Below the last row, while there are more to come.
    @ViewBuilder private var end: some View {
        if case .failed(let error) = library.more {
            VStack(spacing: Metrics.space3) {
                Text(error.message)
                    .font(.kk.body)
                    .foregroundStyle(Color.kk.inkMuted)
                    .multilineTextAlignment(.center)
                Button("Retry") { Task { await library.loadMore() } }
                    .buttonStyle(KeyButtonStyle())
            }
        } else {
            ProgressView().controlSize(.small)
                .accessibilityLabel("Loading more bookmarks")
        }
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
