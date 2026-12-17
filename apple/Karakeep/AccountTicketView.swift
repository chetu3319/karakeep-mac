import KarakeepKit
import SwiftUI

struct AccountTicketView: View {
    @Environment(Session.self) private var session
    let user: User

    private static let stubWidth: CGFloat = 108
    private var serial: String { String(user.id.prefix(4)).uppercased() }
    private var today: String { Date.now.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits)) }

    var body: some View {
        VStack(spacing: Metrics.space6) {
            VStack(alignment: .leading, spacing: Metrics.space2) {
                Label("Account", systemImage: "person.crop.square")
                    .font(.kk.kicker)
                    .textCase(.uppercase)
                    .tracking(0.88)
                    .foregroundStyle(Color.kk.inkMuted)
                ticket
            }
            .frame(width: 520)
            Button("Sign out") { session.signOut() }
        }
        .padding(Metrics.space8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var ticket: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(user.displayName)
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                        .foregroundStyle(Color.kk.ink)
                    if let email = user.email, !email.isEmpty, email != user.displayName {
                        Text(email)
                            .font(.kk.kicker)
                            .textCase(.uppercase)
                            .tracking(0.88)
                            .foregroundStyle(Color.kk.inkMuted)
                    }
                }
                .padding(.horizontal, Metrics.space4)
                .padding(.top, Metrics.space4)
                .padding(.bottom, Metrics.space3)
                VStack(spacing: 0) {
                    DottedRule(.sub)
                    field("Server", session.savedAddress ?? "")
                    DottedRule(.sub)
                    field("Signed in", today)
                }
                .padding(.horizontal, Metrics.space4)
                .padding(.bottom, Metrics.space2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            stub.frame(width: Self.stubWidth)
        }
        .background {
            let shape = TicketShape(stubWidth: Self.stubWidth)
            ZStack {
                shape.fill(Color.kk.keyEdge).offset(y: 2)
                shape.fill(Color.kk.paper)
                shape.fill(Color.kk.signalSoft)
                    .mask(alignment: .trailing) { Rectangle().frame(width: Self.stubWidth) }
                shape.inset(by: 0.5).stroke(Color.kk.hairline)
                GeometryReader { geo in
                    shape.perforation(in: CGRect(origin: .zero, size: geo.size))
                        .stroke(Color.kk.inkMuted, style: Dots.sub.style)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func field(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Metrics.space2) {
            Text(key)
                .font(.kk.kicker)
                .textCase(.uppercase)
                .tracking(0.88)
                .foregroundStyle(Color.kk.inkMuted)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .font(.callout)
                .foregroundStyle(Color.kk.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 32)
    }

    private var stub: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("No.")
                .font(.kk.numeral)
                .foregroundStyle(Color.kk.inkMuted)
            Text(serial)
                .font(.kk.numeral)
                .fontWeight(.semibold)
                .foregroundStyle(Color.kk.ink)
            Spacer(minLength: 0)
            Text("Karakeep")
                .font(.caption)
                .foregroundStyle(Color.kk.ink)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, Metrics.space3)
        .padding(.vertical, Metrics.space4)
    }
}

#Preview("Account ticket, light") {
    AccountTicketView(user: PreviewSession.user)
        .environment(PreviewSession.make(signedIn: true)).frame(width: 640, height: 420).background(Color.kk.paper)
}
#Preview("Account ticket, dark") {
    AccountTicketView(user: PreviewSession.user)
        .environment(PreviewSession.make(signedIn: true)).frame(width: 640, height: 420).background(Color.kk.paper)
        .preferredColorScheme(.dark)
}
