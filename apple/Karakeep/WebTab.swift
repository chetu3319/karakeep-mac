import KarakeepKit
import SwiftUI
import WebKit

/// The live page of a link bookmark. The site is contacted when this appears, and the page is closed when it goes.
struct WebTab: View {
    let bookmarkID: Bookmark.ID
    let url: URL
    let library: Library
    @Environment(\.webSource) private var source
    @State private var page: BrowserPage?
    @State private var highlightLoads = 0

    var body: some View {
        VStack(spacing: 0) {
            if let page {
                WebBar(page: page, reload: reload)
                WebSurface(page: page)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            guard page == nil else { return }
            let page = BrowserPage(url: url, source: source)
            self.page = page
            page.loadBookmark()
        }
        .onDisappear {
            page?.close()
            page = nil
        }
        .task(id: highlightLoads) { await loadHighlights() }
    }

    private func reload() {
        page?.reload()
        highlightLoads += 1
    }

    private func loadHighlights() async {
        let result: BrowserPage.Highlights
        do {
            result = .loaded(try await library.highlights(forBookmark: bookmarkID))
        } catch {
            result = .failed
        }
        // A cancelled call also throws; it says nothing about the highlights.
        guard !Task.isCancelled, let page else { return }
        // Those already here are better than none.
        if result == .failed, case .loaded = page.highlights { return }
        page.highlights = result
    }
}

/// Back, forward, reload or stop, the site, the highlight count and Safari.
private struct WebBar: View {
    let page: BrowserPage
    let reload: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(short: false)
            row(short: true)
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, Metrics.space4)
        .padding(.bottom, Metrics.space2)
    }

    private func row(short: Bool) -> some View {
        HStack(spacing: Metrics.space3) {
            Group {
                Button("Back", systemImage: "chevron.backward") { page.goBack() }
                    .disabled(!page.canGoBack && !page.canDismissFailure)
                    .keyboardShortcut("[")
                Button("Forward", systemImage: "chevron.forward") { page.goForward() }
                    .disabled(!page.canGoForward)
                    .keyboardShortcut("]")
                if page.isLoading {
                    Button("Stop", systemImage: "xmark") { page.stop() }
                        .keyboardShortcut(".")
                } else {
                    Button("Reload", systemImage: "arrow.clockwise", action: reload)
                        .keyboardShortcut("r")
                }
            }
            .labelStyle(.iconOnly)
            .frame(width: 16)
            Text(shownURL.host() ?? "")
                .font(.kk.callout)
                .foregroundStyle(Color.kk.ink)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(shownURL.absoluteString)
            Spacer(minLength: 0)
            if let count = page.countText {
                Text(count)
                    .font(.kk.callout)
                    .monospacedDigit()
                    .foregroundStyle(Color.kk.inkMuted)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            if short {
                safari.labelStyle(.iconOnly)
            } else {
                safari
            }
        }
    }

    private var safari: some View {
        Button("Open in Safari", systemImage: "safari") { openInSafari(shownURL, otherwise: openURL) }
            .fixedSize()
    }

    private var shownURL: URL { page.shownURL }
}

extension BrowserPage {
    /// What failed to load, or the page on screen, or the bookmark.
    var shownURL: URL {
        [failure?.url, url, bookmarkURL].compactMap { $0 }.first(where: LinkPolicy.isWeb) ?? bookmarkURL
    }
}

/// Safari itself, as the button says, even if another browser is the default.
@MainActor private func openInSafari(_ url: URL, otherwise openURL: OpenURLAction) {
    guard let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") else {
        openURL(url)
        return
    }
    NSWorkspace.shared.open([url], withApplicationAt: safari, configuration: NSWorkspace.OpenConfiguration())
}

/// The page, its progress line, an open note, and what went wrong if it did.
private struct WebSurface: View {
    @Bindable var page: BrowserPage
    @Environment(\.openURL) private var openURL

    var body: some View {
        WebViewHost(webView: page.webView)
            .popover(item: $page.openNote, attachmentAnchor: .rect(.rect(page.openNote?.box ?? .zero)), arrowEdge: .bottom) {
                NoteText(text: $0.text)
            }
            .overlay { if let failure = page.failure { problem(failure) } }
            .overlay(alignment: .top) {
                if page.isLoading {
                    ProgressLine(value: page.progress)
                }
            }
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
            HStack(spacing: Metrics.space2) {
                if page.canDismissFailure {
                    Button("Back to page") { page.dismissFailure() }
                }
                if failure.reason == .notAPage {
                    Button("Open in Safari") { openInSafari(page.shownURL, otherwise: openURL) }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Try again") { page.retry() }
                        .buttonStyle(.borderedProminent)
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

/// A highlight's note as plain text.
struct NoteText: View {
    let text: String

    var body: some View {
        let note = Text(verbatim: text)
            .font(.kk.reading)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Metrics.space4)
        Group {
            if text.count > 600 || text.count(where: \.isNewline) > 12 {
                ScrollView { note }.frame(height: 320)
            } else {
                note.fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: 300)
    }
}

private struct WebViewHost: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
