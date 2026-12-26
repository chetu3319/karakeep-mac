import Foundation
import Testing
@testable import KarakeepKit

private let testKey = "kk-test-secret"

private func makeClient() throws -> KarakeepClient {
    KarakeepClient(address: try ServerAddress.parse("https://h"), apiKey: testKey, session: .stubbed())
}

private func respond(status: Int = 200, contentType: String = "application/json", body: String = "") {
    StubURLProtocol.setHandler { request in
        stubResponse(request.url!, status: status, contentType: contentType, body: Data(body.utf8))
    }
}

private let stored = """
    {"id":"hl/1","bookmarkId":"b","startOffset":1,"endOffset":4,"color":"green","text":"abc","note":"n",\
    "prefix":"before","createdAt":"2026-03-01T10:00:00Z"}
    """

/// The body of the one request made, as JSON. A URLProtocol sees it as a stream.
func sentBody() throws -> [String: Any] {
    let request = try #require(StubURLProtocol.requests.first)
    let stream = try #require(request.httpBodyStream)
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while case let read = stream.read(&buffer, maxLength: buffer.count), read > 0 { data.append(buffer, count: read) }
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

/// The stub protocol is shared, so these run within the serialized client suite.
extension ClientTests {
    @Test func createPostsEveryKeyTheServerNeeds() async throws {
        respond(status: 201, body: stored)
        let made = try await makeClient().createHighlight(
            NewHighlight(bookmarkId: "b", startOffset: 1, endOffset: 4, color: .green, text: "abc", note: nil))
        #expect(made.id == "hl/1" && made.prefix == "before" && made.suffix == nil)
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://h/api/v1/highlights")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(testKey)")
        let body = try sentBody()
        #expect(Set(body.keys) == ["bookmarkId", "startOffset", "endOffset", "color", "text", "note"])
        #expect(body["note"] is NSNull)
        #expect(body["color"] as? String == "green")
        #expect(body["startOffset"] as? Int == 1)
    }

    @Test func createSendsContextWhenThereIsSome() async throws {
        respond(status: 201, body: stored)
        _ = try await makeClient().createHighlight(NewHighlight(
            bookmarkId: "b", startOffset: 1, endOffset: 4, color: .yellow, text: nil, note: "n", prefix: "p", suffix: "s"))
        let body = try sentBody()
        #expect(body["prefix"] as? String == "p" && body["suffix"] as? String == "s")
        #expect(body["text"] is NSNull)
    }

    @Test(arguments: [
        (HighlightChange(color: .blue), #"{"color":"blue"}"#),
        (HighlightChange(note: .some("hello")), #"{"note":"hello"}"#),
        (HighlightChange(note: .some(nil)), #"{"note":null}"#),
        (HighlightChange(color: .red, note: .some(nil)), #"{"color":"red","note":null}"#),
    ]) func patchSendsOnlyWhatChanged(change: HighlightChange, json: String) async throws {
        respond(body: stored)
        _ = try await makeClient().updateHighlight(id: "hl/1", change)
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.httpMethod == "PATCH")
        #expect(request.url?.absoluteString == "https://h/api/v1/highlights/hl%2F1")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let expected = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary)
        #expect(try sentBody() as NSDictionary == expected)
    }

    @Test(arguments: [200, 404]) func deleteSucceedsWhenItIsGone(status: Int) async throws {
        respond(status: status, body: stored)
        try await makeClient().deleteHighlight(id: "hl/1")
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.absoluteString == "https://h/api/v1/highlights/hl%2F1")
    }

    @Test(arguments: [(401, "application/json", KarakeepError.unauthorized),
                      (500, "application/json", .server(status: 500)),
                      (200, "text/html", .notKarakeep)])
    func writeFailures(status: Int, contentType: String, expected: KarakeepError) async throws {
        respond(status: status, contentType: contentType, body: "<html></html>")
        let client = try makeClient()
        await #expect(throws: expected) { try await client.updateHighlight(id: "x", HighlightChange(color: .red)) }
        await #expect(throws: expected) {
            try await client.createHighlight(
                NewHighlight(bookmarkId: "b", startOffset: 0, endOffset: 1, color: .red, text: "a", note: nil))
        }
        if status != 200 {
            await #expect(throws: expected) { try await client.deleteHighlight(id: "x") }
        }
    }

    @Test func pdfsMayBeLargerThanPictures() async throws {
        let size = 30 * 1024 * 1024 + 1
        StubURLProtocol.setHandler { request in
            stubResponse(request.url!, contentType: "application/pdf", body: Data(count: size))
        }
        #expect(try await makeClient().pdfData(id: "a/1").count == size)
        #expect(StubURLProtocol.requests.first?.url?.absoluteString == "https://h/api/assets/a%2F1")
    }

    @Test func aPDFOver200MBSaysSo() async throws {
        StubURLProtocol.setHandler { request in
            stubResponse(request.url!, contentType: "application/pdf", body: Data(count: 200 * 1024 * 1024 + 1))
        }
        let client = try makeClient()
        await #expect(throws: KarakeepError.tooLarge) { try await client.pdfData(id: "a") }
        #expect(!KarakeepError.tooLarge.message.isEmpty)
    }

    @Test func pdfFailures() async throws {
        let client = try makeClient()
        respond(status: 404)
        await #expect(throws: KarakeepError.server(status: 404)) { try await client.pdfData(id: "a") }
        respond(contentType: "text/html", body: "<html></html>")
        await #expect(throws: KarakeepError.notKarakeep) { try await client.pdfData(id: "a") }
        StubURLProtocol.setHandler { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: KarakeepError.unreachable) { try await client.pdfData(id: "a") }
    }
}

extension ClientTests {
    @Test(arguments: [204, 404]) func deletingABookmarkSucceedsWhenItIsGone(status: Int) async throws {
        respond(status: status, contentType: "")
        try await makeClient().deleteBookmark(id: "bm/1")
        let request = try #require(StubURLProtocol.requests.first)
        #expect(StubURLProtocol.requests.count == 1)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.absoluteString == "https://h/api/v1/bookmarks/bm%2F1")
    }

    @Test(arguments: [(401, KarakeepError.unauthorized), (500, .server(status: 500))])
    func deletingABookmarkCanFail(status: Int, expected: KarakeepError) async throws {
        respond(status: status)
        let client = try makeClient()
        await #expect(throws: expected) { try await client.deleteBookmark(id: "x") }
    }
}
