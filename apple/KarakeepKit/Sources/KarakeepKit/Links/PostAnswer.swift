import Foundation

/// What a site's own lookup says of a post, with its pictures still to be fetched.
struct PostAnswer {
    var author: String?
    var handle: String?
    var text: String?
    var date: Date?
    var avatar: URL?
    var pictures: [URL] = []

    /// Where to ask about `post`, with no key or sign-in. Nil for the sites that answer no one without one.
    static func request(for post: PostLink) -> URL? {
        switch post.site {
        case .x:
            let address = "https://twitter.com/\(post.handle ?? "i")/status/\(post.id)"
            return URL(string: "https://publish.twitter.com/oembed")?.appending(queryItems: [
                URLQueryItem(name: "url", value: address), URLQueryItem(name: "omit_script", value: "1"),
                URLQueryItem(name: "dnt", value: "true"),
            ])
        case .bluesky:
            let parts = post.url.path().split(separator: "/")
            guard parts.count == 4 else { return nil }
            return URL(string: "https://public.api.bsky.app/xrpc/app.bsky.feed.getPostThread")?.appending(queryItems: [
                URLQueryItem(name: "depth", value: "0"), URLQueryItem(name: "parentHeight", value: "0"),
                URLQueryItem(name: "uri", value: "at://\(parts[1])/app.bsky.feed.post/\(post.id)"),
            ])
        case .mastodon:
            var server = URLComponents()
            server.scheme = "https"
            server.host = post.url.host()
            server.port = post.url.port
            server.path = "/api/v1/statuses/\(post.id)"
            return server.url
        case .instagram, .threads:
            return nil
        }
    }

    init(_ data: Data, from post: PostLink) throws {
        switch post.site {
        case .x: try self.init(x: data, handle: post.handle)
        case .bluesky: try self.init(bluesky: data)
        case .mastodon: try self.init(mastodon: data)
        case .instagram, .threads: throw URLError(.unsupportedURL)
        }
    }

    // MARK: X

    private struct Embed: Decodable {
        let authorName: String?
        let authorUrl: URL?
        let html: String
    }

    /// X gives only a quotation to embed: the words in a paragraph, then the author and a link that reads as the date.
    private init(x data: Data, handle: String?) throws {
        let reply = try Self.decode(Embed.self, from: data)
        author = Bookmark.clean(reply.authorName)
        self.handle = reply.authorUrl.map(\.lastPathComponent).flatMap(Bookmark.clean) ?? handle
        let paragraph = reply.html.firstMatch(of: /<p\b[^>]*>(.*?)<\/p>/.dotMatchesNewlines())?.1
        // A link to the post's own picture is not part of what was said.
        text = paragraph.flatMap {
            Bookmark.clean(HTMLText.plain(String($0).replacing(/<a\b[^>]*>pic\.(?:twitter|x)\.com\/[^<]*<\/a>/, with: "")))
        }
        let link = reply.html.matches(of: /<a\b[^>]*>([^<]*)<\/a>/).last?.1
        date = link.flatMap { Self.day(String($0)) }
    }

    private static func day(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "MMMM d, yyyy"
        // X names only the day. Its noon is on that day nearly everywhere; its midnight is the day before in America.
        return formatter.date(from: text)?.addingTimeInterval(12 * 3600)
    }

    // MARK: Bluesky

    private struct Thread: Decodable {
        struct Body: Decodable { let post: Post }
        struct Post: Decodable {
            let author: Author
            let record: Record
            let embed: Media?
        }
        struct Author: Decodable {
            let displayName: String?
            let handle: String?
            let avatar: URL?
        }
        struct Record: Decodable {
            let text: String?
            let createdAt: Date?
        }

        let thread: Body
    }

    /// What is attached to a Bluesky post. A quoting post keeps its own pictures one level down, under `media`.
    private struct Media: Decodable {
        struct Image: Decodable {
            let thumb: URL?
            let fullsize: URL?
        }
        struct Attached: Decodable {
            let images: [Image]?
            let thumbnail: URL?
        }

        let images: [Image]?
        let thumbnail: URL?
        let media: Attached?

        var pictures: [URL] {
            let images = images ?? media?.images ?? []
            let still = thumbnail ?? media?.thumbnail
            return images.compactMap { $0.fullsize ?? $0.thumb } + (still.map { [$0] } ?? [])
        }
    }

    private init(bluesky data: Data) throws {
        let post = try Self.decode(Thread.self, from: data).thread.post
        author = Bookmark.clean(post.author.displayName)
        handle = Bookmark.clean(post.author.handle)
        text = Bookmark.clean(post.record.text)
        date = post.record.createdAt
        avatar = post.author.avatar
        pictures = post.embed?.pictures ?? []
    }

    // MARK: Mastodon

    private struct Status: Decodable {
        struct Account: Decodable {
            let displayName: String?
            let acct: String?
            let avatarStatic: URL?
        }
        struct Attachment: Decodable {
            let type: String
            let url: URL?
            let previewUrl: URL?
        }

        let account: Account
        let content: String?
        let createdAt: Date?
        let spoilerText: String?
        let sensitive: Bool?
        let mediaAttachments: [Attachment]?
    }

    private init(mastodon data: Data) throws {
        let status = try Self.decode(Status.self, from: data)
        author = Bookmark.clean(status.account.displayName)
        handle = Bookmark.clean(status.account.acct)
        let words = [Bookmark.clean(status.spoilerText), Bookmark.clean(HTMLText.plain(status.content ?? ""))]
        text = Bookmark.clean(words.compactMap { $0 }.joined(separator: "\n"))
        date = status.createdAt
        avatar = status.account.avatarStatic
        // What its author hid stays unfetched.
        if status.sensitive != true {
            pictures = (status.mediaAttachments ?? []).compactMap {
                $0.type == "image" ? $0.url ?? $0.previewUrl : $0.previewUrl
            }
        }
    }

    private static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSON.decoder
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: data)
    }
}
