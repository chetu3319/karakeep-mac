import KarakeepKit
import SwiftUI
import WebKit

/// A video's picture with a play key on it, which the site's player replaces. The player is not contacted before it is pressed.
struct VideoStage<Poster: View>: View {
    let video: VideoLink
    /// Fills whatever it is given.
    @ViewBuilder let poster: Poster
    @State private var isPlaying = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusMd)
        Color.black
            .aspectRatio(video.isUpright ? 9 / 16 : 16 / 9, contentMode: .fit)
            .overlay {
                if isPlaying {
                    VideoPlayer(video: video) { isPlaying = false }
                } else {
                    Button { isPlaying = true } label: { cover }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Play video")
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color.kk.hairline, lineWidth: 1) }
            // An upright one at full width would be taller than the window.
            .frame(maxWidth: video.isUpright ? 315 : .infinity)
            .frame(maxWidth: .infinity)
    }

    private var cover: some View {
        Color.clear
            .overlay { poster }
            .clipped()
            .overlay {
                Image(systemName: "play.fill")
                    .font(.title)
                    .foregroundStyle(Color.kk.onSignal)
                    .frame(width: 72, height: 48)
                    .background(Color.kk.signal, in: RoundedRectangle(cornerRadius: Metrics.radiusMd))
            }
            .contentShape(Rectangle())
    }
}

/// The site's own player, alone in a page of ours.
@MainActor struct VideoPlayer {
    let video: VideoLink
    let onCrash: () -> Void
    @Environment(\.openURL) private var openURL

    func makeCoordinator() -> Coordinator { Coordinator() }

    private func makeWebView(_ coordinator: Coordinator) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // Leaves nothing behind, and brings no sign-in.
        configuration.websiteDataStore = .nonPersistent()
        // Pressing play in the app is the reader's say-so; the page can't know of it.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.isElementFullscreenEnabled = true
        #if os(macOS)
        let view = PassingWebView(frame: .zero, configuration: configuration)
        #else
        configuration.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        // Scrolls the column it is in.
        view.scrollView.isScrollEnabled = false
        view.isOpaque = false
        #endif
        view.navigationDelegate = coordinator
        view.uiDelegate = coordinator
        view.underPageBackgroundColor = .black
        view.loadHTMLString(Self.page(for: video), baseURL: Self.address)
        return view
    }

    private func update(_ context: Context) {
        context.coordinator.open = { openURL($0) }
        context.coordinator.onCrash = onCrash
    }

    private static func stop(_ view: WKWebView) {
        view.navigationDelegate = nil
        view.uiDelegate = nil
        view.closeAllMediaPresentations {}
        view.pauseAllMediaPlayback {}
        view.loadHTMLString("", baseURL: nil)
    }

    /// YouTube refuses to play (error 153) for a page that doesn't say whose it is. An app says so with its identifier.
    private static let address = URL(string: "https://\((Bundle.main.bundleIdentifier ?? "karakeep").lowercased())")

    private static func page(for video: VideoLink) -> String {
        let source = video.playerURL.absoluteString.replacing("&", with: "&amp;").replacing("\"", with: "&quot;")
        return """
            <!DOCTYPE html><meta charset="utf-8"><meta name="referrer" content="strict-origin-when-cross-origin">
            <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{border:0;width:100%;height:100%}</style>
            <iframe src="\(source)" allow="autoplay; fullscreen; encrypted-media; picture-in-picture" allowfullscreen></iframe>
            """
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var open: (URL) -> Void = { _ in }
        var onCrash: () -> Void = {}

        /// The player stays; anything it links to opens in the browser.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let frame = action.targetFrame else {
                openOutside(action)
                return .cancel
            }
            if !frame.isMainFrame { return .allow }
            // Our own page, whose address is made up.
            if action.navigationType == .other, action.sourceFrame.isMainFrame { return .allow }
            openOutside(action)
            return .cancel
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            openOutside(action)
            return nil
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { onCrash() }

        private func openOutside(_ action: WKNavigationAction) {
            if let url = action.request.url, LinkPolicy.isWeb(url) { open(url) }
        }
    }
}

#if os(macOS)
extension VideoPlayer: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { makeWebView(context.coordinator) }
    func updateNSView(_ view: WKWebView, context: Context) { update(context) }
    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) { stop(view) }
}

/// Scrolls the column it is in. The player itself has nothing to scroll.
private final class PassingWebView: WKWebView {
    override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
}
#else
extension VideoPlayer: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { makeWebView(context.coordinator) }
    func updateUIView(_ view: WKWebView, context: Context) { update(context) }
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) { stop(view) }
}
#endif
