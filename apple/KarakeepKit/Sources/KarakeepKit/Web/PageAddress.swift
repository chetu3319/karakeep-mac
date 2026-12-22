import Foundation

extension Bookmark {
    /// The page of a link bookmark, if it is one a web view may load.
    public var webURL: URL? {
        guard case .link(let link) = content, LinkPolicy.isWeb(link.url) else { return nil }
        return link.url
    }
}

/// What makes two URLs the same page: not the fragment, `www.`, http or https, or a trailing slash.
/// A `#/` or `#!` fragment is a route in a script-drawn site, so it does count.
public struct PageAddress: Hashable, Sendable {
    private let host: String
    private let port: Int?
    private let path: String
    private let query: String?
    private let route: String?

    public init?(_ url: URL?) {
        guard let url, LinkPolicy.isWeb(url), let parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
              var host = parts.host?.lowercased() else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        self.host = host
        port = parts.port == 80 || parts.port == 443 ? nil : parts.port
        var path = parts.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        self.path = path
        query = parts.percentEncodedQuery.flatMap { $0.isEmpty ? nil : $0 }
        route = parts.percentEncodedFragment.flatMap { $0.hasPrefix("/") || $0.hasPrefix("!") ? $0 : nil }
    }
}
