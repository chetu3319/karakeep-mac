import Foundation

/// A video on a site whose player can be shown in the app.
public struct VideoLink: Sendable, Hashable {
    public enum Site: String, Sendable {
        case youTube = "YouTube", vimeo = "Vimeo"
    }

    public let site: Site
    public let id: String
    /// Upright, as YouTube's Shorts are.
    public let isUpright: Bool
    /// Seconds in, if the address names a moment.
    public let start: Int?
    /// Vimeo's key to an unlisted video.
    let hash: String?

    private static let youTubeHosts: Set = [
        "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com",
        "youtube-nocookie.com", "www.youtube-nocookie.com",
    ]

    /// From the address of one video; nil for channels, playlists, searches and every other site.
    public init?(_ url: URL) {
        guard ["http", "https"].contains(url.scheme?.lowercased()), let host = url.host()?.lowercased(),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let parts = url.path().split(separator: "/").map(String.init)
        func value(_ name: String) -> String? { components.queryItems?.first { $0.name == name }?.value }
        if host == "youtu.be" || Self.youTubeHosts.contains(host) {
            var id: String?
            if host == "youtu.be" {
                if parts.count == 1 { id = parts[0] }
            } else if parts == ["watch"] {
                id = value("v")
            } else if parts.count == 2, ["shorts", "live", "embed", "v"].contains(parts[0]) {
                id = parts[1]
            }
            guard let id, id.wholeMatch(of: /[A-Za-z0-9_\-]{11}/) != nil else { return nil }
            site = .youTube
            self.id = id
            isUpright = parts.first == "shorts"
            start = (value("t") ?? value("start")).flatMap(Self.seconds)
            hash = nil
            return
        }
        var id: String?
        var key: String?
        if host == "player.vimeo.com" {
            if parts.count == 2, parts[0] == "video" { (id, key) = (parts[1], value("h")) }
        } else if host == "vimeo.com" || host == "www.vimeo.com" {
            if parts.count == 1 { id = parts[0] }
            if parts.count == 2, Self.isHex(parts[1]) { (id, key) = (parts[0], parts[1]) }
            if parts.count == 3, parts[0] == "channels" { id = parts[2] }
        }
        guard let id, id.wholeMatch(of: /[0-9]+/) != nil else { return nil }
        site = .vimeo
        self.id = id
        isUpright = false
        start = url.fragment().flatMap { $0.hasPrefix("t=") ? Self.seconds(String($0.dropFirst(2))) : nil }
        hash = key.flatMap { Self.isHex($0) ? $0 : nil }
    }

    /// The player alone, starting at once, from the address that tracks least.
    public var playerURL: URL {
        switch site {
        case .youTube:
            let from = start.map { "&start=\($0)" } ?? ""
            return URL(string: "https://www.youtube-nocookie.com/embed/\(id)?autoplay=1&playsinline=1&rel=0\(from)")!
        case .vimeo:
            let key = hash.map { "&h=\($0)" } ?? ""
            let from = start.map { "#t=\($0)s" } ?? ""
            return URL(string: "https://player.vimeo.com/video/\(id)?autoplay=1&dnt=1\(key)\(from)")!
        }
    }

    /// The watch page in its one plain form, which is what oEmbed is asked about.
    public var pageURL: URL {
        switch site {
        case .youTube: URL(string: "https://www.youtube.com/watch?v=\(id)")!
        case .vimeo: URL(string: "https://vimeo.com/\(id)" + (hash.map { "/\($0)" } ?? ""))!
        }
    }

    private static func isHex(_ text: String) -> Bool { !text.isEmpty && text.allSatisfy(\.isHexDigit) }

    /// "90", "90s" or "1h2m3s"; nil for anything else, and for the very beginning.
    private static func seconds(_ text: String) -> Int? {
        guard let match = text.wholeMatch(of: /(?:([0-9]{1,6})h)?(?:([0-9]{1,6})m)?(?:([0-9]{1,6})s?)?/) else { return nil }
        let number = { (part: Substring?) in part.flatMap { Int($0) } ?? 0 }
        let total = number(match.1) * 3600 + number(match.2) * 60 + number(match.3)
        return total > 0 ? total : nil
    }
}
