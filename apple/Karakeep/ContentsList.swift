import Foundation
import KarakeepKit
import Observation
import PDFKit

/// The sections of the open PDF, and the line written on each. Its titles come from the file. The lines are asked for the first time
/// the list is opened, and then kept and shared with the reader's other devices.
@Observable @MainActor
final class ContentsList {
    enum Phase: Equatable {
        case idle, reading, ready
        case failed(ExplainError)
    }

    private(set) var sections: [PaperSection] = []
    private(set) var lines: [PaperSection.ID: String] = [:]
    private(set) var phase = Phase.idle
    private(set) var isOpen = false
    /// The section being read when the list was opened.
    private(set) var hereID: PaperSection.ID?

    @ObservationIgnored private weak var reader: PDFReader?
    @ObservationIgnored private let model: any ExplainModel
    @ObservationIgnored private let store: SectionLineStore
    @ObservationIgnored private let place: SharedPlace?
    /// What was asked about.
    @ObservationIgnored private var paper: SectionLineStore.Paper?
    @ObservationIgnored private var text: PDFText?
    @ObservationIgnored private var key = ""
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// Goes up with each file, so that what comes late for another is known for it.
    @ObservationIgnored private var turn = 0
    /// The section last gone to, and what was at the top of the pane then.
    @ObservationIgnored private var went: PaperSection.ID?
    @ObservationIgnored private var landing: Destination?

    init(reader: PDFReader, model: any ExplainModel, store: SectionLineStore, sharing place: SharedPlace?) {
        self.reader = reader
        self.model = model
        self.store = store
        self.place = place
    }

    func open() {
        guard !sections.isEmpty, !isOpen, let reader else { return }
        reader.closeNote(save: true)
        let top = reader.placeAtTop()
        hereID = isWhereItLanded(top) ? went : top.flatMap { Self.here(in: sections, at: $0) }
        isOpen = true
        if phase != .ready {
            ask()
        } else if let paper {
            // The other devices may not have them yet.
            Task { [store, place] in _ = await store.kept(for: paper, sharing: place) }
        }
    }

    /// So that the pages show round the list.
    var mostHeight: CGFloat { max(240, 0.7 * (reader?.paneHeight() ?? 0)) }

    func close() {
        if isOpen { isOpen = false }
    }

    func go(to section: PaperSection) {
        close()
        reader?.go(to: section)
        (went, landing) = (section.id, nil)
    }

    /// The view has gone there.
    func landed() { landing = reader?.placeAtTop() }

    func keyWasSaved() {
        // What there was no key for, or not a good one.
        if isOpen, [.failed(.noKey), .failed(.keyRefused)].contains(phase) { ask() }
    }

    func retry() {
        if case .failed = phase { ask() }
    }

    // MARK: The file

    func find(in file: Data, text: PDFText) async {
        let turn = turn
        let (key, sections) = await Self.sections(of: file, text: text)
        guard self.turn == turn else { return }
        (self.key, self.text, self.sections) = (key, text, sections)
    }

    /// From a document of its own, as the one on screen belongs to the main actor.
    @concurrent private nonisolated static func sections(of file: Data, text: PDFText) async -> (String, [PaperSection]) {
        guard let document = PDFDocument(data: file) else { return ("", []) }
        return (SectionLineStore.key(of: file), PDFOutlineReader.sections(of: document, text: text))
    }

    /// The file is let go. Lines still being written are kept for it.
    func clear() {
        turn += 1
        close()
        asking = nil
        text = nil
        paper = nil
        sections = []
        lines = [:]
        phase = .idle
        (hereID, went, landing) = (nil, nil, nil)
    }

    private func ask() {
        guard asking == nil, let text else { return }
        let (turn, key, sections, title) = (turn, key, sections, reader?.title)
        asking = Task { [weak self, model, store, place] in
            let paper = await Self.paper(key: key, title: title, sections: sections, text: text)
            var lines = await store.kept(for: paper, sharing: place)
            var error: ExplainError?
            if lines == nil {
                guard self?.turn == turn else { return }
                self?.phase = .reading
                do throws(ExplainError) { lines = try await store.lines(for: paper, from: model, sharing: place) } catch let failure { error = failure }
            }
            guard let self, self.turn == turn else { return }
            asking = nil
            self.paper = paper
            self.lines = lines ?? [:]
            phase = error.map(Phase.failed) ?? .ready
        }
    }

    @concurrent private nonisolated static func paper(key: String, title: String?, sections: [PaperSection], text: PDFText) async
        -> SectionLineStore.Paper {
        .init(key: key, sections: sections, text: PaperText(title: title, sections: sections, of: text))
    }

    // MARK: You are here

    /// The last title at the top of the pane or gone by, in the order they are read.
    static func here(in sections: [PaperSection], at top: Destination) -> PaperSection.ID? {
        // A title just under the top is what is being read.
        let near = 36.0
        return sections.prefix { ($0.place.page, -$0.place.y) <= (top.page, near - top.y) }.last?.id
    }

    /// Near the end of the file a title can't come to the top.
    private func isWhereItLanded(_ top: Destination?) -> Bool {
        guard went != nil, let top, let landing else { return false }
        return top.page == landing.page && abs(top.y - landing.y) < 4
    }
}
