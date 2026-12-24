import Foundation
import Testing
@testable import KarakeepKit

private func video(_ address: String) -> VideoLink? { URL(string: address).flatMap(VideoLink.init) }
private func post(_ address: String) -> PostLink? { URL(string: address).flatMap(PostLink.init) }

@Suite struct VideoLinkTests {
    @Test(arguments: [
        "https://www.youtube.com/watch?v=abcDEF_-123", "http://youtube.com/watch?list=x&v=abcDEF_-123",
        "https://m.youtube.com/watch?v=abcDEF_-123", "https://music.youtube.com/watch?v=abcDEF_-123",
        "https://youtu.be/abcDEF_-123?si=x", "https://www.youtube.com/live/abcDEF_-123",
        "https://www.youtube-nocookie.com/embed/abcDEF_-123", "https://youtube-nocookie.com/embed/abcDEF_-123",
        "https://WWW.YouTube.com/v/abcDEF_-123",
    ]) func youTube(address: String) throws {
        let link = try #require(video(address))
        #expect(link.site == .youTube && link.id == "abcDEF_-123" && !link.isUpright && link.start == nil)
    }

    @Test func shortsAreUpright() {
        #expect(video("https://www.youtube.com/shorts/abcDEF_-123")?.isUpright == true)
    }

    @Test(arguments: [
        ("t=90", 90), ("t=90s", 90), ("t=1h2m3s", 3723), ("start=45", 45), ("t=2m", 120),
        ("t=0", nil), ("t=soon", nil), ("t=", nil), ("t=1s2h", nil), ("t=99999999999999999999", nil),
    ] as [(String, Int?)]) func starts(query: String, seconds: Int?) {
        #expect(video("https://youtu.be/abcDEF_-123?\(query)")?.start == seconds)
    }

    @Test(arguments: [
        ("https://vimeo.com/123456", nil, nil), ("https://www.vimeo.com/123456/0af9", "0af9", nil),
        ("https://vimeo.com/channels/staffpicks/123456", nil, nil), ("https://player.vimeo.com/video/123456?h=ab12", "ab12", nil),
        ("https://vimeo.com/123456#t=90s", nil, 90),
    ] as [(String, String?, Int?)]) func vimeo(address: String, hash: String?, start: Int?) throws {
        let link = try #require(video(address))
        #expect(link.site == .vimeo && link.id == "123456" && link.hash == hash && link.start == start)
    }

    @Test(arguments: [
        "https://www.youtube.com/@someone", "https://www.youtube.com/channel/UCabcDEF_-123",
        "https://www.youtube.com/playlist?list=PL1", "https://www.youtube.com/results?search_query=abcDEF_-123",
        "https://www.youtube.com/shorts", "https://www.youtube.com/watch?v=short", "https://youtu.be/abcDEF_-1234",
        "https://notyoutube.com/watch?v=abcDEF_-123", "https://youtube.com.evil.test/watch?v=abcDEF_-123",
        "ftp://youtube.com/watch?v=abcDEF_-123", "https://vimeo.com/about", "https://vimeo.com/123456/settings",
        "https://vimeo.com/user/123456", "https://player.vimeo.com/123456", "https://notvimeo.com/123456",
    ]) func notAVideo(address: String) { #expect(video(address) == nil) }

    @Test func addresses() throws {
        let youTube = try #require(video("https://youtu.be/abcDEF_-123?t=5"))
        #expect(youTube.playerURL.absoluteString
            == "https://www.youtube-nocookie.com/embed/abcDEF_-123?autoplay=1&playsinline=1&rel=0&start=5")
        #expect(youTube.pageURL.absoluteString == "https://www.youtube.com/watch?v=abcDEF_-123")
        let vimeo = try #require(video("https://vimeo.com/123/ab12#t=7s"))
        #expect(vimeo.playerURL.absoluteString == "https://player.vimeo.com/video/123?autoplay=1&dnt=1&h=ab12#t=7s")
        #expect(vimeo.pageURL.absoluteString == "https://vimeo.com/123/ab12")
        #expect(video("https://vimeo.com/123")?.playerURL.absoluteString == "https://player.vimeo.com/video/123?autoplay=1&dnt=1")
    }
}

@Suite struct PostLinkTests {
    @Test(arguments: [
        ("https://x.com/someone/status/20", PostLink.Site.x, "someone", "20"),
        ("https://www.twitter.com/someone/statuses/20", .x, "someone", "20"),
        ("https://mobile.x.com/someone/status/20/photo/1?s=2", .x, "someone", "20"),
        ("https://x.com/i/web/status/20", .x, nil, "20"), ("https://x.com/i/status/20", .x, nil, "20"),
        ("https://bsky.app/profile/a.bsky.social/post/3kabc", .bluesky, "a.bsky.social", "3kabc"),
        ("https://bsky.app/profile/did:plc:xyz/post/3kabc", .bluesky, nil, "3kabc"),
        ("https://www.instagram.com/p/C1_a-b/", .instagram, nil, "C1_a-b"),
        ("https://instagram.com/reel/C1", .instagram, nil, "C1"), ("https://instagram.com/reels/C1", .instagram, nil, "C1"),
        ("https://instagram.com/someone/tv/C1", .instagram, "someone", "C1"),
        ("https://www.threads.net/@some.one/post/C1", .threads, "some.one", "C1"),
        ("https://threads.com/@someone/post/C1", .threads, "someone", "C1"),
        ("https://mastodon.example/@someone/112233445566778899", .mastodon, "someone", "112233445566778899"),
        ("https://social.test/@a@other.example/112233445566778899", .mastodon, "a@other.example", "112233445566778899"),
    ] as [(String, PostLink.Site, String?, String)]) func posts(address: String, site: PostLink.Site, handle: String?,
                                                              id: String) throws {
        let link = try #require(post(address))
        #expect(link.site == site && link.handle == handle && link.id == id && link.url.absoluteString == address)
    }

    @Test(arguments: [
        "https://x.com/someone", "https://x.com/someone/status/abc", "https://x.com/someone/status/20/likes",
        "https://notx.com/someone/status/20", "https://x.com.evil.test/someone/status/20", "ftp://x.com/someone/status/20",
        "https://bsky.app/profile/a.bsky.social", "https://notbsky.app/profile/a/post/1", "https://instagram.com/someone",
        "https://threads.net/@someone", "https://threads.net/@someone/112233445566778899",
        "http://mastodon.example/@someone/112233445566778899", "https://mastodon.example/@someone/2024",
        "https://mastodon.example/@someone/112233445566778899/embed", "https://medium.com/@someone/a-story-112233445566778899",
        "https://x.com/@someone/112233445566778899",
    ]) func notAPost(address: String) { #expect(post(address) == nil) }

    @Test func onlyLinkBookmarksHaveThem() {
        func link(_ address: String) -> Bookmark {
            Bookmark(id: "b", createdAt: .now, content: .link(LinkContent(url: URL(string: address)!)))
        }
        #expect(link("https://youtu.be/abcDEF_-123").video?.site == .youTube)
        #expect(link("https://x.com/a/status/1").post?.site == .x)
        let note = Bookmark(id: "b", createdAt: .now, content: .text(TextContent(text: "https://youtu.be/abcDEF_-123")))
        #expect(note.video == nil && note.post == nil)
    }
}

@Suite struct HTMLTextTests {
    @Test(arguments: [
        ("<p>One</p><p>Two<br>Three<br />Four</p>", "One\n\nTwo\nThree\nFour"),
        ("<a href=\"x\"><span class=\"invisible\">https://</span>a.test</a>  and\n more", "https://a.test and more"),
        ("a<script>bad()</script><STYLE type=x>p{}</STYLE>b<!-- c -->", "ab"),
        ("&lt;b&gt; &amp; &quot;q&quot; &apos;a&apos; &mdash;&ndash;&hellip;", "<b> & \"q\" 'a' —–…"),
        ("&#65;&#x42;&#X43; a&nbsp;b &amp;lt; &unknown; &#1114112;", "ABC a\u{A0}b &lt; &unknown; &#1114112;"),
        ("1 < 2", "1 < 2"), ("<script>never closed", ""),
    ]) func plain(html: String, text: String) { #expect(HTMLText.plain(html) == text) }
}
