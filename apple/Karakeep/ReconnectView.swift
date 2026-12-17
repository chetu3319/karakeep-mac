import KarakeepKit
import SwiftUI

struct ReconnectView: View {
    @Environment(Session.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space6) {
            SectionHeader(number: 1, kicker: "Offline", title: nil)
            Text(KarakeepError.unreachable.message)
                .font(.kk.callout)
                .foregroundStyle(Color.kk.ink)
            HStack(spacing: Metrics.space3) {
                Button("Retry") { Task { await session.retry() } }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.kk.signal)
                    .keyboardShortcut(.defaultAction)
                Button("Sign out") { session.signOut() }
            }
        }
        .frame(maxWidth: 480, alignment: .leading)
        .padding(Metrics.space8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview("Reconnect, light") {
    ReconnectView().environment(PreviewSession.make(error: .unreachable)).frame(width: 640, height: 360)
        .background(Color.kk.paper)
}
#Preview("Reconnect, dark") {
    ReconnectView().environment(PreviewSession.make(error: .unreachable)).frame(width: 640, height: 360)
        .background(Color.kk.paper).preferredColorScheme(.dark)
}
