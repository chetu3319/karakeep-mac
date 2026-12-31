import Foundation
import Observation

/// Sign-in state for the app. Holds the server address and the account's name in `UserDefaults`, and the API key only in the
/// credential store.
@Observable @MainActor
public final class Session {
    public enum State: Equatable {
        case signedOut, signingIn, signedIn(User), failed(KarakeepError)
    }

    public private(set) var state: State
    public private(set) var savedAddress: String?
    /// The authorised client while signed in; nil otherwise.
    public private(set) var client: (any KarakeepAPI)?

    /// Whether the store holds a key for the saved address.
    public var hasSavedKey: Bool {
        guard let savedAddress, let address = try? ServerAddress.parse(savedAddress) else { return false }
        return ((try? store.key(for: address)) ?? nil) != nil
    }

    private static let addressDefaultsKey = "serverAddress"
    /// The id, not the key, of one the server made for this app.
    private static let keyIDDefaultsKey = "issuedKeyID"
    /// Who signed in last, to show the library at launch without waiting for the server.
    private static let userDefaultsKey = "savedUser"

    private let store: any CredentialStore
    private let defaults: UserDefaults
    private let makeClient: @Sendable (ServerAddress, String) -> any KarakeepAPI
    private let issueKey: IssueKey
    /// Goes up with every sign-in, sign-out and check, so that an answer that comes after another of them is dropped.
    @ObservationIgnored private var attempt = 0

    /// Trades an email and a password for a key.
    public typealias IssueKey = @Sendable (ServerAddress, String, String) async throws(KarakeepError) -> IssuedKey

    public init(
        store: any CredentialStore,
        defaults: UserDefaults = .standard,
        makeClient: @escaping @Sendable (ServerAddress, String) -> any KarakeepAPI = { KarakeepClient(address: $0, apiKey: $1) },
        issueKey: @escaping IssueKey = { address, email, password throws(KarakeepError) in
            try await PasswordSignIn.issueKey(at: address, email: email, password: password)
        }
    ) {
        self.store = store
        self.defaults = defaults
        self.makeClient = makeClient
        self.issueKey = issueKey
        let saved = defaults.string(forKey: Self.addressDefaultsKey)
        self.savedAddress = saved
        if let saved, let address = try? ServerAddress.parse(saved), let key = (try? store.key(for: address)) ?? nil {
            if let user = Self.savedUser(in: defaults) {
                self.state = .signedIn(user)
                self.client = makeClient(address, key)
            } else {
                // A restore will run; the sign-in form must not flash before it.
                self.state = .signingIn
            }
        } else {
            self.state = .signedOut
        }
    }

    /// Signs in with the saved key. Already signed in from the last time, it only checks the key, and the library stays.
    public func restore() async {
        if case .signedIn = state, let client { return await check(client) }
        guard let savedAddress, let address = try? ServerAddress.parse(savedAddress) else {
            client = nil
            state = .signedOut
            return
        }
        let key: String?
        do {
            key = try store.key(for: address)
        } catch {
            client = nil
            state = .failed(.storage)
            return
        }
        guard let key else {
            client = nil
            state = .signedOut
            return
        }
        let previous = state
        state = .signingIn
        await check(makeClient(address, key), otherwise: previous)
    }

    /// - Parameter previous: The state to go back to if this is cancelled; nil leaves it alone.
    private func check(_ newClient: any KarakeepAPI, otherwise previous: State? = nil) async {
        attempt += 1
        let current = attempt
        let answer = await Result { () async throws(KarakeepError) -> User in try await newClient.me() }
        guard current == attempt else { return }
        // A cancelled call surfaces as .unreachable; don't let that change state or touch the key.
        if Task.isCancelled {
            if let previous { state = previous }
            return
        }
        switch answer {
        case .success(let user):
            client = newClient
            save(user)
            if state != .signedIn(user) { state = .signedIn(user) }
        case .failure(let error):
            client = nil
            if error == .unauthorized {
                if let savedAddress, let address = try? ServerAddress.parse(savedAddress) { try? store.deleteKey(for: address) }
                defaults.removeObject(forKey: Self.keyIDDefaultsKey)
                save(nil)
            }
            state = .failed(error)
        }
    }

    private static func savedUser(in defaults: UserDefaults) -> User? {
        guard let saved = defaults.dictionary(forKey: userDefaultsKey) as? [String: String], let id = saved["id"] else { return nil }
        return User(id: id, name: saved["name"], email: saved["email"])
    }

    /// Only what the account's card shows.
    private func save(_ user: User?) {
        let saved = user.map { ["id": $0.id, "name": $0.name, "email": $0.email].compactMapValues(\.self) }
        defaults.set(saved, forKey: Self.userDefaultsKey)
    }

    public func signIn(address input: String, apiKey: String) async {
        await signIn(address: input) { _ throws(KarakeepError) in IssuedKey(id: "", key: apiKey) }
    }

    /// Has the server make a key for this app, and signs in with that. The password is not kept.
    public func signIn(address input: String, email: String, password: String) async {
        let issueKey = issueKey
        await signIn(address: input) { address throws(KarakeepError) in try await issueKey(address, email, password) }
    }

    /// `key` gives the key to sign in with; its id is empty when the person brought their own.
    private func signIn(address input: String, key: (ServerAddress) async throws(KarakeepError) -> IssuedKey) async {
        let address: ServerAddress
        do {
            address = try ServerAddress.parse(input)
        } catch {
            client = nil
            state = .failed(error)
            return
        }
        let previous = state
        attempt += 1
        state = .signingIn
        var made: (id: String, client: any KarakeepAPI)?
        do throws(KarakeepError) {
            let issued = try await key(address)
            let newClient = makeClient(address, issued.key)
            if !issued.id.isEmpty { made = (issued.id, newClient) }
            let user = try await newClient.me()
            if Task.isCancelled {
                revoke(made)
                state = previous
                return
            }
            do {
                try store.save(key: issued.key, for: address)
            } catch {
                throw KarakeepError.storage
            }
            if let old = savedAddress, let oldAddress = try? ServerAddress.parse(old), oldAddress != address {
                try? store.deleteKey(for: oldAddress)
            }
            defaults.set(address.string, forKey: Self.addressDefaultsKey)
            defaults.set(made?.id, forKey: Self.keyIDDefaultsKey)
            save(user)
            savedAddress = address.string
            client = newClient
            state = .signedIn(user)
        } catch {
            // One that never signed in would only be left lying in Karakeep's settings.
            revoke(made)
            if Task.isCancelled { state = previous; return }
            client = nil
            state = .failed(error)
        }
    }

    public func retry() async {
        await restore()
    }

    /// A key the server made for this app is ended there too, if it can be reached. One the person brought is theirs to keep.
    public func signOut() {
        if let savedAddress, let address = try? ServerAddress.parse(savedAddress) {
            if let id = defaults.string(forKey: Self.keyIDDefaultsKey), let key = (try? store.key(for: address)) ?? nil {
                revoke((id, makeClient(address, key)))
            }
            try? store.deleteKey(for: address)
        }
        defaults.removeObject(forKey: Self.keyIDDefaultsKey)
        save(nil)
        attempt += 1
        client = nil
        state = .signedOut
    }

    private func revoke(_ made: (id: String, client: any KarakeepAPI)?) {
        guard let made else { return }
        Task { try? await made.client.revokeKey(id: made.id) }
    }
}
