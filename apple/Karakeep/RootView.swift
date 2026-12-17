import KarakeepKit
import SwiftUI

struct RootView: View {
    @Environment(Session.self) private var session

    var body: some View {
        ZStack {
            Color.kk.paper.ignoresSafeArea()
            switch session.state {
            case .signedOut:
                Text("Signed out")
            case .signingIn:
                Text("Signing in")
            case .signedIn(let user):
                Text("Signed in as \(user.displayName)")
            case .failed:
                Text("Could not connect")
            }
        }
    }
}
