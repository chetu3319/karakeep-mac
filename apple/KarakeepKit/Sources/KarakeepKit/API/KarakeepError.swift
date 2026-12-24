import Foundation

/// Every failure the client can surface. Carries no URLs, headers or keys, so it is safe to log and show.
public enum KarakeepError: Error, Sendable, Equatable, CustomStringConvertible {
    case invalidAddress
    case insecureAddress
    case unreachable
    case unauthorized
    case notKarakeep
    case server(status: Int)
    case decoding
    case storage
    case tooLarge
    /// arXiv, not the Karakeep server, could not be reached or had no such file.
    case paperUnavailable

    public var message: String {
        switch self {
        case .invalidAddress, .insecureAddress:
            "Use the server's https:// address."
        case .unreachable:
            "Can't reach that server. Check the address and that Tailscale is on."
        case .unauthorized:
            "That API key wasn't accepted."
        case .notKarakeep:
            "That address doesn't look like a Karakeep server."
        case .server(let status):
            "The server had a problem (error \(status))."
        case .decoding:
            "The server replied in a way this app doesn't understand."
        case .storage:
            "Couldn't use the Keychain to keep your sign-in."
        case .tooLarge:
            "That file is too large to open here."
        case .paperUnavailable:
            "Couldn't get this paper from arXiv. Check your connection and try again."
        }
    }

    public var description: String { message }
}

extension KarakeepError: LocalizedError {
    public var errorDescription: String? { message }
}
