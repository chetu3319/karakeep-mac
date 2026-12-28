import KarakeepKit
import Observation
import SwiftUI
import WebKit

/// How pages are loaded. Tests and previews answer with their own HTML, so they contact no site.
struct WebSource: Sendable {
    var dataStore: @MainActor @Sendable () -> WKWebsiteDataStore
    var load: @MainActor @Sendable (WKWebView, URLRequest) -> WKNavigation?

    /// Sign-ins to sites last between launches.
    static let live = WebSource(dataStore: { .default() }, load: { $0.load($1) })
}

#if DEBUG
extension WebSource {
    /// For the sample library: every address gets the same page, with the words its link's highlight quotes.
    static let sample = WebSource(dataStore: { .nonPersistent() }, load: {
        $0.loadSimulatedRequest($1, responseHTML: """
            <!DOCTYPE html><html style="color-scheme: light dark"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
            <body style="max-width: 36em; margin: auto; padding: 16px; font: -apple-system-body">
            <h1>A page of the sample library</h1>
            <p>A short collection of habits for screens that stay out of the way until you need them.</p>
            \(String(repeating: "<p>Nothing here was fetched from any site. This line is only here to be scrolled past.</p>", count: 40))
            <p>What is worth keeping is often near the end.</p>
            \(String(repeating: "<p>And a little more after it.</p>", count: 20))
            """)
    })
}
#endif

extension EnvironmentValues {
    @Entry var webSource = WebSource.live
}

/// One bookmark's page in a web view, with its highlights marked. Made when Web is first chosen for the bookmark, and closed
/// when another bookmark is.
@Observable @MainActor
final class BrowserPage: NSObject {
    /// What the page reports, for whoever shows it. Boxes are in the web view, from its top left.
    struct Events {
        /// On a mark, or elsewhere.
        var clicked: (HighlightKeeper.Mark.ID?) -> Void = { _ in }
        var pointed: (HighlightKeeper.Mark.ID?) -> Void = { _ in }
        /// Whether there is selected text to act on, and its box if that is in view.
        var selected: (Bool, CGRect?) -> Void = { _, _ in }
        /// Where the followed mark is.
        var laidOut: (PageMarks.Spot?) -> Void = { _ in }
        /// The bookmark's page is going from the screen, for another or for a fresh copy.
        var left: () -> Void = {}
        /// The sought mark is in view, or has not been found.
        var sought: (HighlightKeeper.Mark.ID, _ found: Bool) -> Void = { _, _ in }
    }

    let bookmarkURL: URL
    @ObservationIgnored let webView: MarkedWebView

    private(set) var url: URL?
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var isLoading = false
    private(set) var progress = 0.0
    private(set) var failure: WebFailure?
    /// A page has been on screen, and still is under any failure but a crash.
    private(set) var hasPage = false
    /// The page on screen is the bookmark's own, not one reached from it.
    private(set) var isBookmarkPage = false
    /// Some of the first page can be seen. Before that the web view is only white.
    private(set) var hasPainted = false
    /// Goes up when the reader reloads.
    private(set) var reloads = 0
    @ObservationIgnored var events = Events()

    /// What to mark on the bookmark's page.
    @ObservationIgnored var items: [PageMarks.Item] = [] {
        didSet { if items != oldValue { mark() } }
    }
    /// The mark whose note shows. The page keeps saying where it is.
    @ObservationIgnored var followedID: HighlightKeeper.Mark.ID? {
        didSet {
            guard followedID != oldValue, hasPage else { return }
            run(PageMarks.followBody, ["open": PageMarks.openArgument(followedID)])
        }
    }

    /// A mark to scroll to, now or once it is there.
    @ObservationIgnored var soughtID: HighlightKeeper.Mark.ID? {
        didSet {
            guard soughtID != oldValue, soughtID != nil, hasPage else { return }
            // The reader has followed a link from it.
            if isBookmarkPage { seek() } else { loadBookmark() }
        }
    }

    @ObservationIgnored private let source: WebSource
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    /// The addresses the bookmark's page is known by: the saved one, where it redirects, what the page renames it to.
    @ObservationIgnored private var bookmarkAddresses: Set<PageAddress>
    @ObservationIgnored private var bookmarkLoad: WKNavigation?
    /// Until then, a page that moves by itself is taken to be redirecting.
    @ObservationIgnored private var redirectsUntil = ContinuousClock.now
    @ObservationIgnored private var redirecting = false
    @ObservationIgnored private var historyItem: WKBackForwardListItem?
    @ObservationIgnored private var bookmarkFailed = false

    /// Goes up with every request to the script; answers to earlier ones are dropped.
    @ObservationIgnored private var token = 0

    init(url: URL, source: WebSource) {
        bookmarkURL = url
        self.source = source
        bookmarkAddresses = Set([PageAddress(url)].compactMap { $0 })

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = source.dataStore()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .audio
        configuration.userContentController.addUserScript(PageMarks.script)
        #if os(iOS)
        configuration.allowsInlineMediaPlayback = true
        #endif
        webView = MarkedWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        super.init()

        // The controller keeps its handler alive, so it must not hold this page.
        configuration.userContentController.add(MessageRelay(self), contentWorld: PageMarks.world, name: PageMarks.handlerName)
        webView.navigationDelegate = self
        observe()
    }

    private func observe() {
        func watch<Value>(_ path: KeyPath<WKWebView, Value>, _ change: @escaping @MainActor (BrowserPage) -> Void) {
            observations.append((webView as WKWebView).observe(path) { [weak self] _, _ in
                MainActor.assumeIsolated { if let self { change(self) } }
            })
        }
        watch(\.canGoBack) { $0.canGoBack = $0.webView.canGoBack }
        watch(\.canGoForward) { $0.canGoForward = $0.webView.canGoForward }
        watch(\.isLoading) { $0.isLoading = $0.webView.isLoading }
        watch(\.estimatedProgress) { $0.progress = $0.webView.estimatedProgress }
        watch(\.url) { page in
            page.url = page.webView.url
            page.addressChanged()
        }
    }

    // MARK: What the reader does

    func loadBookmark() {
        failure = nil
        bookmarkLoad = source.load(webView, URLRequest(url: bookmarkURL))
    }

    /// From a link that failed, back is the page it was on.
    func goBack() {
        if canDismissFailure { dismissFailure() } else { failure = nil; webView.goBack() }
    }
    func goForward() { failure = nil; webView.goForward() }

    var canGoBackOrDismiss: Bool { canGoBack || canDismissFailure }

    func reload() {
        if failure != nil { retry() } else if hasPage { webView.reload() } else { loadBookmark() }
    }

    func retry() {
        guard let failed = failure else { return }
        failure = nil
        if failed.reason == .crashed, webView.url != nil {
            webView.reload()
        } else if let url = failed.url, !bookmarkFailed, LinkPolicy.isWeb(url) {
            _ = source.load(webView, URLRequest(url: url))
        } else {
            loadBookmark()
        }
    }

    /// Whether the page from before the failure is still there to go back to.
    var canDismissFailure: Bool { failure != nil && failure?.reason != .crashed && hasPage }
    func dismissFailure() { if canDismissFailure { failure = nil } }

    /// False while Details covers the page: it stays as it was, but silent and as good as in a background tab.
    var isActive = true {
        didSet {
            guard isActive != oldValue else { return }
            if !isActive {
                webView.pauseAllMediaPlayback {}
            }
            webView.setAllMediaPlaybackSuspended(!isActive) {}
        }
    }

    /// Stops everything, so that nothing plays or loads while the web view is being let go.
    func close() {
        token += 1
        events = Events()
        observations = []
        webView.navigationDelegate = nil
        webView.stopLoading()
        webView.closeAllMediaPresentations {}
        webView.pauseAllMediaPlayback {}
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
    }

    private func fail(_ failure: WebFailure, bookmark: Bool) {
        self.failure = failure
        bookmarkFailed = bookmark
    }

    // MARK: Which page is this?

    private var mayRedirect: Bool { isBookmarkPage && ContinuousClock.now < redirectsUntil }

    /// The address can change without a load (`pushState`, a fragment), but also while a load is only pending. Only in
    /// the first case has the history already followed.
    private func addressChanged() {
        let item = webView.backForwardList.currentItem
        guard hasPage, let changed = PageAddress(webView.url), PageAddress(item?.url) == changed else { return }
        // `replaceState` keeps the history item: the same page under another name.
        let renamed = item === historyItem
        historyItem = item
        if isBookmarkPage, renamed || mayRedirect { bookmarkAddresses.insert(changed) }
        let isBookmark = bookmarkAddresses.contains(changed)
        guard isBookmark != isBookmarkPage else { return }
        if isBookmarkPage { leave() }
        isBookmarkPage = isBookmark
        mark()
    }

    // MARK: Marks

    private func mark() {
        token += 1
        guard hasPage else { return }
        guard isBookmarkPage, !items.isEmpty else { return run(PageMarks.clearBody, [:]) }
        // Too early for a new page fails, and is made up for when its script says it is ready.
        run(PageMarks.applyBody, PageMarks.arguments(token: token, items: items, open: followedID))
        seek()
    }

    private func seek() {
        guard let soughtID else { return }
        run(PageMarks.seekBody, ["id": soughtID])
    }

    private func run(_ body: String, _ arguments: [String: Any]) {
        Task { _ = try? await webView.callAsyncJavaScript(body, arguments: arguments, contentWorld: PageMarks.world) }
    }

    /// What is selected on the bookmark's page, which then drops the selection.
    func takeSelection() async -> (quote: Quote, at: Int)? {
        guard hasPage, isBookmarkPage else { return nil }
        return PageMarks.taken(try? await webView.callAsyncJavaScript(PageMarks.takeBody, arguments: [:],
                                                                      contentWorld: PageMarks.world))
    }

    private func leave() {
        events.selected(false, nil)
        events.left()
        events.laidOut(nil)
    }

    func receive(_ message: PageMarks.Message) {
        // The page counts from inside what is kept clear around it.
        let insets = webView.obscuredContentInsets
        switch message {
        case .ready: mark()
        case .touched: redirectsUntil = .now
        case .painted: hasPainted = true
        case .click(let token, let id): if token == self.token { events.clicked(id) }
        case .sought(let id, let found): if id == soughtID { events.sought(id, found) }
        case .pointed(let token, let id): if token == self.token { events.pointed(id) }
        case .layout(let token, let spots):
            guard token == self.token || spots.isEmpty else { return }
            #if os(macOS)
            events.laidOut(spots.first.map { spot in
                PageMarks.Spot(id: spot.id, lines: spot.lines.map { $0.offsetBy(dx: insets.left, dy: insets.top) })
            })
            #else
            events.laidOut(spots.first)
            #endif
        case .selection(let box):
            // A highlight belongs to the bookmark, so other pages offer none.
            guard isBookmarkPage else { return }
            let visible = box?.offsetBy(dx: insets.left, dy: insets.top).intersection(webView.bounds)
            events.selected(true, visible?.isNull == false ? visible : nil)
        case .noSelection: events.selected(false, nil)
        }
    }
}

#if os(macOS)
/// A web view whose right-click menu can be added to.
final class MarkedWebView: WKWebView {
    var addToMenu: (NSMenu) -> Void = { _ in }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        addToMenu(menu)
    }
}
#else
/// A web view whose menu over selected text has the highlight colours in it.
final class MarkedWebView: WKWebView {
    /// Nil where nothing can be highlighted.
    var highlight: ((HighlightColor, _ note: Bool) -> Void)?

    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        // Not for what is being typed in a field of the page.
        guard let highlight, !canPerformAction(#selector(UIResponderStandardEditActions.paste), withSender: nil) else { return }
        HighlightEditMenu.insert(into: builder, highlight: highlight)
    }
}
#endif

extension BrowserPage: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let mainFrame = action.targetFrame?.isMainFrame ?? false
        switch LinkPolicy.decide(action.request.url, newWindow: action.targetFrame == nil, mainFrame: mainFrame) {
        case .block: return .cancel
        case .openHere:
            redirectsUntil = .now
            failure = nil
            _ = source.load(webView, action.request)
            return .cancel
        case .allow:
            if action.shouldPerformDownload {
                fail(WebFailure(.notAPage, url: action.request.url), bookmark: false)
                return .cancel
            }
            if mainFrame {
                if action.navigationType != .other { redirectsUntil = .now }
                redirecting = mayRedirect
                if action.navigationType == .reload { reloads += 1 }
            }
            return .allow
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        let isAttachment = disposition?.lowercased().hasPrefix("attachment") ?? false
        if response.canShowMIMEType, !(response.isForMainFrame && isAttachment) { return .allow }
        if response.isForMainFrame { fail(WebFailure(.notAPage, url: response.response.url), bookmark: false) }
        return .cancel
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        failure = nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        let address = PageAddress(webView.url)
        let landed = navigation != nil && navigation === bookmarkLoad
        if landed { redirectsUntil = .now + .seconds(30) }
        if landed || redirecting, let address { bookmarkAddresses.insert(address) }
        redirecting = false
        leave()
        hasPage = true
        failure = nil
        url = webView.url
        historyItem = webView.backForwardList.currentItem
        isBookmarkPage = address.map(bookmarkAddresses.contains) ?? false
        mark()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hasPainted = true
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        failed(navigation, error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        failed(navigation, error)
    }

    private func failed(_ navigation: WKNavigation?, _ error: any Error) {
        guard let failure = WebFailure(error, url: webView.url) else { return }
        fail(failure, bookmark: navigation != nil && navigation === bookmarkLoad)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        fail(WebFailure(.crashed, url: webView.url), bookmark: false)
    }
}

private final class MessageRelay: NSObject, WKScriptMessageHandler {
    private weak var page: BrowserPage?

    init(_ page: BrowserPage) { self.page = page }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let message = PageMarks.Message(message.body) else { return }
        page?.receive(message)
    }
}
