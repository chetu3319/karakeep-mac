import KarakeepKit
import SwiftUI

/// What the Share button shows when there is nothing it can save.
struct ShareMessage: View {
    let text: String
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space6) {
            SourceHeading(icon: nil, symbol: "link", name: "Karakeep", facts: "Not saved")
            Text(text)
                .font(.kk.body)
                .foregroundStyle(Color.kk.ink)
                .fixedSize(horizontal: false, vertical: true)
            Button("Close", action: close)
                .buttonStyle(KeyButtonStyle(prominent: true))
                .keyboardShortcut(.cancelAction)
        }
        .padding(Metrics.space8)
        .frame(maxWidth: 420, alignment: .leading)
    }
}

/// What another app shared.
enum SharedItem {
    /// The first web link among the items.
    @MainActor static func link(in items: [Any]) async -> URL? {
        for case let item as NSExtensionItem in items {
            for provider in item.attachments ?? [] where provider.canLoadObject(ofClass: URL.self) {
                let url: URL? = await withCheckedContinuation { answer in
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in answer.resume(returning: url) }
                }
                // A saved file is shared by its address too.
                if let url, LinkPolicy.isWeb(url) { return url }
            }
        }
        return nil
    }
}
