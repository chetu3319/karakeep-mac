import Foundation
import KarakeepKit
import PDFKit
import Testing
@testable import Karakeep

/// Answers with whatever it is told to, at once or when released.
final class StandInExplainer: ExplainModel, @unchecked Sendable {
    typealias Asked = (request: ExplainRequest, style: ExplainStyle)
    private let lock = NSLock()
    private var _asked: [Asked] = []
    private var holding = false
    private var answer: @Sendable (ExplainStyle) -> Result<Explanation, ExplainError> = {
        .success(Explanation(text: "An answer, \($0).", quote: nil))
    }

    var asked: [Asked] { lock.withLock { _asked } }
    func hold() { lock.withLock { holding = true } }
    func release() { lock.withLock { holding = false } }
    func reply(_ answer: @escaping @Sendable (ExplainStyle) -> Result<Explanation, ExplainError>) { lock.withLock { self.answer = answer } }

    private var _citations: [CitationRequest] = []
    private var holdingReasons = false
    private var reason: Result<String?, ExplainError> = .success(nil)

    var citations: [CitationRequest] { lock.withLock { _citations } }
    func holdReasons() { lock.withLock { holdingReasons = true } }
    func releaseReasons() { lock.withLock { holdingReasons = false } }
    func reply(reason: String?, error: ExplainError? = nil) { lock.withLock { self.reason = error.map { .failure($0) } ?? .success(reason) } }

    func reason(for citation: CitationRequest) async throws(ExplainError) -> String? {
        let reason = lock.withLock { _citations.append(citation); return self.reason }
        while lock.withLock({ holdingReasons }) { await Task.detached { try? await Task.sleep(for: .milliseconds(5)) }.value }
        return try reason.get()
    }

    private var _papers: [PaperText] = []
    private var holdingLines = false
    private var lines: Result<[Int: String], ExplainError> = .success([0: "Paper is flat.", 1: "It is wetted."])

    var papers: [PaperText] { lock.withLock { _papers } }
    func holdLines(_ holds: Bool) { lock.withLock { holdingLines = holds } }
    func reply(lines: Result<[Int: String], ExplainError>) { lock.withLock { self.lines = lines } }

    func lines(for paper: PaperText) async throws(ExplainError) -> [Int: String] {
        let lines = lock.withLock { _papers.append(paper); return self.lines }
        while lock.withLock({ holdingLines }) { await Task.detached { try? await Task.sleep(for: .milliseconds(5)) }.value }
        return try lines.get()
    }

    func explain(_ request: ExplainRequest, style: ExplainStyle) async throws(ExplainError) -> Explanation {
        // What was to be answered when it was asked.
        let answer = lock.withLock { _asked.append((request, style)); return self.answer }
        // Deaf to being cancelled, as the worst model would be.
        while lock.withLock({ holding }) { await Task.detached { try? await Task.sleep(for: .milliseconds(5)) }.value }
        return try answer(style).get()
    }
}

private let pages = [
    "Alpha page one.\nThe quick brown fox jumps over the lazy dog and keeps running until the very end of this page",
    "and carries on here on page two.\nThe quick brown fox rests.",
]

@MainActor @Suite struct ExplainerTests {
    private let model = StandInExplainer()
    private let api: PDFAPI

    init() { api = PDFAPI(PreviewPDF.data(pages)) }

    private func open() async throws -> PDFReader {
        let reader = PDFReader(file: PDFFile(bookmarkID: "b3", assetID: "a1"), library: Library(client: api), explaining: model)
        reader.load()
        try await wait("load") { reader.phase == .ready && reader.text != nil }
        return reader
    }

    private func spans(_ words: String, page: Int = 0, in reader: PDFReader) throws -> [PageSpan] {
        let range = try #require(reader.document?.page(at: page)?.string as NSString?).range(of: words)
        try #require(range.location != NSNotFound)
        return [PageSpan(page: page, range: range.location..<range.upperBound)]
    }

    private func explained(_ words: String = "lazy dog", in reader: PDFReader) async throws {
        reader.selection = try spans(words, in: reader)
        reader.explainSelection()
        try await wait("answer") { reader.explainer.phase != .writing }
    }

    @Test func nothingIsAskedBeforeItIsWanted() async throws {
        let reader = try await open()
        #expect(!reader.canExplain && !reader.explainer.isOpen)
        reader.selection = try spans("lazy dog", in: reader)
        #expect(reader.canExplain && !reader.explainer.isOpen)
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.asked.isEmpty)
        reader.explainSelection()
        #expect(reader.explainer.isOpen && reader.explainer.phase == .writing)
        // Used, as by a highlight.
        #expect(reader.selection.isEmpty && reader.selectionsUsed == 1)
        try await wait("answer") { reader.explainer.phase != .writing }
        #expect(reader.explainer.phase == .ready(Explanation(text: "An answer, plain.", quote: nil), source: nil))
        #expect(model.asked.count == 1)
        let asked = try #require(model.asked.first)
        #expect(asked.request.selection == "lazy dog" && asked.style == .plain)
        #expect(asked.request.before.hasSuffix("jumps over the "))
        #expect(asked.request.after.contains("end of this page\nand carries on here"))
        #expect(asked.request.abstract?.hasPrefix("Alpha page one.") == true && asked.request.picture == nil)
    }

    @Test func aSelectionAcrossPagesIsExplainedWhole() async throws {
        let reader = try await open()
        reader.selection = try spans("end of this page", in: reader) + spans("and carries on", page: 1, in: reader)
        reader.explainSelection()
        try await wait("answer") { reader.explainer.phase != .writing }
        #expect(model.asked.first?.request.selection == "end of this page\nand carries on")
        reader.explainer.saveAsNote()
        try await wait("saved") { !reader.isSaving }
        #expect(api.highlights.map(\.text) == ["end of this page\nand carries on"])
    }

    @Test func aLateAnswerNeverAppears() async throws {
        let reader = try await open()
        model.hold()
        model.reply { _ in .success(Explanation(text: "Late.", quote: nil)) }
        reader.selection = try spans("lazy dog", in: reader)
        reader.explainSelection()
        try await wait("asked") { model.asked.count == 1 }
        reader.explainer.close()
        #expect(!reader.explainer.isOpen)
        model.reply { _ in .success(Explanation(text: "Of the fox.", quote: nil)) }
        reader.selection = try spans("quick brown fox", in: reader)
        reader.explainSelection()
        try await wait("asked again") { model.asked.count == 2 }
        #expect(reader.explainer.phase == .writing)
        model.release()
        try await wait("answer") { reader.explainer.phase != .writing }
        try await Task.sleep(for: .milliseconds(50))
        #expect(reader.explainer.phase == .ready(Explanation(text: "Of the fox.", quote: nil), source: nil))
    }

    @Test func aStyleIsAskedForOnceAndChosenAgainGoesBack() async throws {
        let reader = try await open()
        try await explained(in: reader)
        let explainer = reader.explainer
        explainer.choose(.simpler)
        #expect(explainer.style == .simpler && explainer.phase == .writing)
        try await wait("simpler") { explainer.phase != .writing }
        explainer.choose(.simpler)
        #expect(explainer.style == .plain)
        #expect(explainer.phase == .ready(Explanation(text: "An answer, plain.", quote: nil), source: nil))
        explainer.choose(.simpler)
        #expect(explainer.phase == .ready(Explanation(text: "An answer, simpler.", quote: nil), source: nil))
        #expect(model.asked.map(\.style) == [.plain, .simpler])
    }

    @Test func aFailureCanBeTriedAgain() async throws {
        let reader = try await open()
        model.reply { _ in .failure(.offline) }
        try await explained(in: reader)
        #expect(reader.explainer.phase == .failed(.offline))
        reader.explainer.saveAsNote()
        #expect(reader.explainer.isOpen && reader.marks.isEmpty)
        model.reply { _ in .success(Explanation(text: "Now.", quote: nil)) }
        reader.explainer.retry()
        #expect(reader.explainer.phase == .writing)
        try await wait("answer") { reader.explainer.phase != .writing }
        #expect(reader.explainer.phase == .ready(Explanation(text: "Now.", quote: nil), source: nil))
    }

    @Test func aSourceIsOnlyWhatIsInThePaper() async throws {
        let reader = try await open()
        model.reply { style in
            .success(Explanation(text: "Yes.", quote: style == .plain ? "carries on here on page two." : "the fox never rests at all"))
        }
        try await explained(in: reader)
        guard case .ready(_, let source?) = reader.explainer.phase else { Issue.record("no source"); return }
        #expect(source.page == 1 && source.quote == "carries on here on page two.")
        #expect(source.spans == (try spans("carries on here on page two.", page: 1, in: reader)))
        reader.explainer.choose(.simpler)
        try await wait("simpler") { reader.explainer.phase != .writing }
        guard case .ready(_, nil) = reader.explainer.phase else { Issue.record("a source that isn't there"); return }
    }

    @Test func theWordsThemselvesAreNoSource() async throws {
        let reader = try await open()
        model.reply { _ in .success(Explanation(text: "Yes.", quote: "quick brown fox jumps over")) }
        try await explained("The quick brown fox jumps over the lazy dog", in: reader)
        guard case .ready(_, nil) = reader.explainer.phase else { Issue.record("its own source"); return }
    }

    @Test func savedAsANoteOnAYellowHighlight() async throws {
        let reader = try await open()
        try await explained(in: reader)
        reader.explainer.saveAsNote()
        #expect(!reader.explainer.isOpen && reader.openID == nil)
        try await wait("saved") { !reader.isSaving }
        #expect(api.writes.count == 1)
        let saved = try #require(api.highlights.first)
        #expect(saved.text == "lazy dog" && saved.color == .yellow && saved.note == "An answer, plain.")
    }

    @Test func aNoteThereIsKept() async throws {
        let reader = try await open()
        reader.selection = try spans("lazy dog", in: reader)
        reader.highlightSelection(.green, note: false)
        try await explained(in: reader)
        reader.explainer.saveAsNote()
        #expect(reader.marks.map(\.note) == ["An answer, plain."] && reader.marks.map(\.color) == [.green])
        try await explained(in: reader)
        reader.explainer.choose(.example)
        try await wait("example") { reader.explainer.phase != .writing }
        reader.explainer.saveAsNote()
        #expect(reader.marks.map(\.note) == ["An answer, plain.\n\nAn answer, example."])
        try await wait("saved") { !reader.isSaving }
        #expect(api.highlights.count == 1)
    }

    @Test func aNoteAndAnExplanationAreNeverBothOpen() async throws {
        let reader = try await open()
        reader.selection = try spans("quick brown fox", in: reader)
        reader.highlightSelection(note: true)
        reader.draft = "Typed"
        try await explained(in: reader)
        #expect(reader.openID == nil && reader.marks.first?.note == "Typed" && reader.explainer.isOpen)
        reader.openNote(try #require(reader.marks.first?.id))
        #expect(reader.openID != nil && !reader.explainer.isOpen)
    }

    @Test func aNewSelectionClosesIt() async throws {
        let reader = try await open()
        try await explained(in: reader)
        // The view may tell of the old one once more, and of its going.
        reader.selection = try spans("lazy dog", in: reader)
        reader.selection = []
        #expect(reader.explainer.isOpen)
        reader.selection = try spans("quick", in: reader)
        #expect(!reader.explainer.isOpen)
    }

    @Test func leavingStopsIt() async throws {
        let reader = try await open()
        model.hold()
        reader.selection = try spans("lazy dog", in: reader)
        reader.explainSelection()
        try await wait("asked") { model.asked.count == 1 }
        reader.close()
        #expect(!reader.explainer.isOpen)
        model.release()
        try await Task.sleep(for: .milliseconds(50))
        #expect(!reader.explainer.isOpen && reader.marks.isEmpty)
    }

    @Test func mathematicsIsAlsoGivenAsAPicture() async throws {
        #expect(Explainer.isMathematics("Attention(Q,K,V) = softmax(QKT/√dk)V"))
        #expect(Explainer.isMathematics("mt ← β1 · mt−1"))
        #expect(!Explainer.isMathematics("We found a 3% rise, in 2 of 5 cases (p. 4)."))
        let equations = PDFAPI(PreviewPDF.data(["Where the loss is\nE = m c + k\nfor all of them"]))
        let reader = PDFReader(file: PDFFile(bookmarkID: "b3", assetID: "a1"), library: Library(client: equations), explaining: model)
        reader.load()
        try await wait("load") { reader.phase == .ready && reader.text != nil }
        try await explained("E = m c + k", in: reader)
        let picture = try #require(model.asked.first?.request.picture)
        #expect(picture.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }

    @Test func aPDFWithoutTextOffersNothing() async throws {
        let empty = PDFAPI(PreviewPDF.data([""]))
        let reader = PDFReader(file: PDFFile(bookmarkID: "b3", assetID: "a1"), library: Library(client: empty), explaining: model)
        reader.load()
        try await wait("load") { reader.phase == .ready && reader.text != nil }
        reader.selection = [PageSpan(page: 0, range: 0..<1)]
        #expect(!reader.canExplain)
        reader.explainSelection()
        #expect(!reader.explainer.isOpen)
    }
}
