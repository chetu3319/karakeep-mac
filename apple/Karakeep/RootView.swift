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
            case .signedIn(let user):
                AccountTicketView(user: user)
                    .onAppear { formWasShown = false }
            case .failed(.unreachable) where session.hasSavedKey:
                ReconnectView()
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
