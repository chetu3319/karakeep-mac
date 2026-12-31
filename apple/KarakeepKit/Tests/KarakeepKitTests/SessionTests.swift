import Foundation
import Testing
@testable import KarakeepKit

private let host = "https://karakeep.example.ts.net"
private let secret = "kk-session-secret"

/// A stub API whose result can change between calls and which can hold `me()` until released.
private final class StubAPI: KarakeepAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<User, KarakeepError>
    private var gate: CheckedContinuation<Void, Never>?
    private var gated = false
    private var started: CheckedContinuation<Void, Never>?
    private var didStart = false

    init(_ result: Result<User, KarakeepError>) { self.result = result }

    func set(_ result: Result<User, KarakeepError>) { lock.withLock { self.result = result } }
    func holdNextCall() { lock.withLock { gated = true; didStart = false } }

    func waitUntilCalled() async {
        await withCheckedContinuation { c in
            let ready = lock.withLock { () -> Bool in
                if didStart { return true }
                started = c
                return false
            }
            if ready { c.resume() }
        }
    }

    func release() { lock.withLock { gate.take() }?.resume() }

    func pdfData(id: String) async throws(KarakeepError) -> Data { throw .server(status: 404) }
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight { throw .server(status: 404) }
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight {
        throw .server(status: 404)
    }
    func deleteHighlight(id: String) async throws(KarakeepError) {}

    func stats() async throws(KarakeepError) -> UserStats {
        UserStats(numBookmarks: 0, numFavorites: 0, numArchived: 0, numTags: 0, numLists: 0, numHighlights: 0)
    }

    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: [], nextCursor: nil)
    }

    func lists() async throws(KarakeepError) -> [BookmarkList] { [] }
    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] { [] }
    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: [], nextCursor: nil)
    }
    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: [], nextCursor: nil)
    }

    private var revoked: [String] = []
    var revokedKeys: [String] { lock.withLock { revoked } }
    func revokeKey(id: String) async throws(KarakeepError) { lock.withLock { revoked.append(id) } }

    func assetData(id: String) async throws(KarakeepError) -> Data { Data() }
    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] { [] }
    func me() async throws(KarakeepError) -> User {
        if lock.withLock({ gated }) {
            await withCheckedContinuation { c in
                lock.withLock {
                    gate = c
                    didStart = true
                    return started.take()
                }?.resume()
            }
        } else {
            lock.withLock { didStart = true; return started.take() }?.resume()
        }
        return try lock.withLock { result }.get()
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func bump() { lock.withLock { n += 1 } }
    var value: Int { lock.withLock { n } }
}

private let alice = User(id: "u1", name: "Alice")

@MainActor
private func makeSession(
    api: StubAPI = StubAPI(.success(alice)),
    store: InMemoryCredentialStore = InMemoryCredentialStore(),
    defaults: UserDefaults = UserDefaults(suiteName: UUID().uuidString)!,
    calls: Counter = Counter()
) -> Session {
    Session(store: store, defaults: defaults, makeClient: { _, _ in calls.bump(); return api })
}

@MainActor
private func seeded(api: StubAPI, store: InMemoryCredentialStore = InMemoryCredentialStore())
    throws -> (Session, InMemoryCredentialStore, UserDefaults) {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    defaults.set(try ServerAddress.parse(host).string, forKey: "serverAddress")
    try store.save(key: secret, for: ServerAddress.parse(host))
    return (makeSession(api: api, store: store, defaults: defaults), store, defaults)
}

@MainActor
@Suite struct SessionTests {
    @Test func restoreWithoutCredentialsIsSignedOut() async {
        let session = makeSession()
        await session.restore()
        #expect(session.state == .signedOut)
    }

    @Test func restoreSignsIn() async throws {
        let (session, _, _) = try seeded(api: StubAPI(.success(alice)))
        await session.restore()
        #expect(session.state == .signedIn(alice))
    }

    @Test func restoreUnauthorizedDeletesKey() async throws {
        let (session, _, _) = try seeded(api: StubAPI(.failure(.unauthorized)))
        await session.restore()
        #expect(session.state == .failed(.unauthorized))
        #expect(session.hasSavedKey == false)
    }

    @Test func restoreOfflineKeepsKey() async throws {
        let api = StubAPI(.failure(.unreachable))
        let (session, _, _) = try seeded(api: api)
        await session.restore()
        #expect(session.state == .failed(.unreachable))
        #expect(session.hasSavedKey == true)
        api.set(.success(alice))
        await session.retry()
        #expect(session.state == .signedIn(alice))
    }

    @Test func restoreOtherErrorKeepsKey() async throws {
        let (session, _, _) = try seeded(api: StubAPI(.failure(.server(status: 500))))
        await session.restore()
        #expect(session.state == .failed(.server(status: 500)))
        #expect(session.hasSavedKey == true)
    }

    @Test func signInSavesOnlyOnSuccess() async throws {
        let store = InMemoryCredentialStore()
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let session = makeSession(api: StubAPI(.failure(.unauthorized)), store: store, defaults: defaults)
        await session.signIn(address: host, apiKey: secret)
        #expect(session.state == .failed(.unauthorized))
        #expect(try store.key(for: ServerAddress.parse(host)) == nil)
        #expect(defaults.string(forKey: "serverAddress") == nil)
        #expect(session.savedAddress == nil)
    }

    @Test func signInRejectsHttp() async {
        let calls = Counter()
        let session = makeSession(calls: calls)
        await session.signIn(address: "http://karakeep.example.ts.net", apiKey: secret)
        #expect(session.state == .failed(.insecureAddress))
        #expect(calls.value == 0)
    }

    @Test func signInSucceedsAndSaves() async throws {
        let store = InMemoryCredentialStore()
        let session = makeSession(store: store)
        await session.signIn(address: " \(host)/api/v1/ ", apiKey: secret)
        #expect(session.state == .signedIn(alice))
        #expect(session.savedAddress == host)
        #expect(try store.key(for: ServerAddress.parse(host)) == secret)
    }

    @Test func signInToNewServerDeletesOldKey() async throws {
        let (session, store, _) = try seeded(api: StubAPI(.success(alice)))
        let new = "https://other.example.ts.net"
        await session.signIn(address: new, apiKey: "kk-new")
        #expect(session.state == .signedIn(alice))
        #expect(try store.key(for: ServerAddress.parse(host)) == nil)
        #expect(try store.key(for: ServerAddress.parse(new)) == "kk-new")
        #expect(session.savedAddress == new)
    }

    @Test func signOutKeepsAddress() async throws {
        let (session, store, _) = try seeded(api: StubAPI(.success(alice)))
        await session.restore()
        session.signOut()
        #expect(session.state == .signedOut)
        #expect(session.savedAddress == host)
        #expect(session.hasSavedKey == false)
        #expect(try store.key(for: ServerAddress.parse(host)) == nil)
    }

    @Test func signInSetsClient() async {
        let session = makeSession()
        #expect(session.client == nil)
        await session.signIn(address: host, apiKey: secret)
        #expect(session.client != nil)
    }

    @Test func failedSignInLeavesNoClient() async {
        let session = makeSession(api: StubAPI(.failure(.unauthorized)))
        await session.signIn(address: host, apiKey: secret)
        #expect(session.client == nil)
    }

    @Test func restoreSetsClientAndSignOutClearsIt() async throws {
        let (session, _, _) = try seeded(api: StubAPI(.success(alice)))
        await session.restore()
        #expect(session.client != nil)
        session.signOut()
        #expect(session.client == nil)
    }

    @Test func addressNeverHoldsKey() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let session = makeSession(defaults: defaults)
        await session.signIn(address: host, apiKey: secret)
        #expect(session.state == .signedIn(alice))
        let values = defaults.dictionaryRepresentation().values.compactMap { $0 as? String }
        #expect(!values.contains(secret))
    }

    @Test func cancelledRestoreChangesNothing() async throws {
        let api = StubAPI(.failure(.unreachable))
        api.holdNextCall()
        let (session, _, _) = try seeded(api: api)
        let task = Task { await session.restore() }
        await api.waitUntilCalled()
        task.cancel()
        api.release()
        await task.value
        #expect(session.state == .signingIn)
        #expect(session.hasSavedKey == true)
    }

    @Test func cancelledRestoreThatWouldSucceedLeavesStateUnchanged() async throws {
        let api = StubAPI(.success(alice))
        api.holdNextCall()
        let (session, _, _) = try seeded(api: api)
        let before = session.state
        let task = Task { await session.restore() }
        await api.waitUntilCalled()
        task.cancel()
        api.release()
        await task.value
        #expect(session.state == before)
        #expect(session.state != .signedIn(alice))
    }

    @Test func cancelledRestoreAfterUnauthorizedKeepsKey() async throws {
        let api = StubAPI(.failure(.unauthorized))
        api.holdNextCall()
        let (session, _, _) = try seeded(api: api)
        let task = Task { await session.restore() }
        await api.waitUntilCalled()
        task.cancel()
        api.release()
        await task.value
        #expect(session.hasSavedKey == true)
    }

    @Test func cancelledSignInSavesNothingAndRestoresState() async throws {
        let api = StubAPI(.success(alice))
        api.holdNextCall()
        let store = InMemoryCredentialStore()
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let session = makeSession(api: api, store: store, defaults: defaults)
        let task = Task { await session.signIn(address: host, apiKey: secret) }
        await api.waitUntilCalled()
        task.cancel()
        api.release()
        await task.value
        #expect(session.state == .signedOut)
        #expect(try store.key(for: ServerAddress.parse(host)) == nil)
        #expect(defaults.string(forKey: "serverAddress") == nil)
    }
}

private struct BrokenStore: CredentialStore {
    struct Boom: Error {}
    var failRead = false
    var failSave = false
    let inner = InMemoryCredentialStore()
    func key(for address: ServerAddress) throws -> String? {
        if failRead { throw Boom() }
        return try inner.key(for: address)
    }
    func save(key: String, for address: ServerAddress) throws {
        if failSave { throw Boom() }
        try inner.save(key: key, for: address)
    }
    func deleteKey(for address: ServerAddress) throws { try inner.deleteKey(for: address) }
}

@MainActor
@Suite struct SessionLaunchAndStorageTests {
    @Test func initWithSavedCredentialsIsSigningIn() throws {
        let (session, _, _) = try seeded(api: StubAPI(.success(alice)))
        #expect(session.state == .signingIn)
    }

    @Test func initWithoutCredentialsIsSignedOut() {
        #expect(makeSession().state == .signedOut)
    }

    @Test func retryPassesThroughSigningIn() async throws {
        let api = StubAPI(.failure(.unreachable))
        let (session, _, _) = try seeded(api: api)
        await session.restore()
        #expect(session.state == .failed(.unreachable))
        api.set(.success(alice))
        api.holdNextCall()
        let task = Task { await session.retry() }
        await api.waitUntilCalled()
        #expect(session.state == .signingIn)
        api.release()
        await task.value
        #expect(session.state == .signedIn(alice))
    }

    @Test func saveFailureFailsSignInAndSavesNothing() async throws {
        let store = BrokenStore(failSave: true)
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let session = Session(store: store, defaults: defaults, makeClient: { _, _ in StubAPI(.success(alice)) })
        await session.signIn(address: host, apiKey: secret)
        #expect(session.state == .failed(.storage))
        #expect(defaults.string(forKey: "serverAddress") == nil)
        #expect(session.savedAddress == nil)
    }

    @Test func readFailureFailsRestoreWithStorage() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        defaults.set(host, forKey: "serverAddress")
        let session = Session(store: BrokenStore(failRead: true), defaults: defaults, makeClient: { _, _ in StubAPI(.success(alice)) })
        await session.restore()
        #expect(session.state == .failed(.storage))
    }

    @Test func storageMessageIsExact() {
        #expect(KarakeepError.storage.message == "Couldn't use the Keychain to keep your sign-in.")
        #expect(!"\(KarakeepError.storage)".contains(secret))
    }

    @Test func failedSignInToNewServerKeepsOldKeyAndAddress() async throws {
        let (session, store, defaults) = try seeded(api: StubAPI(.failure(.unauthorized)))
        await session.signIn(address: "https://other.example.ts.net", apiKey: "kk-new")
        #expect(session.state == .failed(.unauthorized))
        #expect(try store.key(for: ServerAddress.parse(host)) == secret)
        #expect(defaults.string(forKey: "serverAddress") == host)
        #expect(session.savedAddress == host)
    }
}

@MainActor
@Suite struct PasswordSessionTests {
    private let store = InMemoryCredentialStore()
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!

    private func session(_ api: StubAPI, failure: KarakeepError? = nil) -> Session {
        Session(store: store, defaults: defaults, makeClient: { _, _ in api }, issueKey: { _, email, password throws(KarakeepError) in
            if let failure { throw failure }
            guard email == "a@example.com", password == "pass-word" else { throw .wrongPassword }
            return IssuedKey(id: "key1", key: secret)
        })
    }

    private func revoked(_ api: StubAPI) async -> [String] {
        for _ in 0..<200 where api.revokedKeys.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        return api.revokedKeys
    }

    @Test func savesTheKeyAndNeverThePassword() async throws {
        let session = session(StubAPI(.success(alice)))
        await session.signIn(address: host, email: "a@example.com", password: "pass-word")
        #expect(session.state == .signedIn(alice))
        #expect(try store.key(for: ServerAddress.parse(host)) == secret)
        let saved = defaults.dictionaryRepresentation().values.compactMap { $0 as? String }
        #expect(!saved.contains(secret) && !saved.contains("pass-word") && !saved.contains("a@example.com"))
    }

    @Test func wrongPasswordSavesNothing() async throws {
        let session = session(StubAPI(.success(alice)))
        await session.signIn(address: host, email: "a@example.com", password: "nope")
        #expect(session.state == .failed(.wrongPassword))
        #expect(session.client == nil && session.savedAddress == nil && !session.hasSavedKey)
    }

    @Test func signOutEndsTheKeyMadeHere() async {
        let api = StubAPI(.success(alice))
        let session = session(api)
        await session.signIn(address: host, email: "a@example.com", password: "pass-word")
        session.signOut()
        #expect(session.state == .signedOut && !session.hasSavedKey)
        #expect(await revoked(api) == ["key1"])
    }

    @Test func signOutLeavesAKeyThePersonBrought() async {
        let api = StubAPI(.success(alice))
        let session = session(api)
        await session.signIn(address: host, email: "a@example.com", password: "pass-word")
        await session.signIn(address: host, apiKey: "kk-own")
        session.signOut()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(api.revokedKeys.isEmpty)
    }

    @Test func aKeyThatCannotSignInIsEnded() async {
        let api = StubAPI(.failure(.server(status: 500)))
        let session = session(api)
        await session.signIn(address: host, email: "a@example.com", password: "pass-word")
        #expect(session.state == .failed(.server(status: 500)))
        #expect(!session.hasSavedKey)
        #expect(await revoked(api) == ["key1"])
    }
}

/// Opening the app again: the library is there at once, and the key is checked alongside.
@MainActor
@Suite struct SessionReopenTests {
    /// Signed in once, then opened again.
    private func reopened(_ api: StubAPI) async throws -> (Session, InMemoryCredentialStore, UserDefaults) {
        let (first, store, defaults) = try seeded(api: StubAPI(.success(alice)))
        await first.restore()
        return (makeSession(api: api, store: store, defaults: defaults), store, defaults)
    }

    @Test func isSignedInBeforeTheServerAnswers() async throws {
        let api = StubAPI(.success(User(id: "u1", name: "Alice B")))
        api.holdNextCall()
        let (session, _, _) = try await reopened(api)
        #expect(session.state == .signedIn(alice))
        #expect(session.client != nil)
        let task = Task { await session.restore() }
        await api.waitUntilCalled()
        #expect(session.state == .signedIn(alice))
        api.release()
        await task.value
        #expect(session.state == .signedIn(User(id: "u1", name: "Alice B")))
    }

    @Test func aRefusedKeyIsDeletedAndTheUserForgotten() async throws {
        let (session, store, defaults) = try await reopened(StubAPI(.failure(.unauthorized)))
        await session.restore()
        #expect(session.state == .failed(.unauthorized))
        #expect(session.client == nil && !session.hasSavedKey)
        #expect(defaults.object(forKey: "savedUser") == nil)
        #expect(makeSession(store: store, defaults: defaults).state == .signedOut)
    }

    @Test func anUnreachableServerSaysSo() async throws {
        let (session, _, _) = try await reopened(StubAPI(.failure(.unreachable)))
        await session.restore()
        #expect(session.state == .failed(.unreachable))
        #expect(session.client == nil && session.hasSavedKey)
    }

    @Test func signingOutForgetsTheUser() async throws {
        let (session, store, defaults) = try await reopened(StubAPI(.success(alice)))
        session.signOut()
        #expect(defaults.object(forKey: "savedUser") == nil)
        #expect(makeSession(store: store, defaults: defaults).state == .signedOut)
    }

    @Test(arguments: [Result<User, KarakeepError>.success(alice), .failure(.unauthorized), .failure(.unreachable)])
    func anAnswerAfterSigningOutChangesNothing(_ answer: Result<User, KarakeepError>) async throws {
        let api = StubAPI(answer)
        api.holdNextCall()
        let (session, store, defaults) = try await reopened(api)
        let task = Task { await session.restore() }
        await api.waitUntilCalled()
        session.signOut()
        try store.save(key: "kk-next", for: ServerAddress.parse(host))
        api.release()
        await task.value
        #expect(session.state == .signedOut && session.client == nil)
        #expect(defaults.object(forKey: "savedUser") == nil)
        #expect(try store.key(for: ServerAddress.parse(host)) == "kk-next")
    }

    @Test func anotherAccountReplacesTheUser() async throws {
        let bob = User(id: "u2", name: "Bob", email: "bob@example.com")
        let (session, store, defaults) = try await reopened(StubAPI(.success(bob)))
        await session.signIn(address: "https://other.example.ts.net", apiKey: "kk-new")
        #expect(makeSession(store: store, defaults: defaults).state == .signedIn(bob))
    }

    @Test func aUserWithoutAKeyIsSignedOut() async throws {
        let (_, store, defaults) = try await reopened(StubAPI(.success(alice)))
        try store.deleteKey(for: ServerAddress.parse(host))
        #expect(makeSession(store: store, defaults: defaults).state == .signedOut)
    }

    @Test func aCancelledCheckKeepsTheLibrary() async throws {
        let api = StubAPI(.failure(.unreachable))
        api.holdNextCall()
        let (session, _, _) = try await reopened(api)
        let task = Task { await session.restore() }
        await api.waitUntilCalled()
        task.cancel()
        api.release()
        await task.value
        #expect(session.state == .signedIn(alice) && session.client != nil)
    }
}
