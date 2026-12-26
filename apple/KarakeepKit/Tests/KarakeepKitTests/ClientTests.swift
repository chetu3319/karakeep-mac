import Foundation
import Testing
@testable import KarakeepKit

private let testKey = "kk-test-secret"

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

private func makeClient() throws -> KarakeepClient {
    KarakeepClient(address: try ServerAddress.parse("https://h"), apiKey: testKey, session: .stubbed())
}

private func respond(status: Int = 200, contentType: String = "application/json", body: Data = Data()) {
    StubURLProtocol.setHandler { request in
        stubResponse(request.url!, status: status, contentType: contentType, body: body)
    }
}

enum ClientFailure: CaseIterable, CustomTestStringConvertible {
    case unauthorized401, forbidden403, missingMe404, htmlBody, server500, offline, badJSON

    var testDescription: String { "\(self)" }

    var expected: KarakeepError {
        switch self {
        case .unauthorized401, .forbidden403: .unauthorized
        case .missingMe404, .htmlBody: .notKarakeep
        case .server500: .server(status: 500)
        case .offline: .unreachable
        case .badJSON: .decoding
        }
    }

    func arm() {
        switch self {
        case .unauthorized401: respond(status: 401)
        case .forbidden403: respond(status: 403)
        case .missingMe404: respond(status: 404)
        case .htmlBody: respond(contentType: "text/html", body: Data("<html></html>".utf8))
        case .server500: respond(status: 500)
        case .offline:
            StubURLProtocol.setHandler { _ in throw URLError(.notConnectedToInternet) }
        case .badJSON: respond(body: Data("{not json".utf8))
        }
    }
}

@Suite(.serialized) struct ClientTests {
    @Test func requestShape() async throws {
        respond(body: try fixture("user"))
        let user = try await makeClient().me()
        #expect(user.id == "user_1")
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "https://h/api/v1/users/me")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(testKey)")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.timeoutInterval == 30)
    }

    @Test func assetDataIsAnAuthorisedGet() async throws {
        let bytes = Data([0x89, 0x50, 0x4E, 0x47, 0, 1, 2])
        respond(contentType: "image/png", body: bytes)
        #expect(try await makeClient().assetData(id: "a/1") == bytes)
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "https://h/api/assets/a%2F1")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(testKey)")
    }

    @Test(arguments: [(401, "application/json", KarakeepError.unauthorized),
                      (404, "application/json", .server(status: 404)),
                      (200, "text/html; charset=utf-8", .notKarakeep)])
    func assetDataFailures(status: Int, contentType: String, expected: KarakeepError) async throws {
        respond(status: status, contentType: contentType, body: Data("<html></html>".utf8))
        let client = try makeClient()
        await #expect(throws: expected) { try await client.assetData(id: "a") }
    }

    @Test func assetDataRefusesMoreThan30MB() async throws {
        respond(contentType: "image/png", body: Data(count: 30 * 1024 * 1024 + 1))
        let client = try makeClient()
        await #expect(throws: KarakeepError.decoding) { try await client.assetData(id: "a") }
    }

    @Test func paging() async throws {
        respond(body: try fixture("bookmarks-page"))
        let page = try await makeClient().bookmarks(cursor: "c1", limit: 10, archived: false)
        let query = try #require(StubURLProtocol.requests.first?.url?.query)
        #expect(query.contains("cursor=c1"))
        #expect(query.contains("limit=10"))
        #expect(query.contains("archived=false"))
        #expect(page.items.count == 4)
        #expect(page.nextCursor == "abc_2026-01-01T00:00:00.000Z")
    }

    @Test func listAndTagPaths() async throws {
        let client = try makeClient()
        respond(body: try fixture("bookmarks-page"))
        _ = try await client.bookmarks(inList: "L")
        _ = try await client.bookmarks(withTag: "T")
        _ = try await client.search(query: "a b+c")
        let urls = StubURLProtocol.requests.compactMap(\.url)
        #expect(urls[0].path == "/api/v1/lists/L/bookmarks")
        #expect(urls[1].path == "/api/v1/tags/T/bookmarks")
        #expect(urls[2].path == "/api/v1/bookmarks/search")
        #expect(urls[2].absoluteString.contains("q=a%20b%2Bc"))
        respond(body: try fixture("highlights"))
        _ = try await client.highlights(forBookmark: "B")
        #expect(StubURLProtocol.requests.last?.url?.path == "/api/v1/bookmarks/B/highlights")
        respond(body: try fixture("lists"))
        _ = try await client.lists()
        #expect(StubURLProtocol.requests.last?.url?.path == "/api/v1/lists")
        respond(body: try fixture("bookmark"))
        _ = try await client.bookmark(id: "bm 1")
        #expect(StubURLProtocol.requests.last?.url?.absoluteString == "https://h/api/v1/bookmarks/bm%201")
    }

    @Test func searchQueryIsPercentEncoded() async throws {
        respond(body: try fixture("bookmarks-page"))
        _ = try await makeClient().search(query: "a b")
        #expect(StubURLProtocol.requests.first?.url?.absoluteString.contains("/api/v1/bookmarks/search?q=a%20b") == true)
    }

    @Test func tagsFollowCursor() async throws {
        let first = try fixture("tags-page-1")
        let second = try fixture("tags-page")
        StubURLProtocol.setHandler { request in
            let hasCursor = request.url?.query?.contains("cursor=tag_cursor_2") == true
            return stubResponse(request.url!, body: hasCursor ? second : first)
        }
        let tags = try await makeClient().tags()
        #expect(tags.map(\.id) == ["tag_0", "tag_1", "tag_2"])
        #expect(StubURLProtocol.requests.count == 2)
    }

    @Test func assetRequestIsAuthorised() throws {
        let request = try makeClient().assetRequest(id: "X")
        #expect(request.url?.absoluteString == "https://h/api/assets/X")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(testKey)")
    }

    @Test(arguments: ClientFailure.allCases)
    func errorMapping(failure: ClientFailure) async throws {
        failure.arm()
        await #expect(throws: failure.expected) { try await makeClient().me() }
    }

    @Test(arguments: ClientFailure.allCases)
    func errorsNeverContainKey(failure: ClientFailure) async throws {
        failure.arm()
        do {
            _ = try await makeClient().me()
            Issue.record("expected failure")
        } catch {
            #expect(!String(describing: error).contains(testKey))
            let known = try #require(error as? KarakeepError)
            #expect(!known.message.contains(testKey))
            #expect(!error.localizedDescription.contains(testKey))
        }
    }

    private func issueKey() async throws -> IssuedKey {
        try await PasswordSignIn.issueKey(at: ServerAddress.parse("https://h"), email: "a@example.com", password: "pass-word",
                                          keyName: "Karakeep for Mac (abc)", session: .stubbed())
    }

    @Test func passwordIsTradedForAKey() async throws {
        respond(body: Data(#"{"result":{"data":{"json":{"id":"k1","name":"n","key":"\#(testKey)","createdAt":"2026-01-01T00:00:00.000Z","scopes":["full"]},"meta":{"values":{"createdAt":["Date"]}}}}}"#.utf8))
        let issued = try await issueKey()
        #expect(issued.id == "k1" && issued.key == testKey)
        #expect(!"\(issued) \(String(reflecting: issued))".contains(testKey))
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://h/api/trpc/apiKeys.exchange")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let stream = try #require(request.httpBodyStream)
        stream.open()
        defer { stream.close() }
        let body = try #require(try JSONSerialization.jsonObject(with: stream) as? [String: [String: String]])
        #expect(body == ["json": ["email": "a@example.com", "password": "pass-word", "keyName": "Karakeep for Mac (abc)"]])
    }

    @Test(arguments: [(401, KarakeepError.wrongPassword), (403, .passwordRefused), (429, .tooManyTries), (404, .notKarakeep),
                      (308, .notKarakeep), (500, .server(status: 500))])
    func passwordFailures(status: Int, expected: KarakeepError) async {
        respond(status: status, body: Data("{}".utf8))
        await #expect(throws: expected) { try await issueKey() }
    }

    @Test func passwordRedirectIsNotFollowed() async throws {
        let start = URL(string: "https://h/api")!
        let reply = try #require(HTTPURLResponse(url: start, statusCode: 307, httpVersion: nil, headerFields: nil))
        let session = URLSession.stubbed()
        let next = await NoRedirects().urlSession(session, task: session.dataTask(with: start), willPerformHTTPRedirection: reply,
                                                  newRequest: URLRequest(url: URL(string: "https://elsewhere")!))
        #expect(next == nil)
    }

    @Test func revokeSendsTheIDWithTheKey() async throws {
        respond(body: Data(#"{"result":{"data":{"json":null}}}"#.utf8))
        try await makeClient().revokeKey(id: "k1")
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.url?.absoluteString == "https://h/api/trpc/apiKeys.revoke")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(testKey)")
    }

    @Test func notFoundElsewhereIsServerError() async throws {
        respond(status: 404)
        await #expect(throws: KarakeepError.server(status: 404)) { try await makeClient().bookmark(id: "x") }
    }

    @Test func errorMessagesMatchSpec() {
        #expect(KarakeepError.server(status: 502).message == "The server had a problem (error 502).")
        #expect(KarakeepError.unreachable.message == "Can't reach that server. Check the address and that Tailscale is on.")
        #expect(KarakeepError.unauthorized.message == "That API key wasn't accepted.")
        #expect(KarakeepError.notKarakeep.message == "That address doesn't look like a Karakeep server.")
        #expect(KarakeepError.insecureAddress.message == "Use the server's https:// address.")
        #expect(KarakeepError.decoding.message == "The server replied in a way this app doesn't understand.")
    }
}

@Suite struct ClientRedactionTests {
    @Test func descriptionsAndDumpNeverContainTheKey() throws {
        let client = try makeClient()
        var dumped = ""
        dump(client, to: &dumped)
        #expect(!String(describing: client).contains(testKey))
        #expect(!String(reflecting: client).contains(testKey))
        #expect(!dumped.contains(testKey))
    }
}
