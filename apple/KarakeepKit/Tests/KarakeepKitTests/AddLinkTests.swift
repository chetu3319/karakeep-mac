import Foundation
import Testing
@testable import KarakeepKit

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
}
