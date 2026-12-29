import Foundation
import KarakeepKit
import Observation
import PDFKit

/// The PDF of one bookmark.
struct PDFFile: Hashable {
    enum Source: Hashable {
        case asset(String)
        /// A paper saved as a link: the copy in Karakeep if there is one, or arXiv's.
        case paper(ArxivID)
    }

    let bookmarkID: Bookmark.ID
    let source: Source

    init(bookmarkID: Bookmark.ID, assetID: String) {
        self.bookmarkID = bookmarkID
        source = .asset(assetID)
    }

    init(bookmarkID: Bookmark.ID, paper: ArxivID) {
        self.bookmarkID = bookmarkID
        source = .paper(paper)
    }
}

/// One PDF being read: the file, its text and its highlights.
@Observable @MainActor
final class PDFReader: HighlightKeeper {
    enum Phase: Equatable {
        case idle, loading, ready, locked, unreadable
        case failed(KarakeepError)
    }

    let file: PDFFile
    private(set) var phase = Phase.idle
    private(set) var document: PDFDocument?
    private(set) var text: PDFText?

    /// The selected text, as the view reports it.
    var selection: [PageSpan] = [] {
        didSet {
            // Others than those explained: those the view may tell of once more before it drops them.
            if explainer.isOpen, !selection.isEmpty, selection != explainer.spans { explainer.close() }
        }
    }
    @ObservationIgnored private(set) lazy var explainer = Explainer(reader: self, model: model)

    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var index: Task<PDFText, Never>?
    @ObservationIgnored private let model: any ExplainModel

    init(file: PDFFile, library: Library, explaining model: any ExplainModel = Explaining.model) {
        self.file = file
        self.model = model
        super.init(bookmarkID: file.bookmarkID, library: library)
    }

    override var hasNoText: Bool { text?.isEmpty == true }
    override var canHighlight: Bool { !selection.isEmpty && !hasNoText }

    // MARK: Loading

    func load() {
        switch phase {
        case .loading, .ready: return
        case .idle, .locked, .unreadable, .failed: break
        }
        phase = .loading
        loadHighlights()
        loading = Task {
            do throws(KarakeepError) {
                let data = try await library.data(of: file)
                if Task.isCancelled { return }
                open(data)
            } catch {
                if Task.isCancelled { return }
                phase = .failed(error)
            }
        }
    }

    private func open(_ data: Data) {
        guard let document = PDFDocument(data: data), document.isLocked || document.pageCount > 0 else {
            phase = .unreadable
            return
        }
        guard !document.isLocked else {
            phase = .locked
            return
        }
        self.document = document
        phase = .ready
        let index = Task.detached(priority: .userInitiated) { PDFText(pages: Self.pageText(data)) }
        self.index = index
        Task {
            text = await index.value
            await placeMarks()
        }
    }

    /// From a document of its own, as the one on screen belongs to the main actor.
    private nonisolated static func pageText(_ data: Data) -> [String] {
        guard let document = PDFDocument(data: data) else { return [] }
        return (0..<document.pageCount).map { number in
            autoreleasepool { document.page(at: number)?.string ?? "" }
        }
    }

    override func placeMarks() async {
        guard let text else { return }
        let wanted = unknown.compactMap(\.stored)
        guard !wanted.isEmpty else { return }
        let places = await Self.place(wanted, in: text)
        for mark in unknown {
            if let id = mark.stored?.id, let place = places[id] { setPlace(place, of: mark.id) }
        }
    }

    @concurrent private nonisolated static func place(_ highlights: [Highlight], in text: PDFText) async -> [Highlight.ID: Place] {
        Dictionary(highlights.map { ($0.id, text.place($0).map(Place.at) ?? .nowhere) }, uniquingKeysWith: { first, _ in first })
    }

    /// The view is going. The file is let go; anything unsaved stays, and saving carries on.
    func close() {
        stopReading()
        explainer.close()
        loading?.cancel()
        phase = .idle
        document = nil
        selection = []
    }

    // MARK: Changes

    /// Highlights the selection; with `note` it then opens the note.
    override func highlightSelection(_ color: HighlightColor, note: Bool) {
        let spans = selection
        guard document != nil, !spans.isEmpty, !hasNoText else { return }
        selection = []
        dropSelection()
        let id: Mark.ID
        if let same = marks.first(where: { $0.place == .at(spans) }) {
            id = same.id
            if !note { setColor(color, of: id) }
        } else {
            let mark = Mark(spans: spans, color: color)
            id = mark.id
            add(mark)
        }
        if note { openNote(id) }
    }

    /// Clicking away, or anything else that closes a note, closes an explanation too.
    override func closeNote(save: Bool) {
        super.closeNote(save: save)
        explainer.close()
    }

    // MARK: Explaining

    /// Words to be shown for a moment. The number tells one time from the next.
    struct Sight: Equatable {
        let number: Int
        let spans: [PageSpan]
    }
    private(set) var sight: Sight?

    func show(_ source: Explainer.Source) {
        explainer.close()
        sight = Sight(number: (sight?.number ?? 0) + 1, spans: source.spans)
    }

    var canExplain: Bool { document != nil && canHighlight }

    func explainSelection() {
        let spans = selection
        guard canExplain else { return }
        closeNote(save: true)
        selection = []
        dropSelection()
        explainer.open(spans)
    }

    /// Once it has been read.
    func wholeText() async -> PDFText? { await index?.value }

    /// The words, what is around them, and the paper's title and abstract. Nothing else leaves the app.
    func explainRequest(for spans: [PageSpan], in text: PDFText) -> ExplainRequest? {
        guard let selection = text.quote(spans)?.text else { return nil }
        let around = text.surroundings(of: spans, characters: 6000)
        var picture: Data?
        if Explainer.isMathematics(selection), spans.count == 1, let page = document?.page(at: spans[0].page),
           let area = page.selection(for: NSRange(spans[0].range))?.bounds(for: page) {
            picture = Explainer.picture(of: area, on: page)
        }
        return ExplainRequest(selection: selection, before: around.before, after: around.after,
                              title: library.bookmarks.first { $0.id == bookmarkID }?.displayTitle,
                              abstract: text.abstract, picture: picture)
    }

    /// Keeps the note there may be, with the new one under it.
    func addNote(_ note: String, to spans: [PageSpan]) {
        if let same = marks.first(where: { $0.place == .at(spans) }) {
            setNote([cardNote(of: same)?.nonBlank, note].compactMap(\.self).joined(separator: "\n\n"), of: same.id)
        } else {
            var mark = Mark(spans: spans, color: .yellow)
            mark.note = note
            add(mark)
        }
    }

    override func quote(of mark: Mark) async -> Quote? {
        guard case .at(let spans) = mark.place, let index else { return nil }
        return await index.value.quote(spans)
    }
}

extension Library {
    fileprivate func data(of file: PDFFile) async throws(KarakeepError) -> Data {
        switch file.source {
        case .asset(let id): return try await pdfData(id: id)
        case .paper(let id):
            guard let bookmark = bookmarks.first(where: { $0.id == file.bookmarkID }) else { throw .paperUnavailable }
            return try await papers.pdf(id, for: bookmark)
        }
    }
}
