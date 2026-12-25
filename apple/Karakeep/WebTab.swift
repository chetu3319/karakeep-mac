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
    let isActive: Bool
    @Environment(\.webSource) private var source
    @State private var page: BrowserPage?

    var body: some View {
        // Nil until there is a page to mark.
        let visit = page?.reloads
        ZStack {
            Color.clear
            if let page { WebSurface(page: page) }
        }
        .opacity(isActive ? 1 : 0)
        .allowsHitTesting(isActive)
        .accessibilityHidden(!isActive)
        .focusedSceneValue(\.browserPage, isActive ? page : nil)
        .onAppear {
            guard page == nil else { return }
            let page = BrowserPage(url: link.url, source: source)
            page.isActive = isActive
            self.page = page
            page.loadBookmark()
        }
        .onChange(of: isActive) { page?.isActive = $1 }
        .onDisappear {
            page?.close()
            page = nil
        }
        // Again when the reader reloads: they may have been out of reach, or changed.
        .task(id: visit) {
            // Without them the page is only unmarked.
            guard visit != nil, let page, let highlights = try? await library.highlights(forBookmark: link.bookmarkID),
                  !Task.isCancelled else { return }
            page.highlights = highlights
        }
    }
}

/// The page, its progress line, an open note, and what went wrong if it did.
private struct WebSurface: View {
    @Bindable var page: BrowserPage
    @Environment(\.openURL) private var openURL

    var body: some View {
        GeometryReader { pane in
            WebViewHost(page: page, topInset: pane.safeAreaInsets.top, isActive: page.isActive, hasPainted: page.hasPainted)
                .popover(item: $page.openNote, attachmentAnchor: .rect(.rect(page.openNote?.box ?? .zero)),
                         arrowEdge: .bottom) { NoteText(text: $0.text) }
                // Under the window's toolbar, as in Safari: the page has the pane to itself.
                .ignoresSafeArea()
        }
        .overlay { if let failure = page.failure { problem(failure) } }
        .overlay(alignment: .top) { if page.isLoading { ProgressLine(value: page.progress) } }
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
    let page: BrowserPage
    /// How much of the top lies under the window's toolbar. The page starts below it and scrolls beneath it.
    let topInset: CGFloat
    let isActive: Bool
    let hasPainted: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        page.webView.frame = view.bounds
        page.webView.autoresizingMask = [.width, .height]
        // The pane shows through until there is something to see, rather than white.
        page.webView.alphaValue = 0
        view.addSubview(page.webView)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        let webView = page.webView
        if webView.obscuredContentInsets.top != topInset {
            webView.obscuredContentInsets = NSEdgeInsets(top: topInset, left: 0, bottom: 0, right: 0)
        }
        // A hidden web view is treated like a background tab.
        webView.isHidden = !isActive
        webView.alphaValue = hasPainted ? 1 : 0
    }
}

// MARK: Menu commands

extension FocusedValues {
    /// The page on screen, if Web is showing.
    @Entry var browserPage: BrowserPage?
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
