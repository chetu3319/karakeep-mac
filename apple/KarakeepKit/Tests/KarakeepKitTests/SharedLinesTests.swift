import Foundation
import Testing
@testable import KarakeepKit

// MARK: What is asked of Karakeep

/// The stub protocol is shared, so these run within the serialized client suite.
extension ClientTests {
@Suite struct FileTests {
    private func client() throws -> KarakeepClient {
        KarakeepClient(address: try ServerAddress.parse("https://h"), apiKey: "k", session: .stubbed())
    }

    private func body() throws -> Data {
        let stream = try #require(StubURLProtocol.requests.first?.httpBodyStream)
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while case let read = stream.read(&buffer, maxLength: buffer.count), read > 0 { data.append(buffer, count: read) }
        return data
    }

    @Test func aFileIsUploadedWithItsNameAndType() async throws {
        StubURLProtocol.setHandler { stubResponse($0.url!, body: Data(#"{"assetId":"a9"}"#.utf8)) }
        #expect(try await client().uploadFile(Data("<p>".utf8), name: "karakeep-contents.html", type: "text/html") == "a9")
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.url?.absoluteString == "https://h/api/v1/assets" && request.httpMethod == "POST")
        #expect(String(decoding: try body(), as: UTF8.self)
            .contains("filename=\"karakeep-contents.html\"\r\nContent-Type: text/html\r\n\r\n<p>\r\n--"))
    }

    @Test func itIsAttachedAsTheReadersOwn() async throws {
        StubURLProtocol.setHandler { stubResponse($0.url!, status: 201, body: Data("{}".utf8)) }
        try await client().attachFile(id: "a9", toBookmark: "b")
        #expect(StubURLProtocol.requests.first?.httpMethod == "POST")
        #expect(StubURLProtocol.requests.first?.url?.absoluteString == "https://h/api/v1/bookmarks/b/assets")
        #expect(try JSONSerialization.jsonObject(with: body()) as? [String: String] == ["id": "a9", "assetType": "userUploaded"])
    }

    @Test func anotherTakesItsPlace() async throws {
        StubURLProtocol.setHandler { stubResponse($0.url!, status: 204) }
        try await client().replaceFile(id: "a/1", with: "a9", ofBookmark: "b")
        #expect(StubURLProtocol.requests.first?.httpMethod == "PUT")
        #expect(StubURLProtocol.requests.first?.url?.absoluteString == "https://h/api/v1/bookmarks/b/assets/a%2F1")
        #expect(try JSONSerialization.jsonObject(with: body()) as? [String: String] == ["assetId": "a9"])
        StubURLProtocol.setHandler { stubResponse($0.url!, status: 404, body: Data("{}".utf8)) }
        await #expect(throws: KarakeepError.server(status: 404)) { try await client().replaceFile(id: "a", with: "a9", ofBookmark: "b") }
    }

    /// A page is refused for any other file, as it is then a sign-in or an error.
    @Test func aPageIsReadAfreshAndUpToTheLimit() async throws {
        StubURLProtocol.setHandler { stubResponse($0.url!, contentType: "text/html", body: Data("<p>".utf8)) }
        #expect(try await client().fileData(id: "a/1", limit: 3) == Data("<p>".utf8))
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.url?.absoluteString == "https://h/api/assets/a%2F1" && request.cachePolicy == .reloadIgnoringLocalCacheData)
        await #expect(throws: KarakeepError.tooLarge) { try await client().fileData(id: "a", limit: 2) }
        await #expect(throws: KarakeepError.notKarakeep) { try await client().assetData(id: "a") }
    }

    @Test func aBookmarkIsReadAfreshWithItsOwner() async throws {
        let json = #"{"id":"b","createdAt":"2026-12-01T10:00:00.000Z","userId":"u1","content":{"type":"text","text":"x"},"#
            + #""assets":[{"id":"a1","assetType":"userUploaded","fileName":"karakeep-contents.html","size":9}]}"#
        StubURLProtocol.setHandler { stubResponse($0.url!, body: Data(json.utf8)) }
        let bookmark = try await client().bookmark(id: "b")
        #expect(bookmark.ownerID == "u1" && bookmark.with(note: "n").ownerID == "u1")
        #expect(bookmark.assets == [AssetRef(id: "a1", assetType: "userUploaded", fileName: "karakeep-contents.html", size: 9)])
        #expect(StubURLProtocol.requests.first?.cachePolicy == .reloadIgnoringLocalCacheData)
    }
}
}

// MARK: The lines with a bookmark

@Suite struct KarakeepLinesTests {
    private let server = FileServer()
    private let id = FileServer.bookmarkID
    private let titles = ["1 Wet", "2 Dry"]
    private let ours = [0: "Sheets grow.", 1: "They shrink."]
    private let theirs = [0: "Paper swells."]

    private func file(_ lines: [Int: String], pdf: String = "ab12", titles: [String]? = nil) -> Data? {
        SharedLinesFile(pdf: pdf, titles: titles ?? self.titles, lines: lines).data()
    }
    private func lines(_ server: FileServer? = nil) async -> [Int: String]? {
        await KarakeepLines(client: server ?? self.server).lines(of: id, key: "ab12", titles: titles)
    }
    private func save(with lines: KarakeepLines? = nil) async -> [Int: String]? {
        await (lines ?? KarakeepLines(client: server)).save(ours, of: id, key: "ab12", titles: titles)
    }

    @Test func withoutAFileThereAreNoneAndOneIsAttached() async {
        #expect(await lines() == nil)
        #expect(await save() == ours)
        #expect(await server.calls == ["upload", "attach"])
        #expect(await server.files["new1"]?.name == "karakeep-contents.html")
        #expect(await lines() == ours)
    }

    @Test func theyMustBeForThisPDFAndTheseTitles() async {
        for data in [file(theirs, pdf: "cd34"), file(theirs, titles: ["1 Wet"]), Data("<p>".utf8), Data(count: SharedLinesFile.limit + 1)] {
            await server.put(data, as: "a")
            #expect(await lines() == nil)
        }
    }

    @Test func oneThatDoesNotFitIsReplaced() async {
        await server.put(file(theirs, pdf: "cd34"), as: "a")
        #expect(await save() == ours)
        #expect(await server.calls == ["upload", "replace"])
        #expect(await server.attached == ["new1"])
    }

    @Test func thoseThatCameMeanwhileWin() async {
        await server.put(file(theirs), as: "a")
        #expect(await save() == theirs)
        #expect(await server.calls.isEmpty)
    }

    @Test func ofSeveralTheFirstThatFitsCounts() async {
        await server.put(file([0: "Of another."], pdf: "cd34"), as: "a")
        await server.put(file(theirs), as: "b")
        await server.put(file(ours), as: "c")
        #expect(await lines() == theirs)
        #expect(await save() == theirs)
        #expect(await server.attached == ["a", "b", "c"])
    }

    /// The other device had put its own there between the look and the replacing.
    @Test func goneAtTheReplacingItIsReadAgain() async {
        await server.put(file(ours, pdf: "cd34"), as: "a")
        let new = file(theirs)
        await server.before("replace") { $0.take("a"); $0.put(new, as: "z") }
        #expect(await save() == theirs)
        #expect(await server.calls == ["upload", "replace"])
        #expect(await server.attached == ["z"])
    }

    @Test func itIsReadAgainOnlyOnce() async {
        await server.put(file(ours, pdf: "cd34"), as: "a")
        await server.fail("replace", .server(status: 404))
        #expect(await save() == nil)
        #expect(await server.calls == ["upload", "replace", "replace"])
    }

    /// It would be over one that may fit.
    @Test func aFileThatCannotBeReadIsNotReplaced() async {
        await server.put(file(theirs), as: "a")
        await server.fail("file", .unreachable)
        #expect(await lines() == nil)
        #expect(await save() == nil)
        #expect(await server.calls.isEmpty)
    }

    /// One that is never attached can't be deleted.
    @Test func whatWasUploadedIsNotUploadedAgain() async {
        let lines = KarakeepLines(client: server)
        await server.fail("attach", .unreachable)
        #expect(await save(with: lines) == nil)
        await server.fail("attach", nil)
        #expect(await save(with: lines) == ours)
        #expect(await server.calls == ["upload", "attach", "attach"])
    }

    /// Karakeep clears away what belongs to nothing.
    @Test func anUploadThatIsGoneIsMadeAgain() async {
        let lines = KarakeepLines(client: server)
        await server.fail("attach", .unreachable)
        _ = await save(with: lines)
        await server.fail("attach", nil)
        await server.take("new1")
        _ = await save(with: lines)
        #expect(await save(with: lines) == ours)
        #expect(await server.attached == ["new2"])
    }

    @Test func anothersBookmarkIsReadAndLeftAlone() async {
        let shared = FileServer(owner: "somebody")
        await shared.put(file(theirs), as: "a")
        #expect(await lines(shared) == theirs)
        await shared.take("a")
        #expect(await KarakeepLines(client: shared).save(ours, of: id, key: "ab12", titles: titles) == nil)
        #expect(await shared.calls.isEmpty)
    }

    /// Older servers don't say whose it is.
    @Test func aRefusalIsRemembered() async {
        let server = FileServer(owner: nil)
        let lines = KarakeepLines(client: server)
        await server.fail("attach", .unauthorized)
        for _ in 0..<2 { #expect(await lines.save(ours, of: id, key: "ab12", titles: titles) == nil) }
        #expect(await server.calls == ["upload", "attach"])
    }

    @Test func aServerThatFailsChangesNothing() async {
        for call in ["read", "me", "upload"] {
            await server.fail(call, .server(status: 500))
            #expect(await save() == nil)
            await server.fail(call, nil)
        }
        #expect(await server.files.isEmpty)
    }

    @Test func givenUpItAttachesNothing() async {
        let lines = KarakeepLines(client: server)
        await server.before("upload") { _ in withUnsafeCurrentTask { $0?.cancel() } }
        let saving = Task { await save(with: lines) }
        #expect(await saving.value == nil)
        #expect(await server.calls == ["upload"])
        #expect(await server.attached.isEmpty)
    }

    /// The app looks for papers and pictures among the same files.
    @Test func theFileIsNothingElseOfTheBookmarks() async throws {
        await server.put(file(ours), as: "a")
        let bookmark = try await server.bookmark(id: id)
        #expect(bookmark.kind == .pdf && bookmark.thumbnail == nil && bookmark.pictureAssetID == nil)
        await server.have([AssetRef(id: "p", assetType: "assetScreenshot"), AssetRef(id: "x", assetType: "pdf", fileName: SharedLinesFile.name)])
        #expect(try await server.bookmark(id: id).thumbnail == .init(assetID: "p", isPage: true))
        await server.take("a")
        #expect(await lines() == nil)
    }
}
