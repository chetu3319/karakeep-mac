import Foundation
import Testing
@testable import KarakeepKit

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}


@Suite struct ModelDecodingTests {
    @Test func userDecodes() throws {
        let user = try JSON.decoder.decode(User.self, from: fixture("user"))
        #expect(user.name == "Ada Example")
        #expect(user.email == "ada@example.test")
        #expect(user.displayName == "Ada Example")
    }

    private func link(_ fields: String) throws -> LinkContent {
        let json = #"{"type":"link","url":"https://example.test/a"\#(fields)}"#
        return try JSON.decoder.decode(LinkContent.self, from: Data(json.utf8))
    }

    @Test func datePublishedDecodes() throws {
        #expect(try link(#","datePublished":"2026-03-01T10:00:00.000Z""#).datePublished
            == Date(timeIntervalSince1970: 1_772_359_200))
    }

    @Test func badOrMissingDatePublishedIsNil() throws {
        for fields in [#","datePublished":"last Tuesday""#, #","datePublished":"""#,
                       #","datePublished":12"#, #","datePublished":null"#, ""] {
            #expect(try link(fields).datePublished == nil, "\(fields)")
        }
    }

    @Test func kindOfEveryContent() {
        let url = URL(string: "https://example.test/a")!
        func kind(_ content: BookmarkContent) -> Bookmark.Kind {
            Bookmark(id: "1", createdAt: .now, content: content).kind
        }
        #expect(kind(.link(LinkContent(url: url))) == .link)
        #expect(kind(.link(LinkContent(url: url, author: "Ada"))) == .article)
        #expect(kind(.link(LinkContent(url: url, datePublished: .now))) == .article)
        #expect(kind(.link(LinkContent(url: url, author: " \n "))) == .link)
        #expect(kind(.text(TextContent(text: "n"))) == .note)
        #expect(kind(.asset(AssetContent(assetType: "pdf", assetId: "a"))) == .pdf)
        #expect(kind(.asset(AssetContent(assetType: "image", assetId: "a"))) == .image)
        #expect(kind(.asset(AssetContent(assetType: "audio", assetId: "a"))) == .file)
        #expect(kind(.unknown(type: "video")) == .file)
    }

    @Test func kindLabelsAndSymbols() {
        let kinds: [Bookmark.Kind] = [.article, .link, .pdf, .image, .file, .note]
        #expect(kinds.map(\.label) == ["Article", "Link", "PDF", "Image", "File", "Note"])
        #expect(kinds.map(\.systemImage) == ["newspaper", "link", "doc.richtext", "photo", "doc", "note.text"])
    }

    @Test func userNullNameFallsBack() throws {
        let user = try JSON.decoder.decode(User.self, from: fixture("user-null-name"))
        #expect(user.name == nil)
        #expect(user.displayName == "grace@example.test")
    }

    @Test func bookmarkContentKinds() throws {
        let page = try JSON.decoder.decode(BookmarksEnvelope.self, from: fixture("bookmarks-page"))
        #expect(page.bookmarks.count == 4)
        #expect(page.nextCursor == "abc_2026-01-01T00:00:00.000Z")
        guard case .link(let link) = page.bookmarks[0].content else { Issue.record("expected link"); return }
        #expect(link.url.absoluteString == "https://example.test/article")
        #expect(link.imageAssetId == "asset_img")
        guard case .text(let text) = page.bookmarks[1].content else { Issue.record("expected text"); return }
        #expect(text.text == "Just a note to self.")
        guard case .asset(let asset) = page.bookmarks[2].content else { Issue.record("expected asset"); return }
        #expect(asset.assetId == "asset_pdf")
        #expect(page.bookmarks[3].content == .unknown(type: "video"))
        #expect(page.bookmarks[0].tags == [TagRef(id: "tag_1", name: "swift")])
    }

    @Test func nullTitleIsNil() throws {
        let page = try JSON.decoder.decode(BookmarksEnvelope.self, from: fixture("bookmarks-page"))
        #expect(page.bookmarks[1].title == nil)
        #expect(page.bookmarks[0].title == "A linked article")
    }

    @Test func fractionalAndPlainDatesDecode() throws {
        let page = try JSON.decoder.decode(BookmarksEnvelope.self, from: fixture("bookmarks-page"))
        let plain = page.bookmarks[0].createdAt
        let fractional = page.bookmarks[1].createdAt
        #expect(plain == Date(timeIntervalSince1970: 1_772_359_200))
        #expect(abs(fractional.timeIntervalSince(plain) - 0.123) < 0.001)
    }

    @Test func bareBookmarkDecodesWithExtraFields() throws {
        let bookmark = try JSON.decoder.decode(Bookmark.self, from: fixture("bookmark"))
        #expect(bookmark.id == "bm_single")
        #expect(bookmark.assets.isEmpty)
    }

    @Test func unknownHighlightColorIsYellow() throws {
        let env = try JSON.decoder.decode(HighlightsEnvelope.self, from: fixture("highlights"))
        #expect(env.highlights.map(\.color) == [.yellow, .blue, .yellow])
        #expect(env.highlights[2].createdAt == nil)
        #expect(env.highlights[1].createdAt != nil)
    }

    @Test func tagWithoutCountDecodes() throws {
        let env = try JSON.decoder.decode(TagsEnvelope.self, from: fixture("tags-page"))
        #expect(env.tags[0].numBookmarks == 12)
        #expect(env.tags[1].numBookmarks == nil)
    }

    @Test func listsDecodeAsTree() throws {
        let env = try JSON.decoder.decode(ListsEnvelope.self, from: fixture("lists"))
        #expect(env.lists[1].parentId == "list_1")
        #expect(env.lists[1].query == "#swift")
    }

    @Test func emptyOrMalformedFaviconDecodesAsNil() throws {
        for favicon in ["\"\"", "\"http://exa mple\"", "null", "42"] {
            let json = """
            {"type":"link","url":"https://example.test/a","favicon":\(favicon)}
            """
            let content = try JSON.decoder.decode(BookmarkContent.self, from: Data(json.utf8))
            guard case .link(let link) = content else { Issue.record("expected link"); return }
            #expect(link.favicon == nil)
            #expect(link.url.absoluteString == "https://example.test/a")
        }
    }

    /// Under a title in the list: the site, or else what it is.
    @Test func aBookmarkSaysWhereItIsFromOrWhatItIs() {
        func origin(_ content: BookmarkContent) -> String { Bookmark(id: "b", createdAt: .now, content: content).origin }
        func file(_ name: String?) -> String { origin(.asset(AssetContent(assetType: "other", assetId: "a", fileName: name))) }
        #expect(origin(.link(LinkContent(url: URL(string: "https://www.example.com/a")!))) == "example.com")
        #expect(origin(.text(TextContent(text: "Words"))) == "Note")
        #expect(origin(.asset(AssetContent(assetType: "image", assetId: "a", fileName: "a.png"))) == "Image")
        #expect(origin(.asset(AssetContent(assetType: "pdf", assetId: "a", fileName: "a.pdf"))) == "PDF")
        #expect(file("letters.epub") == "epub")
        #expect(file("letters") == "File")
        #expect(file("Mr. Something else") == "File")
        #expect(file(nil) == "File")
    }
}
