import KarakeepKit
import SwiftUI

/// The signed-in account as an index card: serif head over a pink rule, then ruled lines.
struct AccountCardView: View {
    @Environment(Session.self) private var session
    let user: User

    private static let lineHeight: CGFloat = 24
    private var today: String { Date.now.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits)) }
    private var email: String? {
        guard let email = user.email, !email.isEmpty, email != user.displayName else { return nil }
        return email
    }

    var body: some View {
        VStack(spacing: Metrics.space6) {
            VStack(alignment: .leading, spacing: Metrics.space2) {
                Label("Account", systemImage: "person.crop.square")
                    .font(.kk.kicker)
                    .textCase(.uppercase)
                    .tracking(0.88)
                    .foregroundStyle(Color.kk.inkMuted)
                card
            }
            .frame(width: 520)
            Button("Sign out") { session.signOut() }
        }
        .padding(Metrics.space8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(user.displayName)
                .font(.system(size: 20, weight: .semibold, design: .serif))
                .foregroundStyle(Color.kk.ink)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.bottom, Metrics.space1)
                .overlay(alignment: .bottom) { Color.kk.pink.frame(height: 2) }
            if let email {
                line {
                    Text(email)
                        .font(.kk.kicker)
                        .textCase(.uppercase)
                        .tracking(0.88)
                        .foregroundStyle(Color.kk.inkMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            field("Server", session.savedAddress ?? "")
            field("Signed in", today)
            line { Color.clear }
        }
        .padding(.top, Metrics.space3)
        .padding(.horizontal, Metrics.space4)
        .padding(.bottom, Metrics.space4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            let shape = RoundedRectangle(cornerRadius: Metrics.radiusMd)
            ZStack {
                shape.fill(Color.kk.keyEdge).offset(y: 2)
                shape.fill(Color.kk.paper)
                shape.inset(by: 0.5).stroke(Color.kk.hairline, lineWidth: 1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// One 24 pt line with a 1 pt rule along its bottom edge.
    private func line<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.bottom, 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: Self.lineHeight, alignment: .bottomLeading)
            .overlay(alignment: .bottom) { Color.kk.cardRule.frame(height: 1) }
    }

    private func field(_ key: String, _ value: String) -> some View {
        line {
            HStack(alignment: .firstTextBaseline, spacing: Metrics.space2) {
                Text(key)
                    .font(.kk.kicker)
                    .textCase(.uppercase)
                    .tracking(0.88)
                    .foregroundStyle(Color.kk.inkMuted)
                    .frame(width: 84, alignment: .leading)
                Text(value)
                    .font(.kk.body)
                    .foregroundStyle(Color.kk.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
        }
    }
}

#Preview("Account card, light") {
    AccountCardView(user: PreviewSession.user)
        .environment(PreviewSession.make(signedIn: true)).frame(width: 640, height: 420).background(Color.kk.paper)
}
#Preview("Account card, dark") {
    AccountCardView(user: PreviewSession.user)
        .environment(PreviewSession.make(signedIn: true)).frame(width: 640, height: 420).background(Color.kk.paper)
        .preferredColorScheme(.dark)
}
