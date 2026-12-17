import KarakeepKit
import SwiftUI

struct SignInView: View {
    @Environment(Session.self) private var session
    @State private var address = ""
    @State private var apiKey = ""

    private var isSigningIn: Bool { session.state == .signingIn }
    private var parsedAddress: ServerAddress? { try? ServerAddress.parse(address) }
    private var canSubmit: Bool {
        !address.trimmingCharacters(in: .whitespaces).isEmpty && !apiKey.isEmpty && !isSigningIn
    }
    private var error: KarakeepError? {
        if case .failed(let error) = session.state { error } else { nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space6) {
            SectionHeader(number: 1, kicker: "Sign in", title: "Karakeep")
            Text("Read it, mark it, keep it.")
                .font(.kk.callout)
                .foregroundStyle(Color.kk.inkMuted)

            Grid(alignment: .leading, horizontalSpacing: Metrics.space4, verticalSpacing: Metrics.space3) {
                GridRow {
                    label("Server")
                    TextField("Server", text: $address, prompt: Text("https://karakeep.example.com"))
                        .labelsHidden()
                        .textContentType(.URL)
                        .autocorrectionDisabled()
                }
                GridRow {
                    label("API key")
                    SecureField("API key", text: $apiKey)
                        .labelsHidden()
                }
                if let parsedAddress {
                    GridRow {
                        Color.clear.frame(width: 0, height: 0)
                        Link("Where do I find this?", destination: parsedAddress.url.appending(path: "settings/api-keys"))
                            .font(.kk.caption)
                            .help("In the Karakeep web app: Settings → API keys")
                    }
                }
            }
            .textFieldStyle(.roundedBorder)
            .disabled(isSigningIn)

            if let error {
                HStack(alignment: .firstTextBaseline, spacing: Metrics.space2) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(error.message)
                        .foregroundStyle(Color.kk.ink)
                }
                .font(.kk.callout)
                .accessibilityElement(children: .combine)
            }

            HStack {
                Spacer()
                Button {
                    Task { await session.signIn(address: address, apiKey: apiKey) }
                } label: {
                    if isSigningIn {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Sign in")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.kk.signal)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSubmit)
            }
        }
        .frame(maxWidth: 480)
        .padding(Metrics.space8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if address.isEmpty, let saved = session.savedAddress { address = saved }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.kk.kicker)
            .textCase(.uppercase)
            .tracking(0.88)
            .foregroundStyle(Color.kk.inkMuted)
            .gridColumnAlignment(.leading)
    }
}

#Preview("Sign in, light") {
    SignInView().environment(PreviewSession.make()).frame(width: 640, height: 460).background(Color.kk.paper)
}
#Preview("Sign in, dark") {
    SignInView().environment(PreviewSession.make()).frame(width: 640, height: 460).background(Color.kk.paper)
        .preferredColorScheme(.dark)
}
#Preview("Sign in, error") {
    SignInView().environment(PreviewSession.make(error: .unauthorized)).frame(width: 640, height: 460)
        .background(Color.kk.paper)
}
