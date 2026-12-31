import Foundation
import Testing
@testable import KarakeepKit

@Suite struct BookmarkDraftTests {
    @Test(arguments: ["A question about the paper", "  \n", "a@b.com", "ftp://example.com", "1.2.3"])
    func plainNotes(text: String) {
        #expect(BookmarkDraft(text: text).content == .note)
    }

    @Test(arguments: [
        ("example.com/page", "https://example.com/page", nil),
        ("https://example.org/a?to=https://example.com", "https://example.org/a?to=https://example.com", nil),
        ("See (https://example.org/a) for details.", "https://example.org/a", "See for details."),
        ("📝 Read this:\nhttps://example.com/a\n\nWhy?", "https://example.com/a", "📝 Read this:\n\nWhy?"),
        ("https://example.com/a\nRead this paper!", "https://example.com/a", "Read this paper!"),
        ("Read this paper — https://example.com/a", "https://example.com/a", "Read this paper"),
        ("Read https://example.com/a.", "https://example.com/a", "Read"),
        ("https://example.com/a\n\n  Follow up\n  Later", "https://example.com/a", "Follow up\n  Later"),
    ] as [(String, String, String?)])
    func singleLink(text: String, address: String, note: String?) throws {
        let draft = BookmarkDraft(text: text)
        let url = try #require(URL(string: address))
        #expect(draft.content == .link(url, note: note))
        #expect(draft.text == text)
    }

    @Test func editingReclassifiesWithoutLosingTheOriginalText() {
        var draft = BookmarkDraft(text: "Read this")
        #expect(draft.content == .note)
        draft.text += "\nexample.com"
        #expect(draft.url?.absoluteString == "https://example.com")
        draft.text += "\nexample.org"
        #expect(draft.content == .multipleLinks)
        #expect(draft.text == "Read this\nexample.com\nexample.org")
        draft.text = "https://a.test https://a.test"
        #expect(draft.content == .multipleLinks)
        draft.text = "https://example.com,https://example.org"
        #expect(draft.content == .multipleLinks)
    }
}

@Suite struct LinkAddressTests {
    @Test(arguments: [
        ("example.com/page", "https://example.com/page"), ("  example.com\n", "https://example.com"),
        ("http://example.com", "http://example.com"), ("HTTPS://Example.com/a?b=1#c", "HTTPS://Example.com/a?b=1#c"),
        ("https://user@example.com", "https://user@example.com"), ("localhost:3000/x", "https://localhost:3000/x"),
        ("192.168.1.2/a", "https://192.168.1.2/a"), ("http://[::1]:8080", "http://[::1]:8080"),
        // An address inside an address is not a scheme.
        ("web.example.org/web/http://old.test", "https://web.example.org/web/http://old.test"),
    ]) func accepted(text: String, url: String) {
        #expect(LinkAddress.url(from: text)?.absoluteString == url)
    }

    @Test(arguments: [
        "", "   ", "hello", "hello.", ".com", "two words.com", "https://exa mple.com", "example.com/a b",
        "mailto:a@b.com", "a@b.com", "user:pass@example.com", "ftp://example.com", "file:///etc/hosts",
        "javascript:alert(1)", "https://", "https:///path", "tel:123456", "http://intranet",
    ]) func refused(text: String) {
        #expect(LinkAddress.url(from: text) == nil)
    }
}

private func makeClient() throws -> KarakeepClient {
    KarakeepClient(address: try ServerAddress.parse("https://h"), apiKey: "kk-test-secret", session: .stubbed())
}

private func respond(status: Int = 200, contentType: String = "application/json", body: String = "") {
    StubURLProtocol.setHandler { request in
        stubResponse(request.url!, status: status, contentType: contentType, body: Data(body.utf8))
    }
}

private func reply(_ more: String = "") -> String {
    """
    {"id":"bm1","createdAt":"2026-03-01T10:00:00Z","taggingStatus":"pending",\
    "content":{"type":"link","url":"https://example.com/a","crawlStatus":"pending"}\(more)}
    """
}

/// The stub protocol is shared, so these run within the serialized client suite.
extension ClientTests {
    @Test func attachingTextPatchesOnlyTheBookmarksNote() async throws {
        respond(status: 200, body: reply())
        try await makeClient().updateBookmark(id: "bm1", BookmarkChange(note: "Read again"))
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.httpMethod == "PATCH")
        #expect(request.url?.absoluteString == "https://h/api/v1/bookmarks/bm1")
        #expect(try sentBody() as NSDictionary == ["note": "Read again"])
    }

    @Test(arguments: ["  Reading notes  ", "  "])
    func addingANotePostsPlainTextAndAnOptionalTitle(title: String) async throws {
        let text = "First line\n\n  Second line — α"
        respond(status: 201, body: """
            {"id":"n1","createdAt":"2026-03-01T10:00:00Z",
             "content":{"type":"text","text":"First line\\n\\n  Second line — α"}}
            """)
        let note = try await makeClient().addNote(text: text, title: title)
        #expect(note.content == .text(TextContent(text: text)))
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://h/api/v1/bookmarks")
        var expected = ["type": "text", "text": text]
        if title != "  " { expected["title"] = "Reading notes" }
        #expect(try sentBody() as NSDictionary == expected as NSDictionary)
    }

    @Test func addingPostsOnlyTypeAndURL() async throws {
        respond(status: 201, body: reply())
        let added = try await makeClient().addLink(URL(string: "https://example.com/a")!)
        #expect(added.bookmark.id == "bm1" && added.bookmark.taggingStatus == "pending")
        #expect(!added.alreadyExisted)
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://h/api/v1/bookmarks")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(try sentBody() as NSDictionary == ["type": "link", "url": "https://example.com/a"])
    }

    @Test func aLinkAlreadyThereSaysSo() async throws {
        respond(status: 200, body: reply(#","alreadyExists":true"#))
        #expect(try await makeClient().addLink(URL(string: "https://example.com/a")!).alreadyExisted)
    }

    @Test func puttingInAListTakesAnEmptyReply() async throws {
        respond(status: 204, contentType: "")
        try await makeClient().addBookmark(id: "bm/1", toList: "l 1")
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.absoluteString == "https://h/api/v1/lists/l%201/bookmarks/bm%2F1")
    }

    @Test func addingWithAKeyThatMayNotIsUnauthorized() async throws {
        respond(status: 401)
        let client = try makeClient()
        await #expect(throws: KarakeepError.unauthorized) { try await client.addLink(URL(string: "https://a.test")!) }
        await #expect(throws: KarakeepError.unauthorized) { try await client.addBookmark(id: "b", toList: "l") }
    }

    @Test func asksWhetherAnAddressIsSaved() async throws {
        respond(body: #"{"bookmarkId":"b1"}"#)
        let client = try makeClient()
        #expect(try await client.savedBookmark(at: URL(string: "https://a.test/x?y=1&z=2")!) == "b1")
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.url?.absoluteString == "https://h/api/v1/bookmarks/check-url?url=https%3A%2F%2Fa.test%2Fx%3Fy%3D1%26z%3D2")
        respond(body: #"{"bookmarkId":null}"#)
        #expect(try await client.savedBookmark(at: URL(string: "https://a.test")!) == nil)
    }
}
