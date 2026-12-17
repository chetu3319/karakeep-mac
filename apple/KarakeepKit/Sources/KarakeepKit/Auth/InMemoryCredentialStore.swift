import Foundation

/// A lock-protected store for tests and previews. Never touches the Keychain.
public final class InMemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [String: String] = [:]

    public init() {}

    public func key(for address: ServerAddress) throws -> String? {
        lock.withLock { keys[address.string] }
    }

    public func save(key: String, for address: ServerAddress) throws {
        lock.withLock { keys[address.string] = key }
    }

    public func deleteKey(for address: ServerAddress) throws {
        lock.withLock { _ = keys.removeValue(forKey: address.string) }
    }
}
