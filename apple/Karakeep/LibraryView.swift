import KarakeepKit
import SwiftUI

/// The signed-in window: sidebar, bookmark list, detail.
struct LibraryView: View {
    let library: Library
    @State private var addingBookmark = false
    @State private var columns = NavigationSplitViewVisibility.automatic
    #if os(macOS)
    @State private var isPageExpanded = false
    #else
    /// Whether the sidebar was open when the page was expanded, to go back to.
    @State private var hadSidebar = true
    /// Measured, as `columns` is only `automatic` until the first change.
    @State private var showsSidebar = false
    @State private var isWide = true
    @State private var onScreen = PageOnScreen()
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// One column at a time, each with its own bar.
    private var isNarrow: Bool { sizeClass == .compact }
    #endif

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(library: library)
                #if os(macOS)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
                #else
                // Text is larger here and the rows deeper set, and "All bookmarks" must fit.
                .navigationSplitViewColumnWidth(min: 240, ideal: 280, max: 320)
                #endif
        } content: {
            BookmarkListView(library: library, showList: { if isExpanded.wrappedValue { isExpanded.wrappedValue = false } })
                .navigationSplitViewColumnWidth(min: 280, ideal: 320, max: 420)
                #if os(iOS)
                // The list goes on under an open sidebar, and leaves room for it.
                .onGeometryChange(for: Bool.self) { $0.safeAreaInsets.leading > 0 } action: { showsSidebar = $0 }
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem {
                        Button("Add Bookmark…", systemImage: "plus") { addingBookmark = true }
                            .help("Add a bookmark (⌘N)")
                    }
                }
        } detail: {
            #if os(iOS)
            DetailView(library: library, hasControlsOver: !isNarrow)
                .navigationBarTitleDisplayMode(.inline)
            #else
            DetailView(library: library, isExpanded: isExpanded)
                .background(PaneFolder(isExpanded: isExpanded))
            #endif
        }
        #if os(iOS)
        .overlay(alignment: .topTrailing) {
            // In portrait an open sidebar lies over the page and dims it. A touch there only closes the sidebar.
            let isCovered = columns == .all && !isWide
            if !isNarrow {
                ReadingControls(library: library, isExpanded: isExpanded)
                    .opacity(isCovered ? 0.4 : 1)
                    .animation(.default, value: isCovered)
                    .allowsHitTesting(!isCovered)
                    .accessibilityHidden(isCovered)
            }
        }
        .environment(onScreen)
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
        #endif
        // The system reopens the app as it was left, but with no bookmark chosen: an empty window.
        .onChange(of: isExpanded.wrappedValue && library.selectedBookmark == nil, initial: true) {
            if $1 { isExpanded.wrappedValue = false }
        }
        .navigationTitle("Karakeep")
        .sheet(isPresented: $addingBookmark) { AddBookmarkSheet(library: library) }
        .modifier(ActionFailures(library: library))
        .focusedSceneValue(\.addingBookmark, addingBookmark ? nil : $addingBookmark)
        .focusedSceneValue(\.openBookmark, library.selectedBookmark.map { OpenBookmark(bookmark: $0, library: library) })
        .focusedSceneValue(\.isExpanded, library.selectedBookmark.flatMap(Reading.init) == nil ? nil : isExpanded)
    }

    #if os(macOS)
    private var isExpanded: Binding<Bool> { $isPageExpanded }
    #else
    /// Read from the columns, so that the system's own sidebar button ends it too.
    private var isExpanded: Binding<Bool> {
        Binding {
            columns == .detailOnly
        } set: { expands in
            if expands {
                hadSidebar = showsSidebar
                withAnimation { columns = .detailOnly }
            } else {
                withAnimation { columns = .doubleColumn }
                // Asked for all three at once, the system stops at two. Turned to portrait since, the sidebar would lie over the page.
                if hadSidebar, isWide { Task { withAnimation { columns = .all } } }
            }
        }
    }
    #endif
}

#Preview("Library, light") {
    Loaded { LibraryView(library: $0) }.frame(width: 960, height: 600)
}
#Preview("Library, dark") {
    Loaded { LibraryView(library: $0) }.frame(width: 960, height: 600)
        .preferredColorScheme(.dark)
}
