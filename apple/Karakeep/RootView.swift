import KarakeepKit
import SwiftUI

struct RootView: View {
    @Environment(Session.self) private var session
    /// True once the sign-in form has been on screen, so a `.signingIn` that follows keeps the form
    /// instead of showing the launch-time restore spinner.
    @State private var formWasShown = false

    var body: some View {
        ZStack {
            Color.kk.paper.ignoresSafeArea()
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
    }
}

/// Owns the `Library` for one signed-in stretch. It is dropped whenever the state leaves `.signedIn`
/// (sign-out, re-sign-in), so no bookmarks outlive their account.
private struct SignedInLibrary: View {
    let client: (any KarakeepAPI)?
    @State private var library: Library?

    var body: some View {
        Group {
            if let library {
                LibraryView(library: library)
                    .task { await library.load() }
            }
        }
        .onAppear {
            if library == nil, let client { library = Library(client: client) }
        }
    }
}
