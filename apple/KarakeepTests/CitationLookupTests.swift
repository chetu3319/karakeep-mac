import Foundation
import KarakeepKit
import PDFKit
import Testing
@testable import Karakeep

/// Finds whatever it is told to, at once or when released.
final class StandInFinder: CitedPaperFinding, @unchecked Sendable {
    private let lock = NSLock()
    private var _asked: [String] = []
    private var holding = false
    private var first: CitedPaper?
    private var answer: Result<CitedPaper?, LookupError> = .success(StandInFinder.paper)

    static let paper = CitedPaper(title: "On folding", authors: ["Ada One", "Bo Two"], year: 2001, summary: .semanticScholar("Paper folds."),
                                  address: URL(string: "https://arxiv.org/abs/2001.00001")!,
                                  semanticScholar: URL(string: "https://www.semanticscholar.org/paper/1"))

    var asked: [String] { lock.withLock { _asked } }
    func hold(after first: CitedPaper? = nil) { lock.withLock { holding = true; self.first = first } }
    func release() { lock.withLock { holding = false } }
    func reply(_ answer: Result<CitedPaper?, LookupError>) { lock.withLock { self.answer = answer } }

    func paper(for reference: Reference, meanwhile: @escaping @Sendable (CitedPaper) async -> Void) async throws(LookupError) -> CitedPaper? {
        let (answer, first) = lock.withLock { _asked.append(reference.text); return (self.answer, self.first) }
        if let first { await meanwhile(first) }
        // Deaf to being cancelled.
        while lock.withLock({ holding }) { await Task.detached { try? await Task.sleep(for: .milliseconds(5)) }.value }
        return try answer.get()
    }
}

@MainActor @Suite struct CitationLookupTests {
    private let finder = StandInFinder()
    private let model = StandInExplainer()
    private let api = PDFAPI(LinkedPDF(lines: PDFCitationTests.numbered, links: [
        (0, "1", .name("cite.one")), (0, "2", .name("cite.two")), (0, "Section 2", .name("section.2")),
    ], names: PDFCitationTests.names).data())

    private func open() async throws -> PDFReader {
        let reader = PDFReader(file: PDFFile(bookmarkID: "b3", assetID: "a1"), library: Library(client: api), explaining: model, finding: finder)
        reader.load()
        try await wait("load") { reader.phase == .ready && reader.text != nil }
        return reader
    }

    private func citation(_ number: Int, in reader: PDFReader) throws -> Citation {
        let links = try #require(reader.document?.page(at: 0)).annotations.filter { $0.type == "Link" }.sorted { $0.bounds.minX < $1.bounds.minX }
        return try #require(reader.citation(of: links[number]))
    }

    @Test func nothingIsAskedBeforeItIsOpened() async throws {
        let reader = try await open()
        _ = try citation(0, in: reader)
        #expect(finder.asked.isEmpty && model.citations.isEmpty && !reader.lookup.isOpen && reader.openCard == nil)
    }

    @Test func thePrintedReferenceIsThereAtOnceAndThePaperLater() async throws {
        let reader = try await open()
        finder.hold()
        reader.open(try citation(0, in: reader))
        let lookup = reader.lookup
        #expect(lookup.isOpen && lookup.citation?.reference == "[1] Ada One. On folding, with a second line. 2001." && lookup.phase == .looking)
        #expect(reader.openCard === lookup)
        finder.release()
        try await wait("paper") { lookup.phase == .found(StandInFinder.paper, isWhole: true) }
        #expect(finder.asked == ["[1] Ada One. On folding, with a second line. 2001."])
    }

    @Test func theFirstAnswerIsShownWhileTheSummaryIsLookedFor() async throws {
        let reader = try await open()
        let bare = CitedPaper(title: "On folding", authors: ["Ada One"], year: 2001, summary: nil, address: StandInFinder.paper.address, semanticScholar: nil)
        finder.hold(after: bare)
        reader.open(try citation(0, in: reader))
        try await wait("first") { reader.lookup.phase == .found(bare, isWhole: false) }
        finder.release()
        try await wait("whole") { reader.lookup.phase == .found(StandInFinder.paper, isWhole: true) }
    }

    @Test func notFoundAndNotReachedAreToldApart() async throws {
        let reader = try await open()
        finder.reply(.success(nil))
        reader.open(try citation(0, in: reader))
        try await wait("not found") { reader.lookup.phase == .notFound }
        #expect(reader.lookup.saving == nil)
        reader.lookup.close()
        finder.reply(.failure(.unavailable))
        reader.open(try citation(1, in: reader))
        try await wait("unavailable") { reader.lookup.phase == .unavailable }
        finder.reply(.success(StandInFinder.paper))
        reader.lookup.retry()
        try await wait("again") { reader.lookup.phase == .found(StandInFinder.paper, isWhole: true) }
        #expect(finder.asked.count == 3)
    }

    @Test func aFailureAfterTheFirstAnswerKeepsIt() async throws {
        let reader = try await open()
        let bare = CitedPaper(title: "On folding", authors: ["Ada One"], year: 2001, summary: nil, address: StandInFinder.paper.address, semanticScholar: nil)
        finder.hold(after: bare)
        finder.reply(.failure(.unavailable))
        reader.open(try citation(0, in: reader))
        try await wait("first") { reader.lookup.phase == .found(bare, isWhole: false) }
        finder.release()
        try await wait("ended") { reader.lookup.phase == .found(bare, isWhole: true) }
    }

    @Test func aLateAnswerIsNotShownForAnotherCitation() async throws {
        let reader = try await open()
        finder.hold()
        model.holdReasons()
        reader.open(try citation(0, in: reader))
        try await wait("asked") { finder.asked.count == 1 && model.citations.count == 1 }
        finder.reply(.success(nil))
        model.reply(reason: "The second.")
        reader.open(try citation(1, in: reader))
        try await wait("asked again") { finder.asked.count == 2 && model.citations.count == 2 }
        finder.release()
        model.releaseReasons()
        try await wait("second") { reader.lookup.phase == .notFound && reader.lookup.reason == "The second." }
        try await Task.sleep(for: .milliseconds(60))
        #expect(reader.lookup.phase == .notFound && reader.lookup.reason == "The second.")
    }

    // MARK: Why it's cited

    @Test func onlyTheTitleTheSentencesAndTheReferenceAreSent() async throws {
        let reader = try await open()
        await reader.library.load()
        model.reply(reason: "Cited for the grain.")
        reader.open(try citation(1, in: reader))
        try await wait("reason") { reader.lookup.reason == "Cited for the grain." }
        let sent = try #require(model.citations.first)
        #expect(sent.title == "field-guide-to-paper.pdf" && sent.words == "2" && sent.reference == "[2] Bo Two. On tearing. 2002.")
        #expect(sent.before.hasSuffix("as others say [") && sent.after.hasPrefix(", 3]. See"))
    }

    @Test func withoutAReasonNothingIsSaid() async throws {
        let reader = try await open()
        model.reply(reason: nil, error: .noKey)
        reader.open(try citation(0, in: reader))
        try await wait("asked") { model.citations.count == 1 && reader.lookup.phase != .looking }
        try await Task.sleep(for: .milliseconds(40))
        #expect(reader.lookup.reason == nil)
    }

    // MARK: Saving

    @Test func savingKeepsTheReaderWhereItIs() async throws {
        let reader = try await open()
        await reader.library.load()
        reader.library.selectedBookmarkID = "b3"
        reader.open(try citation(0, in: reader))
        try await wait("not saved") { reader.lookup.saving == .notSaved }
        reader.lookup.save()
        try await wait("saved") { if case .saved = reader.lookup.saving { true } else { false } }
        #expect(reader.library.selectedBookmarkID == "b3" && reader.lookup.isOpen)
        #expect(reader.library.bookmarks.first?.webURL == StandInFinder.paper.address)
        // Another time it is known to be there.
        reader.lookup.close()
        reader.open(try citation(0, in: reader))
        try await wait("known") { if case .saved = reader.lookup.saving { true } else { false } }
        await reader.lookup.openSaved()
        #expect(reader.library.selectedBookmarkID == reader.library.bookmarks.first?.id)
    }

    @Test func aFailedSaveIsSaidAndCanBeTriedAgain() async throws {
        let reader = try await open()
        reader.open(try citation(0, in: reader))
        try await wait("not saved") { reader.lookup.saving == .notSaved }
        api.fail(.unreachable)
        reader.lookup.save()
        try await wait("failed") { reader.lookup.saving == .failed }
        // Also when it was closed meanwhile.
        reader.lookup.close()
        reader.open(try citation(0, in: reader))
        try await wait("still failed") { reader.lookup.saving == .failed }
        api.fail(nil)
        reader.lookup.save()
        try await wait("saved") { if case .saved = reader.lookup.saving { true } else { false } }
    }

    // MARK: One card at a time

    @Test func openingEitherCardClosesTheOther() async throws {
        let reader = try await open()
        reader.open(try citation(0, in: reader))
        reader.selection = [PageSpan(page: 0, range: 0..<5)]
        #expect(!reader.lookup.isOpen)
        reader.explainSelection()
        #expect(reader.explainer.isOpen && reader.openCard === reader.explainer)
        reader.open(try citation(0, in: reader))
        #expect(!reader.explainer.isOpen && reader.lookup.isOpen)
        reader.closeNote(save: true)
        #expect(reader.openCard == nil)
    }

    // MARK: The way back

    @Test func theReferencesAreShownAndThereIsAWayBack() async throws {
        let reader = try await open()
        let citation = try citation(1, in: reader)
        reader.open(citation)
        #expect(reader.wayBack == nil)
        reader.showInReferences()
        #expect(!reader.lookup.isOpen && reader.sight?.place == .destination(citation.destination) && reader.wayBack == .words(citation.spans))
        // Clicking about doesn't take it away.
        reader.closeNote(save: true)
        #expect(reader.wayBack != nil)
        reader.goBack()
        #expect(reader.wayBack == nil && reader.sight?.place == .words(citation.spans) && reader.sight?.number == 2)
    }

    @Test func anotherJumpTakesTheWayBackAway() async throws {
        let reader = try await open()
        reader.open(try citation(1, in: reader))
        reader.showInReferences()
        reader.show(Explainer.Source(page: 0, quote: "", spans: [PageSpan(page: 0, range: 0..<3)]))
        #expect(reader.wayBack == nil)
        reader.open(try citation(1, in: reader))
        reader.showInReferences()
        reader.followedLink()
        #expect(reader.wayBack == nil)
    }
}
