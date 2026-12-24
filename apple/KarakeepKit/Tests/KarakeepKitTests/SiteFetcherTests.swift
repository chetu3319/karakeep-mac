import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import KarakeepKit

private struct Refused: Error {}

private struct Page: LinkDetailsFetching {
    var answer: @Sendable () async throws -> LinkDetails = {
        LinkDetails(title: "Page title", picture: Data("page picture".utf8), icon: Data("page icon".utf8))
    }

    func fetch(_ url: URL) async throws -> LinkDetails { try await answer() }
}

private let failingPage = Page { throw Refused() }

private func fetcher(_ page: Page = Page()) -> SiteFetcher { SiteFetcher(session: .stubbed(), page: page) }

/// Replies by address, with 404 for the rest.
private func serve(_ replies: [String: String]) {
    StubURLProtocol.setHandler { request in
        let url = request.url!
        let body = replies["\(url.host()!)\(url.path())"]
        return stubResponse(url, status: body == nil ? 404 : 200, body: Data((body ?? "").utf8))
    }
}

private func query(_ name: String) -> String? {
    StubURLProtocol.requests.compactMap(\.url)
        .compactMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value }
        .first
}

private func png() -> Data {
    let data = NSMutableData()
    let context = CGContext(data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

private let youTube = URL(string: "https://youtu.be/abcDEF_-123")!
private let tweet = URL(string: "https://x.com/someone/status/20")!

private let tweetReply: String = {
    let quote = "<blockquote class=\"twitter-tweet\"><p lang=\"en\" dir=\"ltr\">Planting beans &amp; peas<br>today "
        + "<a href=\"https://t.co/a\">pic.twitter.com/a1</a></p>&mdash; Some One (@SomeOne) "
        + "<a href=\"https://twitter.com/SomeOne/status/20?ref_src=x\">March 21, 2006</a></blockquote>\n"
    let reply = ["author_name": "Some One", "author_url": "https://twitter.com/SomeOne", "html": quote]
    return String(decoding: try! JSONEncoder().encode(reply), as: UTF8.self)
}()

/// The stub protocol is shared, so these run within the serialized client suite.
extension ClientTests {
    @Test func aPlainPageIsAskedOfThePageReaderOnly() async throws {
        serve([:])
        let details = try await fetcher().fetch(URL(string: "https://example.test/a")!)
        #expect(details.title == "Page title" && details.post == nil && details.author == nil)
        #expect(StubURLProtocol.requests.isEmpty)
    }

    @Test(arguments: [
        ("https://youtu.be/abcDEF_-123", "www.youtube.com/oembed", "https://www.youtube.com/watch?v=abcDEF_-123"),
        ("https://vimeo.com/123", "vimeo.com/api/oembed.json", "https://vimeo.com/123"),
    ]) func aVideosTitleAndAuthorComeFromOEmbed(address: String, endpoint: String, watch: String) async throws {
        serve([endpoint: #"{"title":"Bean film","author_name":"Gardener"}"#])
        let details = try await fetcher().fetch(URL(string: address)!)
        #expect(details == LinkDetails(title: "Bean film", picture: Data("page picture".utf8),
                                       icon: Data("page icon".utf8), author: "Gardener"))
        #expect(query("url") == watch)
        #expect(StubURLProtocol.requests.first?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func eitherHalfLeavesTheOtherAndBothFailingThrows() async throws {
        serve([:])
        #expect(try await fetcher().fetch(youTube).title == "Page title")
        await #expect(throws: (any Error).self) { try await fetcher(failingPage).fetch(youTube) }
        serve(["www.youtube.com/oembed": #"{"title":"Bean film"}"#])
        let answer = try await fetcher(failingPage).fetch(youTube)
        #expect(answer.title == "Bean film" && answer.picture == nil && answer.isPartial)
    }

    @Test func aReplyOverAMegabyteIsRefused() async throws {
        serve(["www.youtube.com/oembed": #"{"title":"Big","x":"\#(String(repeating: "a", count: 1 << 20))"}"#])
        #expect(try await fetcher().fetch(youTube).title == "Page title")
    }

    @Test func cancellationPassesThrough() async {
        serve([:])
        let slow = Page { try await Task.sleep(for: .seconds(30)); return LinkDetails() }
        let task = Task { try await fetcher(slow).fetch(youTube) }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func aTweetsWordsComeFromOEmbed() async throws {
        serve(["publish.twitter.com/oembed": tweetReply])
        let details = try await fetcher().fetch(tweet)
        #expect(details.title == nil)
        #expect(details.post == PostDetails(author: "Some One", handle: "SomeOne", text: "Planting beans & peas\ntoday",
                                            date: Date(timeIntervalSince1970: 1_142_942_400),
                                            pictures: [Data("page picture".utf8)]))
        #expect(query("url") == "https://twitter.com/someone/status/20")
        #expect(query("omit_script") == "1" && query("dnt") == "true")
    }

    /// With no picture in the post, the page's icon is the author's photo; otherwise it is X's logo.
    @Test func aTweetWithoutAPictureHasItsAuthorsPhoto() async throws {
        serve(["publish.twitter.com/oembed": tweetReply])
        let post = try await fetcher(Page { LinkDetails(icon: Data("face".utf8)) }).fetch(tweet).post
        #expect(post?.avatar == Data("face".utf8) && post?.pictures == [])
    }

    @Test func aYouTubeVideosOwnPictureWins() async throws {
        serve(["i.ytimg.com/vi/abcDEF_-123/hqdefault.jpg": "small"])
        #expect(try await fetcher().fetch(youTube).picture == Data("small".utf8))
        serve(["i.ytimg.com/vi/abcDEF_-123/hqdefault.jpg": "small", "i.ytimg.com/vi/abcDEF_-123/maxresdefault.jpg": "large"])
        #expect(try await fetcher().fetch(youTube).picture == Data("large".utf8))
    }

    @Test(arguments: [("Moss Hill on Instagram", "Moss Hill"), ("Moss Hill (@moss) on Threads", "Moss Hill"), ("Login", nil)])
    func anAuthorNamedInTheTitle(title: String, author: String?) async throws {
        let post = try await fetcher(Page { LinkDetails(title: title) }).fetch(URL(string: "https://www.instagram.com/p/C1/")!).post
        #expect(post?.author == author)
    }

    @Test func aPostWhoseLookupFailsKeepsThePage() async throws {
        serve([:])
        let details = try await fetcher().fetch(tweet)
        #expect(details.title == "Page title" && details.post == nil)
    }

    @Test(arguments: ["images", "recordWithMedia"]) func aBlueskyPost(embed: String) async throws {
        let images = #""images":[{"thumb":"https://img.test/t1","fullsize":"https://img.test/1"},"#
            + #"{"thumb":"https://img.test/2"},{"thumb":"http://img.test/plain"},{"thumb":"https://img.test/gone"}]"#
        let view = embed == "images" ? #"{"$type":"app.bsky.embed.images#view",\#(images)}"#
            : #"{"$type":"app.bsky.embed.recordWithMedia#view","media":{"$type":"app.bsky.embed.images#view",\#(images)}}"#
        serve([
            "public.api.bsky.app/xrpc/app.bsky.feed.getPostThread": """
            {"thread":{"post":{"author":{"displayName":"Fern","handle":"fern.test","avatar":"https://img.test/me"},
            "record":{"text":"A new frond","createdAt":"2024-05-01T10:00:00.250Z"},"embed":\(view)}}}
            """,
            "img.test/me": "avatar", "img.test/1": "one", "img.test/2": "two", "img.test/plain": "plain",
        ])
        let details = try await fetcher().fetch(URL(string: "https://bsky.app/profile/did:plc:abc/post/3k")!)
        let post = try #require(details.post)
        #expect(details.title == nil && post.author == "Fern" && post.handle == "fern.test" && post.text == "A new frond")
        #expect(post.date?.timeIntervalSince1970 == 1_714_557_600.25)
        #expect(post.avatar == Data("avatar".utf8) && post.pictures == [Data("one".utf8), Data("two".utf8)])
        #expect(query("uri") == "at://did:plc:abc/app.bsky.feed.post/3k")
        #expect(query("depth") == "0" && query("parentHeight") == "0")
        #expect(!StubURLProtocol.requests.contains { $0.url?.scheme == "http" })
    }

    @Test func aBlueskyVideoGivesItsThumbnail() async throws {
        serve([
            "public.api.bsky.app/xrpc/app.bsky.feed.getPostThread": """
            {"thread":{"post":{"author":{"handle":"fern.test"},"record":{"text":"","createdAt":"2024-05-01T10:00:00Z"},
            "embed":{"$type":"app.bsky.embed.video#view","thumbnail":"https://img.test/v"}}}}
            """,
            "img.test/v": "still",
        ])
        let details = try await fetcher().fetch(URL(string: "https://bsky.app/profile/fern.test/post/3k")!)
        #expect(details.post?.pictures == [Data("still".utf8)] && details.post?.text == nil)
        #expect(details.title == "Page title")
    }

    @Test(arguments: [false, true]) func aMastodonPost(sensitive: Bool) async throws {
        let media = (1...6).map { #"{"type":"image","url":"https://img.test/\#($0)"}"# }
        serve([
            "social.test/api/v1/statuses/112233445566778899": """
            {"account":{"display_name":"Moss","acct":"moss","avatar_static":"https://img.test/me"},
            "content":"<p>Damp &amp; green</p><p>Still</p>","created_at":"2024-05-01T10:00:00.000Z",
            "spoiler_text":"Weather","sensitive":\(sensitive),
            "media_attachments":[{"type":"video","url":"https://img.test/film","preview_url":"https://img.test/0"},
            \(media.joined(separator: ","))]}
            """,
            "img.test/me": "avatar", "img.test/0": "0", "img.test/1": "1", "img.test/2": "2", "img.test/3": "3",
        ])
        let details = try await fetcher().fetch(URL(string: "https://social.test/@moss/112233445566778899")!)
        let post = try #require(details.post)
        #expect(post.author == "Moss" && post.handle == "moss" && post.text == "Weather\nDamp & green\n\nStill")
        #expect(post.avatar == Data("avatar".utf8))
        #expect(post.pictures == (sensitive ? [] : ["0", "1", "2", "3"].map { Data($0.utf8) }))
        #expect(StubURLProtocol.requests.count == (sensitive ? 2 : 6))
    }

    @Test(arguments: [
        ("https://www.instagram.com/p/C1/", false), ("https://www.threads.net/@moss/post/C1", true),
    ]) func instagramAndThreadsHaveNoLookup(address: String, hasAvatar: Bool) async throws {
        serve([:])
        let details = try await fetcher().fetch(URL(string: address)!)
        #expect(details.title == "Page title")
        #expect(details.post?.pictures == [Data("page picture".utf8)] && details.post?.text == nil)
        #expect(details.post?.avatar == (hasAvatar ? Data("page icon".utf8) : nil))
        #expect(StubURLProtocol.requests.isEmpty)
        await #expect(throws: Refused.self) { try await fetcher(failingPage).fetch(URL(string: address)!) }
    }

    @Test func anIconMustBeAnImage() async throws {
        let image = png()
        StubURLProtocol.setHandler { request in
            switch request.url!.lastPathComponent {
            case "ok": stubResponse(request.url!, body: image)
            case "missing": stubResponse(request.url!, status: 404, body: image)
            case "large": stubResponse(request.url!, body: image + Data(count: 1 << 20))
            case "empty": stubResponse(request.url!)
            default: stubResponse(request.url!, body: Data("<html></html>".utf8))
            }
        }
        #expect(try await fetcher().icon(at: URL(string: "https://example.test/ok")!) == image)
        for address in ["https://example.test/missing", "https://example.test/large", "https://example.test/empty",
                        "https://example.test/page", "file:///etc/hosts", "ftp://example.test/ok"] {
            await #expect(throws: (any Error).self, "\(address)") { try await fetcher().icon(at: URL(string: address)!) }
        }
    }

    @Test func anIconMayBeWrittenIntoItsAddress() async throws {
        let image = png()
        let plain = SiteFetcher(session: URLSession(configuration: .ephemeral), page: Page())
        #expect(try await plain.icon(at: URL(string: "data:image/png;base64,\(image.base64EncodedString())")!) == image)
    }
}
