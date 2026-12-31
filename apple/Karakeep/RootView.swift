import KarakeepKit
import SwiftUI

struct RootView: View {
    @Environment(Session.self) private var session
    @Environment(\.thumbnailFolder) private var thumbnailFolder
    /// True once the sign-in form has been on screen, so a `.signingIn` that follows keeps the form
    /// instead of showing the launch-time restore spinner.
    @State private var formWasShown = false
    @State private var windowSize = CGSize.zero
    #if os(iOS)
    @State private var statusBar: CGFloat = 0
    #endif

    var body: some View {
        ZStack {
            Ground().ignoresSafeArea()
            switch session.state {
            case .signedIn:
                SignedInLibrary(client: session.client)
                    .onAppear { formWasShown = false }
            case .failed(let error) where session.hasSavedKey && error != .unauthorized && error != .storage:
                ReconnectView(error: error)
                    .onAppear { formWasShown = false }
            case .signingIn where !formWasShown:
                ProgressView().controlSize(.small)
            case .signedOut, .signingIn, .failed:
                SignInView()
                    .onAppear { formWasShown = true }
            }
        }
        .environment(\.windowSize, windowSize)
        .onGeometryChange(for: CGSize.self) { shown in
            let edges = shown.safeAreaInsets
            return CGSize(width: shown.size.width + edges.leading + edges.trailing, height: shown.size.height + edges.top + edges.bottom)
        } action: { windowSize = $0 }
        #if os(iOS)
        .environment(\.panelTop, statusBar)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { statusBar = $0 }
        #endif
        // No pictures or PDFs outlive their account either, nor lines written on its papers.
        .onChange(of: session.state) {
            guard $1 == .signedOut else { return }
            Thumbnails.empty(thumbnailFolder)
            Task {
                await KarakeepApp.pdfs.empty()
                await Explaining.lines.empty()
            }
        }
    }
}

/// Owns the `Library` for one signed-in stretch. It is dropped whenever the state leaves `.signedIn`
/// (sign-out, re-sign-in), so no bookmarks outlive their account.
struct SignedInLibrary: View {
    @State private var library: Library?

    init(client: (any KarakeepAPI)?) {
        _library = State(initialValue: client.map { Library(client: $0, arxiv: KarakeepApp.arxiv, record: PaperRecord(defaults: .standard)) })
    }

    var body: some View {
        if let library {
            LibraryView(library: library)
                .task(id: library.selection) { await library.load() }
                .task { for await _ in SavedElsewhere.times() { await library.loadSavedElsewhere() } }
        } else {
            Text("Not signed in.")
                .font(.kk.body)
                .foregroundStyle(Color.kk.inkMuted)
        }
    }
}
