import KarakeepKit
import SwiftUI

/// Why a list, or its next page, did not come.
struct ListFailure: View {
    let error: KarakeepError
    let retry: () -> Void

    var body: some View {
        VStack(spacing: Metrics.space3) {
            Text(error.message)
                .font(.kk.body)
                .foregroundStyle(Color.kk.inkMuted)
                .multilineTextAlignment(.center)
            Button("Retry", action: retry)
                .buttonStyle(KeyButtonStyle())
        }
        .padding(Metrics.space4)
    }
}

/// In place of a list with nothing in it.
struct ListMessage: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.kk.body)
            .foregroundStyle(Color.kk.inkMuted)
            .multilineTextAlignment(.center)
            .padding(Metrics.space4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Below the last row, while there are more to come.
struct ListEnd: View {
    let more: Library.More
    let what: String
    let retry: () -> Void

    var body: some View {
        Group {
            if case .failed(let error) = more {
                ListFailure(error: error, retry: retry)
            } else {
                ProgressView().controlSize(.small)
                    .accessibilityLabel("Loading more \(what)")
                    .padding(.vertical, Metrics.space3)
            }
        }
        .frame(maxWidth: .infinity)
        .listRowInsets(BookmarkListView.rowInsets)
        .listRowSeparator(.hidden)
        #if os(iOS)
        .listRowBackground(Color.clear)
        #endif
        .selectionDisabled()
    }
}

/// Asks for the next page a screen and a half ahead, so that the rows are there before the end is reached.
struct LoadsNearEnd: ViewModifier {
    let isReady: Bool
    let count: Int
    let load: () async -> Void
    @State private var isNearEnd = false

    private struct NextPage: Equatable {
        let isWanted: Bool
        let after: Int
    }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) {
                $0.visibleRect.maxY > $0.contentSize.height - 1.5 * $0.containerSize.height
            } action: { isNearEnd = $1 }
            // Again after each page and each reload, as the end can still be in sight.
            .onChange(of: NextPage(isWanted: isNearEnd && isReady, after: count), initial: true) {
                guard $1.isWanted else { return }
                Task {
                    // A list that has just appeared has no height for a moment.
                    try? await Task.sleep(for: .milliseconds(100))
                    if isNearEnd { await load() }
                }
            }
    }
}
