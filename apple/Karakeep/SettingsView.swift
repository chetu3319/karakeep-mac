import KarakeepKit
import SwiftUI

struct SettingsView: View {
    @Environment(Session.self) private var session
    var done: (() -> Void)?

    var body: some View {
        Group {
            if case .signedIn(let user) = session.state {
                AccountCardView(user: user, done: done)
            } else {
                Text("Not signed in.")
                    .font(.kk.body)
                    .foregroundStyle(Color.kk.inkMuted)
            }
        }
        #if os(macOS)
        .frame(width: 600, height: 420)
        #endif
        .background(Color.kk.paper)
    }
}
