import Foundation
import KarakeepKit
import PDFKit
import Testing
@testable import Karakeep

/// The lines of another device, if any. Nothing can be saved.
private actor Devices: SharedLines {
    private let kept: [Int: String]?
    private(set) var asked: [Bookmark.ID] = []
    private(set) var saves: [Bookmark.ID] = []

    init(_ kept: [Int: String]?) { self.kept = kept }

    func lines(of bookmark: Bookmark.ID, key: String, titles: [String]) async -> [Int: String]? {
        asked.append(bookmark)
        return kept
    }

    func save(_ lines: [Int: String], of bookmark: Bookmark.ID, key: String, titles: [String]) async -> [Int: String]? {
        saves.append(bookmark)
        return nil
    }
}

@MainActor @Suite struct ContentsListTests {
    private let model = StandInExplainer()
    private let titles = ["1 Introduction", "2 Methods", "2.1 Wet", "2.2 Dry", "3 Results"]

    private func file(_ titles: [String]) throws -> Data {
        var paper = Paper()
        for title in titles {
            paper.heading(title)
            paper.words(30)
        }
        return paper.pdf.data()
    }

    private func open(_ titles: [String]? = nil, store: SectionLineStore = SectionLineStore(folder: nil),
                      sharing shared: (any SharedLines)? = nil) async throws -> PDFReader {
        let reader = PDFReader(file: PDFFile(bookmarkID: "b3", assetID: "a1"), library: Library(client: PDFAPI(try file(titles ?? self.titles))),
                               explaining: model, keepingLines: store, sharingLines: shared)
        reader.load()
        try await wait("load") { reader.phase == .ready && reader.text != nil }
        return reader
    }

    private func opened(store: SectionLineStore = SectionLineStore(folder: nil), sharing shared: (any SharedLines)? = nil) async throws -> PDFReader {
        let reader = try await open(store: store, sharing: shared)
        try await wait("sections") { !reader.contents.sections.isEmpty }
        return reader
    }

    @Test func titlesAreThereAndNothingIsAskedBeforeItIsOpened() async throws {
        let reader = try await opened()
        #expect(reader.contents.sections.map(\.title) == titles && reader.contents.sections.map(\.level) == [0, 0, 1, 1, 0])
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.papers.isEmpty && reader.contents.phase == .idle && !reader.contents.isOpen)
    }

    @Test func openedItAsksOnceForTheWholePaper() async throws {
        let reader = try await opened()
        model.holdLines(true)
        reader.contents.open()
        #expect(reader.contents.isOpen)
        try await wait("reading") { reader.contents.phase == .reading && model.papers.count == 1 }
        reader.contents.close()
        reader.contents.open()
        model.holdLines(false)
        try await wait("ready") { reader.contents.phase == .ready }
        #expect(reader.contents.lines == [0: "Paper is flat.", 1: "It is wetted."])
        reader.contents.close()
        reader.contents.open()
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.papers.count == 1 && model.papers[0].parts.map(\.title) == titles && model.papers[0].title == reader.title)
    }

    @Test func aFailureIsToldAndAskedAgain() async throws {
        let reader = try await opened()
        model.reply(lines: .failure(.offline))
        reader.contents.open()
        try await wait("failed") { reader.contents.phase == .failed(.offline) }
        model.reply(lines: .success([0: "Paper is flat."]))
        reader.contents.retry()
        try await wait("ready") { reader.contents.phase == .ready }
        #expect(model.papers.count == 2)
    }

    /// For Settings, the list may be closed.
    @Test(arguments: [ExplainError.noKey, .keyRefused]) func aNewKeyAsksAgain(_ error: ExplainError) async throws {
        let reader = try await opened()
        model.reply(lines: .failure(error))
        reader.contents.keyWasSaved()
        #expect(model.papers.isEmpty)
        reader.contents.open()
        try await wait("failed") { reader.contents.phase == .failed(error) }
        model.reply(lines: .success([0: "Paper is flat."]))
        reader.contents.keyWasSaved()
        try await wait("ready") { reader.contents.phase == .ready }
    }

    /// The first paper's lines are for its own file, though another is open when they come.
    @Test func closedWhileTheyAreWrittenTheyAreKeptForThatFileOnly() async throws {
        let folder = URL.temporaryDirectory.appending(path: "contents-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SectionLineStore(folder: folder)
        let reader = try await opened(store: store)
        model.holdLines(true)
        reader.contents.open()
        try await wait("asked") { model.papers.count == 1 }
        reader.close()
        #expect(reader.contents.sections.isEmpty && !reader.contents.isOpen && reader.contents.phase == .idle)
        let other = try await open(["1 One", "2 Two", "3 Three"], store: store)
        try await wait("sections") { !other.contents.sections.isEmpty }
        model.reply(lines: .success([2: "Another."]))
        other.contents.open()
        try await wait("asked too") { model.papers.count == 2 }
        model.holdLines(false)
        try await wait("ready") { other.contents.phase == .ready }
        #expect(other.contents.lines == [2: "Another."] && reader.contents.lines.isEmpty)
        // And the first is not asked for again.
        reader.load()
        try await wait("sections again") { !reader.contents.sections.isEmpty }
        reader.contents.open()
        try await wait("ready again") { reader.contents.phase == .ready }
        #expect(reader.contents.lines == [0: "Paper is flat.", 1: "It is wetted."] && model.papers.count == 2)
    }

    @Test func anotherDevicesLinesShowWithoutAKey() async throws {
        model.reply(lines: .failure(.noKey))
        let shared = Devices([1: "It is wetted."])
        let reader = try await opened(sharing: shared)
        #expect(await shared.asked.isEmpty)
        reader.contents.open()
        try await wait("ready") { reader.contents.phase == .ready }
        #expect(reader.contents.lines == [1: "It is wetted."] && model.papers.isEmpty)
        #expect(await shared.asked == ["b3"])
    }

    /// As when the server couldn't be reached the first time.
    @Test func openingTheListAgainTriesToSaveAgain() async throws {
        let folder = URL.temporaryDirectory.appending(path: "contents-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let shared = Devices(nil)
        let reader = try await opened(store: SectionLineStore(folder: folder), sharing: shared)
        reader.contents.open()
        try await wait("ready") { reader.contents.phase == .ready }
        for _ in 0..<200 where await shared.saves.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        reader.contents.close()
        try await Task.sleep(for: .milliseconds(50))
        reader.contents.open()
        for _ in 0..<200 where await shared.saves.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await shared.saves == ["b3", "b3"])
        #expect(model.papers.count == 1 && reader.contents.phase == .ready)
    }

    /// The sample library and these tests have no server to share with.
    @Test func theAppsOwnReadersShareNothingHere() {
        #expect(Explaining.sharedLines(of: Library(client: PDFAPI())) == nil)
    }

    @Test func goingToASectionClosesTheListAndLeavesAWayBack() async throws {
        let reader = try await opened()
        let old = Destination(page: 0, x: nil, y: 700)
        reader.placeAtTop = { old }
        reader.contents.open()
        let results = reader.contents.sections[4]
        reader.contents.go(to: results)
        #expect(!reader.contents.isOpen && reader.sight?.place == .top(results.place, results.words) && !results.words.isEmpty)
        #expect(reader.wayBack == .top(old, []))
        reader.goBack()
        #expect(reader.sight?.place == .top(old, []) && reader.wayBack == nil)
    }

    @Test func onlyOneOfTheListAndACardIsOpen() async throws {
        let reader = try await opened()
        reader.contents.open()
        reader.selection = [PageSpan(page: 0, range: 20..<60)]
        reader.explainSelection()
        #expect(reader.explainer.isOpen && !reader.contents.isOpen)
        reader.contents.open()
        #expect(!reader.explainer.isOpen && reader.contents.isOpen)
    }

    @Test func youAreHere() async throws {
        let reader = try await opened()
        let sections = reader.contents.sections
        func here(_ page: Int, _ y: Double) -> Int? { ContentsList.here(in: sections, at: Destination(page: page, x: nil, y: y)) }
        let second = sections[1].place
        #expect(here(0, 795) == nil)
        #expect(here(sections[0].place.page, sections[0].place.y + 4) == 0)
        #expect(here(second.page, second.y + 200) == 0 && here(second.page, second.y) == 1)
        #expect(here(sections[4].place.page + 5, 700) == 4)
    }

    /// The left column's section is read first, though the right one's title is higher.
    @Test func youAreHereInTwoColumns() {
        func section(_ id: Int, _ page: Int, _ x: Double, _ y: Double) -> PaperSection {
            PaperSection(id: id, level: 0, title: "\(id)", place: Destination(page: page, x: x, y: y), text: 0..<0)
        }
        let sections = [section(0, 0, 60, 700), section(1, 1, 60, 300), section(2, 1, 320, 700)]
        #expect(ContentsList.here(in: sections, at: Destination(page: 1, x: nil, y: 760)) == 0)
        #expect(ContentsList.here(in: sections, at: Destination(page: 1, x: nil, y: 500)) == 0)
    }

    /// A title at the end of the file can't come to the top of the pane.
    @Test func afterAJumpYouAreWhereYouWent() async throws {
        let reader = try await opened()
        reader.placeAtTop = { Destination(page: 0, x: nil, y: 700) }
        reader.contents.open()
        reader.contents.go(to: reader.contents.sections[4])
        reader.contents.landed()
        reader.contents.open()
        #expect(reader.contents.hereID == 4)
        reader.contents.close()
        reader.placeAtTop = { Destination(page: 0, x: nil, y: 300) }
        reader.contents.open()
        #expect(reader.contents.hereID != 4)
    }
}
