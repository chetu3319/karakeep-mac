import Foundation

/// A normalised https server origin (plus optional sub-path), e.g. `https://host.ts.net`.
public struct ServerAddress: Sendable, Hashable {
    public let url: URL

    public var string: String { url.absoluteString }

    private init(url: URL) { self.url = url }

    /// Accepts what people paste: surrounding spaces, an uppercase scheme or host, trailing `/`,
    /// and a trailing `/api/v1`. Refuses plain `http`.
    public static func parse(_ input: String) throws(KarakeepError) -> ServerAddress {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(), !host.isEmpty
        else { throw .invalidAddress }

        switch scheme {
        case "https": break
        case "http": throw .insecureAddress
        default: throw .invalidAddress
        }

        var path = components.percentEncodedPath
        path = stripTrailingSlashes(path)
        if path.lowercased().hasSuffix("/api/v1") {
            path = stripTrailingSlashes(String(path.dropLast("/api/v1".count)))
        }

        var normalised = URLComponents()
        normalised.scheme = "https"
        normalised.host = host
        normalised.port = components.port
        normalised.percentEncodedPath = path
        guard let url = normalised.url else { throw .invalidAddress }
        return ServerAddress(url: url)
    }

    private static func stripTrailingSlashes(_ path: String) -> String {
        var path = path
        while path.hasSuffix("/") { path.removeLast() }
        return path
    }
}
