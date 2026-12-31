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

/// A document of its own for what is read in the background, as the one on screen belongs to the main actor. The sections are looked
/// for in the one the text was read from: PDFKit keeps how it has laid out a page, which takes it longest. Never used by two at once,
/// as the sections wait for the text.
final class BackgroundPDF: @unchecked Sendable {
    let data: Data
    private(set) lazy var document = PDFDocument(data: data)

    init(_ data: Data) { self.data = data }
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
            if lookup.isOpen, !selection.isEmpty { lookup.close() }
        }
    }
    @ObservationIgnored private(set) lazy var explainer = Explainer(reader: self, model: model)
    @ObservationIgnored private(set) lazy var lookup = CitationLookup(reader: self, finder: finder, model: model)
    @ObservationIgnored private(set) lazy var contents = ContentsList(reader: self, model: model, store: lineStore, sharing: place)
    /// Never more than one.
    var openCard: (any WordsCard)? { explainer.isOpen ? explainer : lookup.isOpen ? lookup : nil }

    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var index: Task<PDFText, Never>?
    @ObservationIgnored private let model: any ExplainModel
    @ObservationIgnored private let finder: any CitedPaperFinding
    @ObservationIgnored private let lineStore: SectionLineStore
    @ObservationIgnored private let place: SharedPlace?
    @ObservationIgnored private var citations: PDFCitations?
    /// What is at the top of the pane, as the view tells it.
    @ObservationIgnored var placeAtTop: () -> Destination? = { nil }
    @ObservationIgnored var paneHeight: () -> CGFloat = { 640 }

    init(file: PDFFile, library: Library, explaining model: any ExplainModel = Explaining.model,
         finding finder: any CitedPaperFinding = CitedPaperFinder.shared, keepingLines lineStore: SectionLineStore = Explaining.lines,
         sharingLines shared: (any SharedLines)? = nil) {
        self.file = file
        self.lineStore = lineStore
        place = shared.map { SharedPlace(bookmark: file.bookmarkID, lines: $0) }
        self.model = model
        self.finder = finder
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
        citations = PDFCitations(document)
        phase = .ready
        let copy = BackgroundPDF(data)
        let index = Task.detached(priority: .userInitiated) { PDFText(pages: Self.pageText(copy)) }
        self.index = index
        Task {
            let text = await index.value
            guard self.index == index else { return }
            self.text = text
            await placeMarks()
            // Closed meanwhile, or opened anew.
            guard self.document === document else { return }
            await contents.find(in: copy, text: text)
        }
    }

    private nonisolated static func pageText(_ copy: BackgroundPDF) -> [String] {
        guard let document = copy.document else { return [] }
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
        lookup.close()
        contents.clear()
        wayBack = nil
        loading?.cancel()
        phase = .idle
        document = nil
        citations = nil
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

    /// Clicking away, or anything else that closes a note, closes the card there is too.
    override func closeNote(save: Bool) {
        super.closeNote(save: save)
        explainer.close()
        lookup.close()
        contents.close()
    }

    // MARK: Going to a place

    /// A place to be shown. The number tells one time from the next.
    struct Sight: Equatable {
        enum Place: Equatable {
            /// These flash for a moment.
            case words([PageSpan])
            case destination(Destination)
            /// This at the top of the pane. The words there, a section's title, flash.
            case top(Destination, [PageSpan])

            var page: Int? {
                switch self {
                case .words(let spans): spans.first?.page
                case .destination(let place), .top(let place, _): place.page
                }
            }
        }
        let number: Int
        let place: Place
    }
    private(set) var sight: Sight?
    /// Over a section's title at the top of the pane.
    static let headingGap: CGFloat = 16
    /// The citation that the references were shown from, or where the reader was before they went to a section, until another place
    /// is gone to.
    private(set) var wayBack: Sight.Place?

    private func go(to place: Sight.Place) {
        sight = Sight(number: (sight?.number ?? 0) + 1, place: place)
        wayBack = nil
    }

    override func takeJump() {
        super.takeJump()
        if soughtID != nil { wayBack = nil }
    }

    /// Another link within the file was pressed, which PDFKit sees to.
    func followedLink() { wayBack = nil }

    func goBack() {
        guard let wayBack else { return }
        closeNote(save: true)
        go(to: wayBack)
    }

    /// A section chosen in the contents.
    func go(to section: PaperSection) {
        let old = placeAtTop()
        closeNote(save: true)
        go(to: .top(section.place, section.words))
        wayBack = old.map { .top($0, []) }
    }

    // MARK: Citations

    /// Nil for a link to anything else.
    func citation(of link: PDFAnnotation) -> Citation? { citations?.citation(for: link) }

    func open(_ citation: Citation) {
        closeNote(save: true)
        selection = []
        dropSelection()
        lookup.open(citation)
    }

    /// As a press on the link did before it had a card.
    func showInReferences() {
        guard let citation = lookup.citation else { return }
        lookup.close()
        go(to: .destination(citation.destination))
        wayBack = .words(citation.spans)
    }

    /// The paper's title, the citation with what is around it and the reference. Nothing else leaves the app for Gemini.
    func citationRequest(for citation: Citation, in text: PDFText) -> CitationRequest? {
        guard let words = text.quote(citation.spans)?.text else { return nil }
        let around = text.surroundings(of: citation.spans, characters: 2000)
        return CitationRequest(title: title, before: around.before, words: words, after: around.after, reference: citation.reference)
    }

    /// Its bookmark's.
    var title: String? { library.bookmarks.first { $0.id == bookmarkID }?.displayTitle }

    // MARK: Explaining

    func show(_ source: Explainer.Source) {
        explainer.close()
        go(to: .words(source.spans))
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
                              title: title,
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
