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

extension EnvironmentValues {
    @Entry var webSource = WebSource.live
}

/// One bookmark's page in a web view, with its highlights marked. Made when the Web tab opens and closed when it goes.
@Observable @MainActor
final class BrowserPage: NSObject {
    enum Highlights: Equatable {
        case loading, loaded([Highlight]), failed
    }

    struct Note: Identifiable, Equatable {
        let id: Highlight.ID
        let text: String
        /// The marked line that was clicked, in the web view.
        let box: CGRect
    }

    let bookmarkURL: URL
    @ObservationIgnored let webView: WKWebView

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
    /// How many highlights are on the page, once it has settled.
    private(set) var found: Int?
    var openNote: Note?

    var highlights = Highlights.loading {
        didSet { if highlights != oldValue { mark() } }
    }

    /// Nil when there is nothing to say: still fetching, on another page, or no page at all.
    var countText: String? {
        guard isBookmarkPage, failure == nil else { return nil }
        return switch highlights {
        case .loading: nil
        case .failed: "Couldn't load highlights"
        case .loaded(let all): HighlightCount.text(total: all.count, found: found)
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
    @ObservationIgnored private var markingFailed = false

    init(url: URL, source: WebSource) {
        bookmarkURL = url
        self.source = source
        bookmarkAddresses = Set([PageAddress(url)].compactMap { $0 })

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = source.dataStore()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.mediaTypesRequiringUserActionForPlayback = .audio
        configuration.userContentController.addUserScript(PageMarks.script)
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        super.init()

        // The controller keeps its handler alive, so it must not hold this page.
        configuration.userContentController.add(MessageRelay(self), contentWorld: PageMarks.world, name: PageMarks.handlerName)
        webView.navigationDelegate = self
        observe()
    }

    private func observe() {
        func watch<Value>(_ path: KeyPath<WKWebView, Value>, _ change: @escaping @MainActor (BrowserPage) -> Void) {
            observations.append(webView.observe(path) { [weak self] _, _ in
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
    func stop() { webView.stopLoading() }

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

    /// Stops everything, so that nothing plays or loads while the web view is being let go.
    func close() {
        token += 1
        openNote = nil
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
        openNote = nil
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
        isBookmarkPage = isBookmark
        mark()
    }

    // MARK: Marks

    private func mark() {
        token += 1
        found = nil
        openNote = nil
        markingFailed = false
        guard hasPage else { return }
        let token = token
        guard isBookmarkPage, case .loaded(let all) = highlights, !all.isEmpty else {
            Task { _ = try? await webView.callAsyncJavaScript(PageMarks.clearBody, arguments: [:], contentWorld: PageMarks.world) }
            return
        }
        Task {
            do {
                _ = try await webView.callAsyncJavaScript(
                    PageMarks.applyBody, arguments: PageMarks.arguments(token: token, highlights: all),
                    contentWorld: PageMarks.world)
            } catch {
                guard token == self.token else { return }
                // Too early (the script says when it is ready), or this is no HTML page.
                markingFailed = true
                if !webView.isLoading { found = 0 }
            }
        }
    }

    func receive(_ message: PageMarks.Message) {
        switch message {
        case .ready: mark()
        case .touched: redirectsUntil = .now
        case .scrolled: openNote = nil
        case .status(let token, let count, let settled):
            guard token == self.token, settled, case .loaded(let all) = highlights else { return }
            found = min(count, all.count)
        case .note(let token, let id, let box):
            guard token == self.token, case .loaded(let all) = highlights,
                  let text = all.first(where: { $0.id == id }).flatMap(PageMarks.note) else { return }
            let visible = box.intersection(webView.bounds)
            guard !visible.isNull else { return }
            openNote = Note(id: id, text: text, box: visible)
        }
    }
}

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
        hasPage = true
        failure = nil
        url = webView.url
        historyItem = webView.backForwardList.currentItem
        isBookmarkPage = address.map(bookmarkAddresses.contains) ?? false
        mark()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if markingFailed { found = 0 }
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
