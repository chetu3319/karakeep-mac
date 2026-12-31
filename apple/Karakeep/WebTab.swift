import KarakeepKit
import SwiftUI
import WebKit

/// The page of one bookmark.
struct WebLink: Hashable {
    let bookmarkID: Bookmark.ID
    let url: URL
}

/// The live page of a link bookmark, filling the pane. The site is first contacted when this appears, and the page is closed
/// when it goes. Details may cover it in between (`isActive` false).
struct WebTab: View {
    let link: WebLink
    let library: Library
    let shelf: ReaderShelf
    let isActive: Bool
    @Environment(\.webSource) private var source
    @State private var page: BrowserPage?
    @State private var reader: WebReader?
    #if os(iOS)
    @Environment(PageOnScreen.self) private var onScreen: PageOnScreen?
    #endif

    var body: some View {
        ZStack {
            Color.clear
            if let page, let reader { WebSurface(page: page, reader: reader) }
        }
        .opacity(isActive ? 1 : 0)
        .allowsHitTesting(isActive)
        .accessibilityHidden(!isActive)
        .focusedSceneValue(\.browserPage, isActive ? page : nil)
        #if os(iOS)
        .onChange(of: isActive ? page : nil, initial: true) { onScreen?.page = $1 }
        #endif
        .focusedSceneValue(\.highlightActions, isActive ? reader.map(HighlightActions.init) : nil)
        .onAppear {
            guard page == nil else { return }
            let page = BrowserPage(url: link.url, source: source)
            page.isActive = isActive
            let reader = shelf.reader(for: link, library: library)
            reader.page = page
            self.page = page
            self.reader = reader
            page.loadBookmark()
            reader.loadHighlights()
            reader.takeJump()
        }
        .onChange(of: library.jump) { reader?.takeJump() }
        .onChange(of: isActive) {
            page?.isActive = $1
            if !$1 { reader?.closeNote(save: true) }
        }
        // They may have been out of reach, or changed.
        .onChange(of: page?.reloads) { if $0 != nil, $1 != nil { reader?.loadHighlights() } }
        .onDisappear {
            if let reader { shelf.leave(reader) }
            #if os(iOS)
            // The next one's may be there already.
            if onScreen?.page === page { onScreen?.page = nil }
            #endif
            page?.close()
            reader = nil
            page = nil
        }
    }
}

/// The highlights of a page being read.
@Observable @MainActor
final class WebReader: HighlightKeeper {
    let link: WebLink
    /// Nil once the page has been closed.
    @ObservationIgnored weak var page: BrowserPage?
    /// There is selected text on the bookmark's own page, in view or not.
    var hasSelection = false
    /// Where in the page's text the marks made here are.
    @ObservationIgnored private var places: [Mark.ID: Int] = [:]

    init(link: WebLink, library: Library) {
        self.link = link
        super.init(bookmarkID: link.bookmarkID, library: library)
    }

    override var canHighlight: Bool { hasSelection }

    /// What the page is to mark. It finds the places itself.
    var items: [PageMarks.Item] { marks.map { PageMarks.Item($0, at: places[$0.id]) } }

    override func highlightSelection(_ color: HighlightColor, note: Bool) {
        guard hasSelection, let page else { return }
        hasSelection = false
        dropSelection()
        Task {
            guard let (quote, place) = await page.takeSelection() else { return }
            let id: Mark.ID
            if let same = marks.first(where: { isSame($0, quote) }) {
                id = same.id
                if !note { setColor(color, of: id) }
            } else {
                let mark = Mark(quote: quote, color: color)
                id = mark.id
                places[id] = place
                add(mark)
            }
            if note { openNote(id) }
        }
    }

    private func isSame(_ mark: Mark, _ quote: Quote) -> Bool {
        mark.text == quote.text && (mark.stored?.startOffset ?? mark.quote?.startOffset) == quote.startOffset
    }

    /// The page has gone, or been loaded afresh: what was selected went with it, and places made in it no longer count.
    func pageLeft() {
        closeNote(save: true)
        places = [:]
    }

    func close() {
        stopReading()
        hasSelection = false
        places = [:]
    }
}

/// The page and an open note over it, its progress line, and what went wrong if it did.
private struct WebSurface: View {
    let page: BrowserPage
    let reader: WebReader
    @Environment(\.openURL) private var openURL
    #if os(iOS)
    @State private var place = NotePlace()
    #endif

    var body: some View {
        pane
        .overlay { if let failure = page.failure { problem(failure) } }
        .overlay(alignment: .top) { if page.isLoading { ProgressLine(value: page.progress) } }
    }

    @ViewBuilder private var pane: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            GeometryReader { pane in
                WebViewHost(page: page, reader: reader, items: reader.items, openID: reader.openID,
                            soughtID: reader.sought?.id, notes: reader.marks.map(reader.cardNote), topInset: pane.safeAreaInsets.top,
                            isActive: page.isActive, hasPainted: page.hasPainted)
                    .overlay { SelectionOverlay(reader: reader, topInset: pane.safeAreaInsets.top) }
                    // Under the window's toolbar, as in Safari: the page has the pane to itself.
                    .ignoresSafeArea()
            }
            HighlightStrip(reader: reader)
        }
        #else
        ZStack {
            VStack(spacing: 0) {
                GeometryReader { pane in
                    WebViewHost(page: page, reader: reader, place: place, items: reader.items, openID: reader.openID,
                                soughtID: reader.sought?.id, isBookmarkPage: page.isBookmarkPage, topInset: pane.safeAreaInsets.top,
                                isActive: page.isActive, hasPainted: page.hasPainted)
                        // Under the toolbar, as in Safari, but not under a sidebar at the side.
                        .ignoresSafeArea(.container, edges: .vertical)
                }
                HighlightStrip(reader: reader)
            }
            // The page stays where it is when a note, or a sheet over the window, is typed in.
            .ignoresSafeArea(.keyboard)
            TouchNote(reader: reader, place: place)
        }
        #endif
    }

    private func problem(_ failure: WebFailure) -> some View {
        VStack(spacing: Metrics.space3) {
            Text(failure.title)
                .font(.kk.title)
                .foregroundStyle(Color.kk.ink)
                .accessibilityAddTraits(.isHeader)
            Text(failure.message)
                .font(.kk.body)
                .foregroundStyle(Color.kk.inkMuted)
            HStack(spacing: Metrics.space3) {
                if page.canDismissFailure {
                    Button("Back to page") { page.dismissFailure() }
                        .buttonStyle(KeyButtonStyle())
                }
                if failure.reason == .notAPage, let url = failure.url {
                    // The only way to get at the file.
                    Button("Open in browser") { openURL(url) }
                        .buttonStyle(KeyButtonStyle(prominent: true))
                } else {
                    Button("Try again") { page.retry() }
                        .buttonStyle(KeyButtonStyle(prominent: true))
                }
            }
        }
        .multilineTextAlignment(.center)
        .padding(Metrics.space8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.kk.paperRaised)
    }
}

/// How much of the page has arrived, as WebKit reports it.
private struct ProgressLine: View {
    let value: Double

    var body: some View {
        Color.kk.signal
            .frame(height: 2)
            .scaleEffect(x: min(max(value, 0), 1), anchor: .leading)
            .accessibilityElement()
            .accessibilityLabel("Loading page")
            .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
    }
}

#if os(macOS)
private struct WebViewHost: NSViewRepresentable {
    let page: BrowserPage
    let reader: WebReader
    // Passed in so that a change to any of them updates the view.
    let items: [PageMarks.Item]
    let openID: HighlightKeeper.Mark.ID?
    let soughtID: HighlightKeeper.Mark.ID?
    let notes: [String?]
    /// How much of the top lies under the window's toolbar. The page starts below it and scrolls beneath it.
    let topInset: CGFloat
    let isActive: Bool
    let hasPainted: Bool

    func makeNSView(context: Context) -> AnnotatedWebView { AnnotatedWebView(page: page, reader: reader) }

    func updateNSView(_ view: AnnotatedWebView, context: Context) {
        view.topInset = topInset
        // A hidden web view is treated like a background tab.
        page.webView.isHidden = !isActive
        view.card.isHidden = !isActive
        // The pane shows through until there is something to see, rather than white.
        page.webView.alphaValue = hasPainted ? 1 : 0
        view.update(items)
        page.soughtID = soughtID
    }
}
#else
private struct WebViewHost: UIViewRepresentable {
    let page: BrowserPage
    let reader: WebReader
    let place: NotePlace
    // Passed in so that a change to any of them updates the view.
    let items: [PageMarks.Item]
    let openID: HighlightKeeper.Mark.ID?
    let soughtID: HighlightKeeper.Mark.ID?
    let isBookmarkPage: Bool
    /// How much of the top lies under the toolbar. The page starts below it and scrolls beneath it.
    let topInset: CGFloat
    let isActive: Bool
    let hasPainted: Bool

    func makeCoordinator() -> SpotKeeper { SpotKeeper(scroller: page.webView.scrollView, place: place) }

    func makeUIView(context: Context) -> WKWebView {
        let keeper = context.coordinator
        page.events = BrowserPage.Events(
            clicked: { [weak reader] id in
                if let id { reader?.openNote(id) } else { reader?.closeNote(save: true) }
            },
            selected: { [weak reader] isSelected, _ in reader?.hasSelection = isSelected },
            laidOut: { [weak keeper] in keeper?.spot = $0 },
            left: { [weak reader] in reader?.pageLeft() },
            sought: { [weak reader] in reader?.soughtEnded($0, found: $1) })
        return page.webView
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        view.obscuredContentInsets = UIEdgeInsets(top: topInset, left: 0, bottom: 0, right: 0)
        // A hidden web view is treated like a background tab.
        view.isHidden = !isActive
        // The pane shows through until there is something to see, rather than white.
        view.alpha = hasPainted ? 1 : 0
        page.webView.highlight = isBookmarkPage ? { [weak reader] color, note in
            // The menu is only there for a selection, which the page may not have told of yet.
            reader?.hasSelection = true
            reader?.highlightSelection(color, note: note)
        } : nil
        page.items = items
        page.followedID = openID
        page.soughtID = soughtID
    }

    /// The page is drawn in another process and says where the words are a little late. Kept as a place on the page, they are
    /// followed here as it is scrolled, so the note doesn't trail behind them.
    @MainActor
    final class SpotKeeper {
        private let scroller: UIScrollView
        private let place: NotePlace
        private var watching: [NSKeyValueObservation] = []
        var spot: PageMarks.Spot? { didSet { arrange() } }

        init(scroller: UIScrollView, place: NotePlace) {
            self.scroller = scroller
            self.place = place
            watching = [scroller.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.arrange() } }]
            place.scroll = { [weak scroller] by in
                guard let scroller else { return }
                scroller.setContentOffset(CGPoint(x: scroller.contentOffset.x, y: scroller.contentOffset.y + by), animated: true)
            }
        }

        private func arrange() {
            let zoom = scroller.zoomScale, offset = scroller.contentOffset
            let lines = (spot?.lines ?? []).map { line in
                CGRect(x: (line.minX + (spot?.scroll.x ?? 0)) * zoom - offset.x, y: (line.minY + (spot?.scroll.y ?? 0)) * zoom - offset.y,
                       width: line.width * zoom, height: line.height * zoom)
            }
            if place.lines != lines { place.lines = lines }
        }
    }
}
#endif

// MARK: Menu commands

extension FocusedValues {
    /// The page on screen, if Web is showing.
    @Entry var browserPage: BrowserPage?
}

/// The page or PDF on screen, for the bars' buttons. They are outside the pane, where a focused value isn't seen.
@Observable @MainActor
final class PageOnScreen {
    var page: BrowserPage?
    var reader: PDFReader?

    /// None if the PDF has no sections to list.
    var contents: ContentsList? { reader.map(\.contents).flatMap { $0.sections.isEmpty ? nil : $0 } }
}

/// Back, forward and reload in the View menu, for the page on screen. Swiping and the page's own menu do the same.
struct WebCommands: Commands {
    @FocusedValue(\.browserPage) private var page

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Button("Back") { page?.goBack() }
                .keyboardShortcut("[")
                .disabled(page?.canGoBackOrDismiss != true)
            Button("Forward") { page?.goForward() }
                .keyboardShortcut("]")
                .disabled(page?.canGoForward != true)
            Button("Reload Page") { page?.reload() }
                .keyboardShortcut("r")
                .disabled(page == nil)
            Divider()
        }
    }
}
