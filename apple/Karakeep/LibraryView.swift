import KarakeepKit
import SwiftUI

/// The signed-in window: sidebar, bookmark list, detail.
struct LibraryView: View {
    let library: Library
    @State private var addingBookmark = false
    @State private var onScreen = PageOnScreen()
    @State private var columns = NavigationSplitViewVisibility.automatic
    #if os(macOS)
    @State private var isPageExpanded = false
    #else
    /// Whether the sidebar was open when the page was expanded, to go back to.
    @State private var hadSidebar = true
    /// Measured, as `columns` is only `automatic` until the first change.
    @State private var showsSidebar = false
    @State private var isWide = true
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// One column at a time, each with its own bar.
    private var isNarrow: Bool { sizeClass == .compact }
    #endif

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(library: library)
                #if os(macOS)
                // Always open, see `PaneFolder`. An iPad held upright has no room for that.
                .toolbar(removing: .sidebarToggle)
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
            DetailView(library: library, hasControlsOver: !isNarrow, addBookmark: { addingBookmark = true })
                .background(NoColumnLine())
                .navigationBarTitleDisplayMode(.inline)
            #else
            DetailView(library: library, isExpanded: isExpanded, addBookmark: { addingBookmark = true })
                .background(PaneFolder(isExpanded: isPageExpanded))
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
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
        #endif
        #if os(macOS)
        // Any narrower, and the page's buttons push + away from the list's edge.
        .frame(minWidth: 800, minHeight: 400)
        #endif
        .environment(onScreen)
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

#if os(iOS)
/// Paints the ground over the hairline the system draws between the list and the page: the ground goes on under both, and the page
/// has an edge of its own. Only hidden, the line would leave a white gap.
private struct NoColumnLine: UIViewRepresentable {
    func makeUIView(context: Context) -> Finder { Finder() }
    func updateUIView(_ view: Finder, context: Context) { view.setNeedsLayout() }

    final class Finder: UIView {
        private weak var line: UIView?
        /// The middle of the ground's gradient, from top to bottom.
        private let ground = CAGradientLayer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            ground.locations = [0, 0.24, 0.6, 1]
            registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (view: Finder, _) in
                view.setNeedsLayout()
            }
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if line?.window == nil { find() }
            guard let line else { return }
            let isPlain = traitCollection.accessibilityContrast == .high
            let colors: [Color] = isPlain ? Array(repeating: .kk.paper, count: 4) : [.kk.ground3, .kk.ground1, .kk.ground1, .kk.ground2]
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            ground.colors = colors.map { UIColor($0).resolvedColor(with: traitCollection).cgColor }
            // As tall as any window, or it would stop short after a turn.
            ground.frame = CGRect(x: 0, y: 0, width: 1, height: max(line.bounds.height, window?.bounds.height ?? 0))
            if ground.superlayer !== line.layer { line.layer.addSublayer(ground) }
            CATransaction.commit()
        }

        /// It is beside one of the views this is in, as wide as a hairline and as tall as the window.
        private func find() {
            var view: UIView = self
            while let parent = view.superview {
                line = parent.subviews.first {
                    $0 !== view && $0.subviews.isEmpty && $0.bounds.width > 0 && $0.bounds.width <= 1 && $0.bounds.height > 300
                }
                if line != nil { return }
                view = parent
            }
        }
    }
}
#endif

#Preview("Library, light") {
    Loaded { LibraryView(library: $0) }.frame(width: 960, height: 600)
}
#Preview("Library, dark") {
    Loaded { LibraryView(library: $0) }.frame(width: 960, height: 600)
        .preferredColorScheme(.dark)
}
