import KarakeepKit
import SwiftUI

struct ReconnectView: View {
    @Environment(Session.self) private var session
    let error: KarakeepError

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space6) {
            SectionHeader(number: 1, kicker: "Offline", title: nil)
            Text(error.message)
                .font(.kk.callout)
                .foregroundStyle(Color.kk.ink)
            HStack(spacing: Metrics.space3) {
                Button("Sign out") { session.signOut() }
                    .buttonStyle(KeyButtonStyle())
                Button("Retry") { Task { await session.retry() } }
                    .buttonStyle(KeyButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(maxWidth: 480, alignment: .leading)
        .padding(Metrics.space8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview("Reconnect, light") {
    ReconnectView(error: .unreachable).environment(PreviewSession.make(error: .unreachable)).frame(width: 640, height: 360)
        .background(Color.kk.paper)
}
#Preview("Reconnect, dark") {
    ReconnectView(error: .unreachable).environment(PreviewSession.make(error: .unreachable)).frame(width: 640, height: 360)
        .background(Color.kk.paper).preferredColorScheme(.dark)
}
