import KarakeepKit
import SwiftUI

/// Network-free sessions for previews.
struct PreviewAPI: KarakeepAPI {
    var result: Result<User, KarakeepError>
    func me() async throws(KarakeepError) -> User {
        switch result {
        case .success(let user): return user
        case .failure(let error): throw error
        }
    }
}

@MainActor
enum PreviewSession {
    static let user = User(id: "od9g41x", name: "Chaitanya Shah", email: "chait@example.com")
    static let address = "https://karakeep.example.ts.net"

    static func make(signedIn: Bool = false, error: KarakeepError? = nil) -> Session {
        let defaults = UserDefaults(suiteName: "karakeep.preview")!
        defaults.removePersistentDomain(forName: "karakeep.preview")
        let store = InMemoryCredentialStore()
        let result: Result<User, KarakeepError> = error.map { .failure($0) } ?? .success(user)
        if signedIn || error != nil, let parsed = try? ServerAddress.parse(address) {
            try? store.save(key: "preview", for: parsed)
            defaults.set(parsed.string, forKey: "serverAddress")
        }
        return Session(store: store, defaults: defaults, makeClient: { _, _ in PreviewAPI(result: result) })
    }
}
