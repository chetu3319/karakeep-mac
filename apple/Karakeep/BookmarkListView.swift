import KarakeepKit
import SwiftUI

struct BookmarkListView: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Bindable var library: Library
    /// Brings the list back when a page has the whole window.
    var showList: () -> Void = {}
    @State private var swipe = RowSwipe()
    @State private var thumbnails = Thumbnails()
    @State private var searchText = ""
    @FocusState private var isSearching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { Ground().ignoresSafeArea() }
        #if os(macOS)
        .searchable(text: $searchText, prompt: "Search")
        #else
        // A button in the bar, not a row of its own that the other columns don't have.
        .searchable(text: $searchText, prompt: "Search")
        .searchToolbarBehavior(.minimize)
        .toolbar { DefaultToolbarItem(kind: .search, placement: .topBarTrailing) }
        #endif
        .searchFocused($isSearching)
        // What it finds is in this list, which an expanded page has put away.
        .onChange(of: isSearching) { if $1 { showList() } }
        .focusedSceneValue(\.isSearching, Binding { isSearching } set: { isSearching = $0 })
        .task(id: searchText) {
            // Not for every letter. Emptied, it goes back at once.
            if !searchText.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            if !Task.isCancelled { await library.search(searchText) }
        }
        // Choosing a list, or adding a bookmark, ends the search.
        .onChange(of: library.query) { if $1.isEmpty { searchText = "" } }
        .onChange(of: library.selection) { searchText = "" }
    }

    private static let alreadySaved = "Already in your library."

    /// The count is beside the title, or below it when the text is very large.
    private var heading: AnyLayout {
        textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metrics.space1))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Metrics.space2))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Metrics.space1) {
            heading {
                Text(library.title)
                    .font(.kk.display)
                    .foregroundStyle(Color.kk.ink)
                    .lineLimit(2)
                    // One long word of the largest text is wider than the column.
                    .minimumScaleFactor(textSize.isAccessibilitySize ? 0.6 : 1)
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
        // Level with the sidebar's first row and the page's first line.
        .padding(.top, Metrics.space1)
        .padding(.bottom, Metrics.space3)
    }

    /// A search is still for bookmarks, and its results take the highlights' place.
    private var isListingHighlights: Bool { library.selection == .highlights && library.listedQuery.isEmpty }

    @ViewBuilder private var content: some View {
        if isListingHighlights {
            HighlightList(library: library)
        } else if library.bookmarks.isEmpty, case .failed(let error) = library.phase {
            ListFailure(error: error) { Task { await library.load() } }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if library.bookmarks.isEmpty, library.phase == .loading || library.phase == .idle {
            ProgressView().controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if library.bookmarks.isEmpty, library.phase == .loaded, !library.hasMore {
            ListMessage(text: emptyMessage)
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
    static var rowInsets: EdgeInsets {
        #if os(macOS)
        EdgeInsets()
        #else
        EdgeInsets(top: 0, leading: Metrics.space2, bottom: 0, trailing: Metrics.space2)
        #endif
    }

    /// From a row's box to the dotted line below it. The box's lip takes up some of that.
    static var ruleGap: CGFloat {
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
                        BookmarkRow(bookmark: bookmark, isSelected: bookmark.id == library.selectedBookmarkID,
                                    library: library, thumbnails: thumbnails)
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
                ListEnd(more: library.more, what: "bookmarks") { Task { await library.loadMore() } }
            }
        }
        .modifier(LoadsNearEnd(isReady: library.phase == .loaded, count: library.bookmarks.count) { await library.loadMore() })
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
        case .all, .list, .tag, .highlights: "No bookmarks here yet."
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
