import Foundation
import KarakeepKit
import Testing
import WebKit
@testable import Karakeep

private let port = ProcessInfo.processInfo.environment["WEB_TAB_SITE_PORT"]

/// Real loads from `scripts/web-tab-site.py` on this Mac. Skipped unless it is running; see `apple/README.md`.
@MainActor @Suite(.enabled(if: port != nil)) struct LiveSiteTests {
    private func open(_ path: String, store: WKWebsiteDataStore = .nonPersistent()) -> BrowserPage {
        let source = WebSource(dataStore: { store }, load: WebSource.live.load)
        let page = BrowserPage(url: URL(string: "http://127.0.0.1:\(port!)\(path)")!, source: source)
        page.highlights = .loaded([Highlight(id: "h", bookmarkId: "b", startOffset: 0, endOffset: 10, text: "Some words")])
        page.loadBookmark()
        return page
    }

    private func run(_ script: String, in page: BrowserPage) async throws -> Any? {
        try await page.webView.callAsyncJavaScript(script, arguments: [:], contentWorld: .page)
    }

    @Test(arguments: ["/article", "/moved", "/scripted", "/refresh"])
    func redirectsStillShowTheBookmark(path: String) async throws {
        let page = open(path)
        try await wait("mark at \(path)") { page.url?.path() == "/article" && page.isBookmarkPage && page.found == 1 }
        // A link from there is another page, and back is the bookmark again.
        _ = try await run("document.getElementById('link').click()", in: page)
        try await wait("other") { page.url?.path() == "/other" && !page.isLoading }
        #expect(!page.isBookmarkPage && page.countText == nil)
        page.goBack()
        try await wait("back") { page.url?.path() == "/article" && page.isBookmarkPage && page.found == 1 }
        page.reload()
        try await wait("reload") { !page.isLoading && page.isBookmarkPage && page.found == 1 }
        #expect(page.failure == nil)
    }

    @Test func downloadsAreExplained() async throws {
        let page = open("/file")
        try await wait("failure") { page.failure != nil }
        try await Task.sleep(for: .milliseconds(200))
        #expect(page.failure?.reason == .notAPage && !page.canDismissFailure)
        // In a frame it is the frame's affair.
        let framed = open("/frame")
        try await wait("mark") { framed.found == 1 && !framed.isLoading }
        #expect(framed.failure == nil)
    }

    /// Plain http gets as far as looking for the host, rather than being refused outright.
    @Test func plainHTTPIsAllowedInThePage() async throws {
        let page = BrowserPage(url: URL(string: "http://web-tab.invalid/")!,
                               source: WebSource(dataStore: { .nonPersistent() }, load: WebSource.live.load))
        page.loadBookmark()
        try await wait("failure") { page.failure != nil }
        #expect(page.failure?.reason == .hostNotFound || page.failure?.reason == .offline)
    }

    @Test func aSitesOwnErrorPageShows() async throws {
        let page = open("/missing")
        try await wait("settle") { page.found != nil }
        #expect(page.failure == nil && page.countText == "0 of 1 found")
    }

    @Test func signInsAreShared() async throws {
        let store = WKWebsiteDataStore(forIdentifier: UUID())
        let first = open("/sign-in", store: store)
        try await wait("sign-in") { first.hasPage && !first.isLoading }
        first.close()
        let second = open("/who", store: store)
        try await wait("load") { second.hasPage && !second.isLoading }
        #expect(try await run("return document.body.textContent", in: second) as? String == "signed in")
        #expect(WebSource.live.dataStore().isPersistent)
    }

    @Test func aRealCrashIsShownAndRecovers() async throws {
        let page = open("/article")
        try await wait("mark") { page.found == 1 }
        let process = try #require(page.webView.value(forKey: "_webProcessIdentifier") as? Int)
        let killer = open("/kill?pid=\(process)")
        try await wait("crash") { page.failure?.reason == .crashed }
        killer.close()
        page.retry()
        try await wait("recovery") { page.failure == nil && page.found == 1 }
    }
}
