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
    var selection: [PageSpan] = []

    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var index: Task<PDFText, Never>?

    init(file: PDFFile, library: Library) {
        self.file = file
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
