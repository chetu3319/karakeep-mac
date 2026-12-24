import Foundation

/// A post on a social site, told by its address.
public struct PostLink: Sendable, Hashable {
    public enum Site: String, Sendable {
        case x = "X", bluesky = "Bluesky", mastodon = "Mastodon", instagram = "Instagram", threads = "Threads"
    }

    public let site: Site
    public let url: URL
    /// The author's name in the address, without its "@". Instagram's addresses often have none.
    public let handle: String?
    public let id: String

    private static let xHosts: Set = [
        "x.com", "www.x.com", "mobile.x.com", "twitter.com", "www.twitter.com", "mobile.twitter.com",
    ]
    private static let blueskyHosts: Set = ["bsky.app", "www.bsky.app"]
    private static let instagramHosts: Set = ["instagram.com", "www.instagram.com"]
    private static let threadsHosts: Set = ["threads.net", "www.threads.net", "threads.com", "www.threads.com"]

    /// From the address of one post. Any other site with Mastodon's kind of address is taken to be a Mastodon server.
    public init?(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host()?.lowercased() else { return nil }
        let parts = url.path().split(separator: "/").map(String.init)
        let found: (Site, String?, String)?
        if Self.xHosts.contains(host) {
            found = Self.x(parts)
        } else if Self.blueskyHosts.contains(host) {
            found = parts.count == 4 && parts[0] == "profile" && parts[2] == "post"
                && parts[1].wholeMatch(of: /[A-Za-z0-9.:_\-]+/) != nil && parts[3].wholeMatch(of: /[A-Za-z0-9]+/) != nil
                ? (.bluesky, parts[1].hasPrefix("did:") ? nil : parts[1], parts[3]) : nil
        } else if Self.instagramHosts.contains(host) {
            let rest = parts.suffix(2)
            found = (2...3).contains(parts.count) && ["p", "reel", "reels", "tv"].contains(rest.first)
                && rest.last?.wholeMatch(of: /[A-Za-z0-9_\-]+/) != nil
                ? (.instagram, parts.count == 3 ? parts[0] : nil, parts[parts.count - 1]) : nil
        } else if Self.threadsHosts.contains(host) {
            found = parts.count == 3 && parts[0].hasPrefix("@") && parts[1] == "post"
                && parts[2].wholeMatch(of: /[A-Za-z0-9_\-]+/) != nil ? (.threads, String(parts[0].dropFirst()), parts[2]) : nil
        } else {
            found = scheme == "https" && parts.count == 2
                && parts[0].wholeMatch(of: /@[A-Za-z0-9_]+(?:@[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)+)?/) != nil
                && parts[1].wholeMatch(of: /[0-9]{15,}/) != nil ? (.mastodon, String(parts[0].dropFirst()), parts[1]) : nil
        }
        guard let (site, handle, id) = found else { return nil }
        self.site = site
        self.url = url
        self.handle = handle
        self.id = id
    }

    /// "/name/status/1", perhaps with "/photo/1" after it, or "/i/status/1" and "/i/web/status/1", which name nobody.
    private static func x(_ parts: [String]) -> (Site, String?, String)? {
        var parts = parts
        if parts.starts(with: ["i", "web"]) { parts.remove(at: 1) }
        if parts.count == 5, ["photo", "video"].contains(parts[3]) { parts.removeLast(2) }
        guard parts.count == 3, ["status", "statuses"].contains(parts[1]), parts[0].wholeMatch(of: /[A-Za-z0-9_]+/) != nil,
              parts[2].wholeMatch(of: /[0-9]+/) != nil else { return nil }
        return (.x, parts[0] == "i" ? nil : parts[0], parts[2])
    }
}

/// What a social site says of one post.
public struct PostDetails: Sendable, Equatable, Codable {
    public var author: String?
    /// Without its "@".
    public var handle: String?
    public var text: String?
    public var date: Date?
    /// Encoded image bytes.
    public var avatar: Data?
    /// Encoded image bytes, at most four.
    public var pictures: [Data]

    public init(author: String? = nil, handle: String? = nil, text: String? = nil, date: Date? = nil,
                avatar: Data? = nil, pictures: [Data] = []) {
        self.author = author
        self.handle = handle
        self.text = text
        self.date = date
        self.avatar = avatar
        self.pictures = pictures
    }
}
