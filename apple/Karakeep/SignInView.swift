import KarakeepKit
import SwiftUI

struct SignInView: View {
    @Environment(Session.self) private var session
    @State private var address = ""
    @State private var email = ""
    @State private var password = ""
    @State private var apiKey = ""
    @State private var usesKey = false
    /// Set at once, so that Return and the key together sign in only once.
    @State private var isSubmitting = false
    /// Off once the other way in is chosen, as what went wrong was about the last one.
    @State private var showsError = true
    @FocusState private var focus: Field?

    private enum Field { case email, password, apiKey }

    private var isSigningIn: Bool { isSubmitting || session.state == .signingIn }
    private var parsedAddress: ServerAddress? { try? ServerAddress.parse(address) }
    private var canSubmit: Bool {
        !address.trimmingCharacters(in: .whitespaces).isEmpty && !isSigningIn
            && (usesKey ? !apiKey.isEmpty : !trimmedEmail.isEmpty && !password.isEmpty)
    }
    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var message: String? {
        guard showsError, case .failed(let error) = session.state else { return nil }
        // Here it is the saved sign-in that was refused, and the person may never have seen its key.
        return error == .unauthorized && !usesKey ? "Your sign-in has ended. Sign in again." : error.message
    }

    var body: some View {
        #if os(macOS)
        form
        #else
        // Centred until the keyboard leaves too little room, then scrolled.
        ScrollView { form }
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
        #endif
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: Metrics.space6) {
            SectionHeader(number: 1, kicker: "Sign in", title: "Karakeep")
            Text("Read it, mark it, keep it.")
                .font(.kk.callout)
                .foregroundStyle(Color.kk.inkMuted)

            Grid(alignment: .leading, horizontalSpacing: Metrics.space4, verticalSpacing: Metrics.space3) {
                GridRow {
                    label("Server")
                    TextField("Server", text: $address, prompt: Text(verbatim: "https://karakeep.example.com"))
                        .labelsHidden()
                        .textContentType(.URL)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                }
                if usesKey {
                    GridRow {
                        label("API key")
                        SecureField("API key", text: $apiKey)
                            .labelsHidden()
                            .focused($focus, equals: .apiKey)
                    }
                } else {
                    GridRow {
                        label("Email")
                        TextField("Email", text: $email)
                            .labelsHidden()
                            .textContentType(.username)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .email)
                            #if os(iOS)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            #endif
                    }
                    GridRow {
                        label("Password")
                        SecureField("Password", text: $password)
                            .labelsHidden()
                            .textContentType(.password)
                            .focused($focus, equals: .password)
                    }
                }
                if usesKey, let parsedAddress {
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
            .onSubmit(next)

            if let message {
                HStack(alignment: .firstTextBaseline, spacing: Metrics.space2) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(message)
                        .foregroundStyle(Color.kk.ink)
                }
                .font(.kk.callout)
                .accessibilityElement(children: .combine)
            }

            HStack {
                Button(usesKey ? "Use email and password" : "Use an API key") {
                    usesKey.toggle()
                    showsError = false
                    focus = usesKey ? .apiKey : .email
                }
                .buttonStyle(KeyButtonStyle())
                .disabled(isSigningIn)
                Spacer()
                Button(isSigningIn ? "Signing in…" : "Sign in", action: submit)
                .buttonStyle(KeyButtonStyle(prominent: true))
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

    /// Return goes to the first empty field, or signs in.
    private func next() {
        if canSubmit {
            submit()
        } else if usesKey {
            focus = .apiKey
        } else {
            focus = trimmedEmail.isEmpty ? .email : .password
        }
    }

    private func submit() {
        guard canSubmit else { return }
        isSubmitting = true
        showsError = true
        Task {
            if usesKey {
                await session.signIn(address: address, apiKey: apiKey)
            } else {
                await session.signIn(address: address, email: trimmedEmail, password: password)
            }
            isSubmitting = false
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
    SignInView().environment(PreviewSession.make(error: .wrongPassword)).frame(width: 640, height: 460)
        .background(Color.kk.paper)
}
