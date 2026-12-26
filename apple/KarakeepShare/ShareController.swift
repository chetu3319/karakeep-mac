import KarakeepKit
import SwiftUI
import UniformTypeIdentifiers

/// The Share button in other apps: the app's own form for a link, in a program of its own that the system starts.
#if os(macOS)
@objc(ShareController) final class ShareController: NSViewController {
    override func loadView() {
        // A key this may not read is a reason to open Karakeep, not for the system to ask for the Mac's password.
        SecKeychainSetUserInteractionAllowed(false)
        view = NSHostingView(rootView: ShareView(context: extensionContext))
    }
}
#else
@objc(ShareController) final class ShareController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareView(context: extensionContext))
        host.sizingOptions = .preferredContentSize
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    /// The sheet is as tall as what is in it, and grows when there is something to say.
    override func preferredContentSizeDidChange(forChildContentContainer container: any UIContentContainer) {
        super.preferredContentSizeDidChange(forChildContentContainer: container)
        preferredContentSize = container.preferredContentSize
    }
}
#endif

private struct ShareView: View {
    let context: NSExtensionContext?
    @State private var found = Found.reading

    private enum Found {
        case reading, link(URL, LinkSaver), message(String)
    }

    private static let arxiv = ArxivService()
    private static let details = LinkDetailsService()

    var body: some View {
        Group {
            switch found {
            case .reading:
                ProgressView().controlSize(.small).padding(Metrics.space8)
            case .link(let url, let saver):
                LinkForm(lists: saver.lists, text: url.absoluteString,
                         paperTitle: { try? await Self.arxiv.paper($0)?.title },
                         add: { url, list throws(AddFailure) in try await saver.add(url, to: list) },
                         close: close)
                    .environment(\.linkDetails, Self.details)
                    .task { await saver.loadLists() }
            case .message(let text):
                ShareMessage(text: text, close: close)
            }
        }
        #if os(iOS)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
        .background(Color.kk.paperRaised)
        .task { found = await find() }
    }

    private func close() { context?.completeRequest(returningItems: nil) }

    private func find() async -> Found {
        guard let url = await SharedItem.link(in: context?.inputItems ?? []) else { return .message("There is no web link here to save.") }
        let store = KeychainCredentialStore.shared()
        for address in store.savedAddresses() {
            guard let key = (try? store.key(for: address)) ?? nil else { continue }
            return .link(url, LinkSaver(client: KarakeepClient(address: address, apiKey: key)))
        }
        return .message("Open Karakeep and sign in, then share this link again.")
    }
}
