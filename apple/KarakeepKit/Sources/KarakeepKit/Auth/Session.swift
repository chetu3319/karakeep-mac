import Foundation
import Observation

/// Sign-in state for the app. Holds the server address in `UserDefaults` and the API key only in the credential store.
@Observable @MainActor
public final class Session {
    public enum State: Equatable {
        case signedOut, signingIn, signedIn(User), failed(KarakeepError)
    }

    public private(set) var state: State
    public private(set) var savedAddress: String?

    /// Whether the store holds a key for the saved address.
    public var hasSavedKey: Bool {
        guard let savedAddress, let address = try? ServerAddress.parse(savedAddress) else { return false }
        return ((try? store.key(for: address)) ?? nil) != nil
    }

    private static let addressDefaultsKey = "serverAddress"

    private let store: any CredentialStore
    private let defaults: UserDefaults
    private let makeClient: @Sendable (ServerAddress, String) -> any KarakeepAPI

    public init(
        store: any CredentialStore,
        defaults: UserDefaults = .standard,
        makeClient: @escaping @Sendable (ServerAddress, String) -> any KarakeepAPI = { KarakeepClient(address: $0, apiKey: $1) }
    ) {
        self.store = store
        self.defaults = defaults
        self.makeClient = makeClient
        let saved = defaults.string(forKey: Self.addressDefaultsKey)
        self.savedAddress = saved
        // Start in .signingIn when a restore will run, so the sign-in form doesn't flash at launch.
        if let saved, let address = try? ServerAddress.parse(saved), ((try? store.key(for: address)) ?? nil) != nil {
            self.state = .signingIn
        } else {
            self.state = .signedOut
        }
    }

    public func restore() async {
        guard let savedAddress, let address = try? ServerAddress.parse(savedAddress) else {
            state = .signedOut
            return
        }
        let key: String?
        do {
            key = try store.key(for: address)
        } catch {
            state = .failed(.storage)
            return
        }
        guard let key else {
            state = .signedOut
            return
        }
        let previous = state
        state = .signingIn
        let client = makeClient(address, key)
        do {
            let user = try await client.me()
            // A cancelled call surfaces as .unreachable; don't let that change state or touch the key.
            if Task.isCancelled { state = previous; return }
            state = .signedIn(user)
        } catch {
            if Task.isCancelled { state = previous; return }
            if error == .unauthorized { try? store.deleteKey(for: address) }
            state = .failed(error)
        }
    }

    public func signIn(address input: String, apiKey: String) async {
        let address: ServerAddress
        do {
            address = try ServerAddress.parse(input)
        } catch {
            state = .failed(error)
            return
        }
        let previous = state
        state = .signingIn
        let client = makeClient(address, apiKey)
        do {
            let user = try await client.me()
            if Task.isCancelled { state = previous; return }
            do {
                try store.save(key: apiKey, for: address)
            } catch {
                state = .failed(.storage)
                return
            }
            if let old = savedAddress, let oldAddress = try? ServerAddress.parse(old), oldAddress != address {
                try? store.deleteKey(for: oldAddress)
            }
            defaults.set(address.string, forKey: Self.addressDefaultsKey)
            savedAddress = address.string
            state = .signedIn(user)
        } catch {
            if Task.isCancelled { state = previous; return }
            state = .failed(error)
        }
    }

    public func retry() async {
        await restore()
    }

    public func signOut() {
        if let savedAddress, let address = try? ServerAddress.parse(savedAddress) {
            try? store.deleteKey(for: address)
        }
        state = .signedOut
    }
}
