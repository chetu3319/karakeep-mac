import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import KarakeepKit

// MARK: Numbers

@Suite struct ArxivIDTests {
    @Test(arguments: [
        ("https://arxiv.org/abs/1706.03762", "1706.03762"), ("http://www.arxiv.org/abs/1706.03762v7", "1706.03762v7"),
        ("https://arxiv.org/pdf/1706.03762.pdf", "1706.03762"), ("https://arxiv.org/pdf/1706.03762v2", "1706.03762v2"),
        ("https://arxiv.org/html/2510.04516v1/", "2510.04516v1"), ("https://arxiv.org/abs/hep-th/9711200", "hep-th/9711200"),
        ("https://arxiv.org/pdf/math.GT/0309136v1.pdf", "math.GT/0309136v1"),
        ("https://export.arxiv.org/abs/1412.6980?context=cs#top", "1412.6980"),
    ]) func addresses(url: String, name: String) throws {
        #expect(ArxivID(url: try #require(URL(string: url)))?.name == name)
    }

    @Test(arguments: [
        "https://arxiv.org/list/cs.CL/recent", "https://arxiv.org/abs/", "https://notarxiv.org/abs/1706.03762",
        "https://arxiv.org.example.com/abs/1706.03762", "https://arxiv.org/abs/1799.03762", "ftp://arxiv.org/abs/1706.03762",
        "https://arxiv.org/abs/1706.03762v7/extra/more",
    ]) func otherAddresses(url: String) throws { #expect(ArxivID(url: try #require(URL(string: url))) == nil) }

    @Test func stamps() {
        #expect(ArxivID(stampIn: "x\narXiv:1706.03762v7  [cs.CL]  2 Aug 2023\ny")?.name == "1706.03762v7")
        #expect(ArxivID(stampIn: "arXiv:hep-th/9711200v3  22 Jan 1998")?.name == "hep-th/9711200v3")
        // References to other papers.
        #expect(ArxivID(stampIn: "J. Ba. arXiv:1607.06450, 2016. arXiv preprint arXiv:1412.6980v9.") == nil)
    }
}

private func atom(_ id: String) -> Data {
    Data("""
    <feed xmlns="http://www.w3.org/2005/Atom" xmlns:arxiv="http://arxiv.org/schemas/atom"><title>Query</title><entry>
    <id>http://arxiv.org/abs/\(id)</id><title>A  title
      in two lines</title><published>2003-07-07T13:46:39Z</published><updated>2003-08-07T13:46:39Z</updated>
    <summary>  We &lt;did&gt; it. </summary><author><name>A. One</name><arxiv:affiliation>Lab</arxiv:affiliation></author>
    <author><name>B. Two</name></author><arxiv:doi>10.1/x</arxiv:doi><arxiv:journal_ref>J. 1</arxiv:journal_ref>
    <arxiv:primary_category term="hep-ex"/><category term="hep-ex"/><category term="cs.LG"/></entry></feed>
    """.utf8)
}
private let noEntry = Data("<feed xmlns='http://www.w3.org/2005/Atom'></feed>".utf8)

@Suite struct ArxivPaperTests {
    @Test func reply() throws {
        let paper = try #require(ArxivPaper(atom: atom("hep-ex/0307015v1")))
        #expect(paper.id.name == "hep-ex/0307015v1")
        #expect(paper.title == "A title in two lines" && paper.abstract == "We <did> it.")
        #expect(paper.authors == ["A. One", "B. Two"] && paper.subjects == ["hep-ex", "cs.LG"])
        #expect(paper.doi == "10.1/x" && paper.journal == "J. 1" && paper.primarySubject == "hep-ex")
        #expect(paper.asSummary == "A. One, B. Two · 7 July 2003\n\nWe <did> it.")
    }

    @Test func noPaper() {
        let error = "<feed xmlns='http://www.w3.org/2005/Atom'><entry><id>http://arxiv.org/api/errors#bad</id>"
            + "<title>Error</title></entry></feed>"
        #expect(ArxivPaper(atom: Data(error.utf8)) == nil)
        #expect(ArxivPaper(atom: noEntry) == nil)
        #expect(ArxivPaper(atom: Data("not xml".utf8)) == nil)
    }

    @Test func thousandsOfAuthors() {
        var paper = ArxivPaper(id: ArxivID("2401.01234")!)
        #expect(paper.byline == nil)
        paper.authors = (1...3000).map { "A\($0)" }
        #expect(paper.byline?.hasSuffix("A20 and 2980 others") == true)
    }
}

// MARK: What is saved

private let paper: ArxivPaper = {
    var paper = ArxivPaper(id: ArxivID("2401.01234v2")!)
    paper.title = "On Folding"
    paper.abstract = "We fold."
    paper.authors = ["R. Teague"]
    paper.published = Date(timeIntervalSince1970: 1_704_200_000)
    return paper
}()

private func link(_ address: String = "https://arxiv.org/abs/2401.01234", title: String? = nil, linkTitle: String? = nil,
                  description: String? = nil, author: String? = nil, date: Date? = nil, crawl: String? = nil,
                  assets: [AssetRef] = []) -> Bookmark {
    Bookmark(id: "b", createdAt: .distantPast, title: title, content: .link(LinkContent(
        url: URL(string: address)!, title: linkTitle, description: description, author: author, datePublished: date,
        crawlStatus: crawl)), assets: assets)
}

private func file(title: String? = nil, summary: String? = nil, name: String? = "2401.01234", source: String? = nil,
                  size: Int? = nil) -> Bookmark {
    Bookmark(id: "b", createdAt: .distantPast, title: title, summary: summary,
             content: .asset(AssetContent(assetType: "pdf", assetId: "a", fileName: name, sourceUrl: source)),
             assets: [AssetRef(id: "a", assetType: "bookmarkAsset", size: size)])
}

@Suite struct BookmarkFillTests {
    @Test func blanksOfALinkAreFilled() {
        #expect(BookmarkChange(filling: link(linkTitle: "[2401.01234] On Folding"), from: paper)
            == BookmarkChange(title: "On Folding", description: "We fold.", author: "R. Teague", datePublished: paper.published))
    }

    @Test func wordsAlreadyThereStay() {
        let full = link(title: "Mine", linkTitle: "x", description: "d", author: "a", date: .now)
        #expect(BookmarkChange(filling: full, from: paper).isEmpty)
        #expect(BookmarkChange(filling: file(title: "Mine", summary: "s"), from: paper).isEmpty)
    }

    @Test(arguments: ["2401.01234", "2401.01234v2.pdf", "arXiv:2401.01234", " "]) func aNumberIsNoTitle(title: String) {
        #expect(BookmarkChange(filling: link(title: title), from: paper).title == "On Folding")
        #expect(BookmarkChange(filling: file(title: title, name: "x.pdf"), from: paper).title == "On Folding")
    }

    @Test func aFileGetsASummaryAndNoLinkFields() {
        #expect(BookmarkChange(filling: file(title: "scan.pdf", name: "scan.pdf"), from: paper)
            == BookmarkChange(title: "On Folding", summary: "R. Teague · 2 January 2024\n\nWe fold."))
    }

    @Test func addresses() {
        #expect(link().arxivID?.name == "2401.01234")
        #expect(file(source: "https://arxiv.org/pdf/2401.01234v1").arxivID?.name == "2401.01234v1")
        #expect(file().arxivID == nil)
        #expect(link("https://example.test/abs/2401.01234").arxivID == nil)
    }

    @Test func aPaperIsNotLookedUpAsAPage() { #expect(link().addressToFill == nil) }
}

// MARK: arXiv

/// One page with these words on it.
private func pdf(_ words: String) -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 480, height: 640)
    let context = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
    context.beginPDFPage(nil)
    context.textPosition = CGPoint(x: 40, y: 300)
    CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: words)), context)
    context.endPDFPage()
    context.closePDF()
    return data as Data
}
private let stamped = pdf("arXiv:2401.01234v2 [cs.CG] 2 Feb 2024")

private func temporaryFolder() -> URL { .temporaryDirectory.appending(path: "arxiv-\(UUID().uuidString)") }

/// The stub protocol is shared, so these run within the serialized client suite.
extension ClientTests {
    private func serve(_ body: Data, _ status: Int = 200) {
        StubURLProtocol.setHandler { stubResponse($0.url!, status: status, contentType: "x/y", body: body) }
    }

    @Test func detailsAreAskedForOnce() async throws {
        serve(atom("2401.01234v2"))
        let folder = temporaryFolder()
        let id = try #require(ArxivID("2401.01234"))
        let service = ArxivService(session: .stubbed(), directory: folder)
        #expect(try await service.paper(id)?.id.version == 2)
        #expect(try await ArxivService(session: .stubbed(), directory: folder).paper(id) != nil)
        #expect(StubURLProtocol.requests.count == 1)
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.url?.absoluteString == "https://export.arxiv.org/api/query?id_list=2401.01234&max_results=1")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func requestsAreSpaced() async throws {
        serve(noEntry)
        let service = ArxivService(session: .stubbed(), directory: temporaryFolder(), spacing: .milliseconds(200))
        let start = ContinuousClock.now
        async let a = service.paper(ArxivID("2401.00001")!)
        async let b = service.paper(ArxivID("2401.00002")!)
        async let c = service.paper(ArxivID("2401.00003")!)
        #expect(try await [a, b, c] == [nil, nil, nil])
        #expect(ContinuousClock.now - start >= .milliseconds(400))
    }

    @Test func aBadAnswerIsNotKept() async throws {
        let service = ArxivService(session: .stubbed(), directory: temporaryFolder(), spacing: .zero)
        let id = try #require(ArxivID("2401.01234"))
        for (status, body) in [(503, noEntry), (200, Data("<html>".utf8)), (200, atom("2401.09999v1"))] {
            serve(body, status)
            await #expect(throws: KarakeepError.paperUnavailable) { _ = try await service.paper(id) }
        }
        serve(atom("2401.01234v2"))
        #expect(try await service.paper(id) != nil)
    }

    @Test func theFirstVersionFetchedStands() async throws {
        serve(stamped)
        let service = ArxivService(session: .stubbed(), directory: temporaryFolder())
        let id = try #require(ArxivID("2401.01234"))
        let first = try await service.pdf(id)
        #expect(first.id.name == "2401.01234v2" && first.fileName == "arXiv 2401.01234v2.pdf")
        #expect(StubURLProtocol.requests.first?.url?.absoluteString == "https://arxiv.org/pdf/2401.01234")
        serve(pdf("arXiv:2401.01234v3 [cs.CG] 2 Mar 2024"))
        #expect(try await service.pdf(id).id.version == 2)
        #expect(try await service.pdf(ArxivID("2401.01234v3")!).id.version == 3)
        await service.dropPDF(ArxivID("2401.01234v2")!)
        #expect(try await service.pdf(id).id.version == 3)
    }

    @Test func aPageIsNoPDF() async throws {
        serve(Data("<html>".utf8))
        let service = ArxivService(session: .stubbed(), directory: temporaryFolder())
        await #expect(throws: KarakeepError.paperUnavailable) { _ = try await service.pdf(ArxivID("2401.01234")!) }
    }

    // MARK: Karakeep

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

    private func serveJSON(_ body: String) {
        StubURLProtocol.setHandler { stubResponse($0.url!, body: Data(body.utf8)) }
    }

    @Test func updateSendsOnlyWhatChanged() async throws {
        serveJSON("{}")
        try await client().updateBookmark(id: "b/1", BookmarkChange(title: "T", datePublished: Date(timeIntervalSince1970: 0)))
        #expect(StubURLProtocol.requests.first?.httpMethod == "PATCH")
        #expect(StubURLProtocol.requests.first?.url?.absoluteString == "https://h/api/v1/bookmarks/b%2F1")
        #expect(try JSONSerialization.jsonObject(with: body()) as? [String: String]
            == ["title": "T", "datePublished": "1970-01-01T00:00:00Z"])
    }

    @Test func uploadIsAFormWithTheFile() async throws {
        serveJSON(#"{"assetId":"a9","contentType":"application/pdf","size":4,"fileName":"x"}"#)
        #expect(try await client().uploadPDF(Data("%PDF".utf8), fileName: "arXiv 1\"\r\n.pdf") == "a9")
        let request = try #require(StubURLProtocol.requests.first)
        #expect(request.url?.absoluteString == "https://h/api/v1/assets" && request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer k")
        let boundary = try #require(request.value(forHTTPHeaderField: "Content-Type")?.split(separator: "boundary=").last)
        #expect(String(decoding: try body(), as: UTF8.self) == "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; "
            + "filename=\"arXiv 1.pdf\"\r\nContent-Type: application/pdf\r\n\r\n%PDF\r\n--\(boundary)--\r\n")
    }

    @Test func attachNamesTheKind() async throws {
        serveJSON("{}")
        try await client().attachPDF(id: "a9", toBookmark: "b")
        #expect(StubURLProtocol.requests.first?.url?.absoluteString == "https://h/api/v1/bookmarks/b/assets")
        #expect(try JSONSerialization.jsonObject(with: body()) as? [String: String] == ["id": "a9", "assetType": "pdf"])
    }
}

// MARK: Papers among the bookmarks

/// One bookmark on a server, and arXiv.
private actor World: KarakeepAPI, ArxivProviding {
    var bookmark: Bookmark
    var files: [String: Data]
    var calls: [String] = []
    var failure: KarakeepError?

    init(_ bookmark: Bookmark, files: [String: Data] = [:]) {
        self.bookmark = bookmark
        self.files = files
    }

    func fail(_ error: KarakeepError?) { failure = error }
    func set(_ new: Bookmark) { bookmark = new }
    private func note(_ call: String) throws(KarakeepError) {
        calls.append(call)
        if let failure { throw failure }
    }

    func bookmark(id: String) async throws(KarakeepError) -> Bookmark { bookmark }

    func updateBookmark(id: String, _ change: BookmarkChange) async throws(KarakeepError) {
        try note("update")
        var content = bookmark.content
        if case .link(let old) = content {
            content = .link(LinkContent(url: old.url, title: old.title, description: change.description ?? old.description,
                                        author: change.author ?? old.author, datePublished: change.datePublished ?? old.datePublished))
        }
        bookmark = Bookmark(id: id, createdAt: bookmark.createdAt, title: change.title ?? bookmark.title,
                            summary: change.summary ?? bookmark.summary, content: content, assets: bookmark.assets)
    }

    func uploadPDF(_ data: Data, fileName: String) async throws(KarakeepError) -> String {
        try note("upload \(fileName)")
        files["new"] = data
        return "new"
    }

    func attachPDF(id: String, toBookmark bookmarkID: String) async throws(KarakeepError) {
        try note("attach \(id)")
        bookmark = Bookmark(id: bookmark.id, createdAt: bookmark.createdAt, title: bookmark.title, content: bookmark.content,
                            assets: bookmark.assets + [AssetRef(id: id, assetType: "pdf", fileName: "arXiv 2401.01234v2.pdf")])
    }

    func pdfData(id: String) async throws(KarakeepError) -> Data {
        calls.append("file \(id)")
        guard let data = files[id] else { throw .server(status: 404) }
        return data
    }

    func paper(_ id: ArxivID) async throws(KarakeepError) -> ArxivPaper? {
        calls.append("paper \(id.name)")
        return KarakeepKitTests.paper
    }

    func pdf(_ id: ArxivID) async throws(KarakeepError) -> ArxivPDF {
        calls.append("arxiv \(id.name)")
        return ArxivPDF(id: ArxivID("2401.01234v2")!, data: stamped)
    }

    func dropPDF(_ id: ArxivID) async { calls.append("drop \(id.name)") }

    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> {
        Page(items: [bookmark], nextCursor: nil)
    }
    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> { throw .decoding }
    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> { throw .decoding }
    func me() async throws(KarakeepError) -> User { throw .decoding }
    func stats() async throws(KarakeepError) -> UserStats { libraryStats }
    func lists() async throws(KarakeepError) -> [BookmarkList] { [] }
    func tags() async throws(KarakeepError) -> [KarakeepKit.Tag] { [] }
    func assetData(id: String) async throws(KarakeepError) -> Data { throw .decoding }
    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] { [] }
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight { throw .decoding }
    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight { throw .decoding }
    func deleteHighlight(id: String) async throws(KarakeepError) { throw .decoding }
}
private let libraryStats = UserStats(numBookmarks: 1, numFavorites: 0, numArchived: 0, numTags: 0, numLists: 0, numHighlights: 0)

@MainActor @Suite struct PapersTests {
    private func open(_ world: World, record: PaperRecord = PaperRecord()) async -> Library {
        let library = Library(client: world, arxiv: world, record: record)
        await library.load()
        return library
    }

    /// Long enough for anything still to come to have come.
    private func settle() async { try? await Task.sleep(for: .milliseconds(150)) }

    private func until(_ done: () async -> Bool) async {
        for _ in 0..<200 where !(await done()) { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func aLinkIsFilledOnce() async throws {
        let world = World(link())
        let record = PaperRecord()
        let library = await open(world, record: record)
        await library.papers.look(up: library.bookmarks[0])
        #expect(library.papers.known["b"] == paper)
        await until { library.bookmarks[0].title == "On Folding" }
        guard case .link(let saved) = library.bookmarks[0].content else { Issue.record("no link"); return }
        #expect(saved.description == "We fold." && saved.author == "R. Teague" && saved.datePublished == paper.published)
        // The reader clears it: a new launch leaves it so.
        await world.set(link())
        let again = await open(world, record: record)
        await again.papers.look(up: again.bookmarks[0])
        await settle()
        #expect(await world.calls.filter { $0 == "update" }.count == 1)
    }

    @Test func wordsWrittenElsewhereSinceAreKept() async {
        let world = World(link())
        let library = await open(world)
        await world.set(link(title: "Mine", description: "d", author: "a", date: .now))
        await library.papers.look(up: library.bookmarks[0])
        await settle()
        #expect(await !world.calls.contains("update"))
    }

    @Test func aPageStillBeingReadIsLeftForLater() async {
        let world = World(link(crawl: "pending"))
        let library = await open(world)
        await library.papers.look(up: library.bookmarks[0])
        await settle()
        #expect(await !world.calls.contains("update"))
        await world.set(link(crawl: "success"))
        await library.papers.look(up: library.bookmarks[0])
        await until { await world.calls.contains("update") }
        #expect(await world.calls.contains("update"))
    }

    @Test func aFailedSaveIsSaidAndTriedAgain() async {
        let world = World(link())
        let library = await open(world)
        await world.fail(.unreachable)
        await library.papers.look(up: library.bookmarks[0])
        await until { library.papers.unsaved == ["b"] }
        #expect(library.papers.unsaved == ["b"] && library.papers.known["b"] != nil)
        await world.fail(nil)
        await library.papers.look(up: library.bookmarks[0])
        await until { library.papers.unsaved.isEmpty }
        #expect(library.papers.unsaved.isEmpty && library.bookmarks[0].title == "On Folding")
    }

    @Test func anUploadIsKnownByItsStamp() async {
        let world = World(file(), files: ["a": stamped])
        let record = PaperRecord()
        let library = await open(world, record: record)
        await library.papers.look(up: library.bookmarks[0])
        await until { library.bookmarks[0].summary != nil }
        #expect(library.bookmarks[0].summary == paper.asSummary)
        #expect(await world.calls.prefix(2) == ["file a", "paper 2401.01234v2"])
    }

    @Test func anOrdinaryPDFIsLookedAtOnce() async {
        let world = World(file(), files: ["a": pdf("Minutes. See arXiv:2401.01234.")])
        let record = PaperRecord()
        for _ in 0..<2 {
            let library = await open(world, record: record)
            await library.papers.look(up: library.bookmarks[0])
        }
        await settle()
        #expect(await world.calls == ["file a"])
    }

    @Test func aVeryLargePDFIsNotFetchedToLook() async {
        let world = World(file(size: 60 * 1024 * 1024), files: ["a": stamped])
        let library = await open(world)
        await library.papers.look(up: library.bookmarks[0])
        #expect(await world.calls.isEmpty)
    }

    @Test func aSavedPDFLinkNeedsNoLook() async {
        let world = World(file(source: "https://arxiv.org/pdf/2401.01234"))
        let library = await open(world)
        await library.papers.look(up: library.bookmarks[0])
        #expect(await world.calls.first == "paper 2401.01234")
    }

    @Test func theFileIsAttachedAndThenReadFromKarakeep() async throws {
        let world = World(link())
        let library = await open(world)
        let id = try #require(library.bookmarks[0].arxivID)
        #expect(try await library.papers.pdf(id, for: library.bookmarks[0]) == stamped)
        await until { !library.bookmarks[0].assets.isEmpty }
        #expect(await world.calls == ["arxiv 2401.01234", "upload arXiv 2401.01234v2.pdf", "attach new", "drop 2401.01234v2"])
        #expect(try await library.papers.pdf(id, for: library.bookmarks[0]) == stamped)
        await settle()
        #expect(await world.calls.last == "file new")
    }

    @Test func aPrintoutOfThePageIsNotThePaper() async throws {
        let printout = AssetRef(id: "p", assetType: "pdf", fileName: "print.pdf")
        let world = World(link(assets: [printout]), files: ["p": pdf("[2401.01234] On Folding. Abstract page")])
        let library = await open(world)
        let id = try #require(library.bookmarks[0].arxivID)
        #expect(try await library.papers.pdf(id, for: library.bookmarks[0]) == stamped)
        await settle()
        // It is not replaced either.
        #expect(await world.calls == ["file p", "arxiv 2401.01234"])
    }

    @Test func aFileTooLargeForTheServerStillOpens() async throws {
        let world = World(link())
        await world.fail(.server(status: 413))
        let library = await open(world)
        let id = try #require(library.bookmarks[0].arxivID)
        for _ in 0..<2 {
            #expect(try await library.papers.pdf(id, for: library.bookmarks[0]) == stamped)
            await settle()
        }
        #expect(library.papers.unsaved == ["b"])
        #expect(await world.calls.filter { $0.hasPrefix("upload") }.count == 1)
    }

    @Test func withoutArxivNothingIsAsked() async {
        let world = World(link())
        let library = Library(client: world)
        await library.load()
        await library.papers.look(up: library.bookmarks[0])
        await settle()
        #expect(library.papers.known.isEmpty)
        #expect(await world.calls.isEmpty)
    }
}
