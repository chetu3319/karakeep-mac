import Foundation

/// Where API keys live. One key per server address.
public protocol CredentialStore: Sendable {
    func key(for address: ServerAddress) throws -> String?
    func save(key: String, for address: ServerAddress) throws
    func deleteKey(for address: ServerAddress) throws
}
