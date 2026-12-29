import CoreGraphics
import Foundation
import KarakeepKit
import Observation

/// The one card that floats by some words of the pages: an explanation or a citation.
@MainActor protocol WordsCard: AnyObject {
    /// The words it is about. Empty while closed.
    var spans: [PageSpan] { get }
    /// Another number for each time it is opened.
    var opened: Int { get }
    /// Where the words are in the pane, line by line from its top left, as the view last put them.
    var lines: [CGRect] { get set }
    /// Where the card is there.
    var card: CGRect { get set }
    /// Whether its own text scrolls. If not, a scroll over it is the pages'.
    var scrolls: Bool { get }
    func close()
}

extension WordsCard {
    var isOpen: Bool { !spans.isEmpty }
    var scrolls: Bool { false }
}

/// The one citation open over a PDF: what is printed of it, the paper it is, whether that is saved and what it is cited for. Nothing
/// is asked of anyone before it is opened.
@Observable @MainActor
final class CitationLookup: WordsCard {
    enum Phase: Equatable {
        case looking
        /// Not whole while its summary is still looked for.
        case found(CitedPaper, isWhole: Bool)
        case notFound, unavailable
    }

    enum Saving: Equatable {
        /// Karakeep is asked whether it has it.
        case checking
        case notSaved, saving, failed
        case saved(Bookmark.ID)
    }

    private(set) var citation: Citation?
    private(set) var phase = Phase.looking
    /// What it is cited for, by Gemini. Nil until that is known, and if it can't be.
    private(set) var reason: String?
    private(set) var opened = 0
    var lines: [CGRect] = []
    @ObservationIgnored var card = CGRect.zero
    @ObservationIgnored var scrolls = false

    var spans: [PageSpan] { citation?.spans ?? [] }

    var paper: CitedPaper? {
        if case .found(let paper, _) = phase { paper } else { nil }
    }

    /// Nil while there is no paper to save.
    var saving: Saving? { paper.map { savings[$0.address] ?? .checking } }

    /// Kept while the PDF is open, as a save goes on when its card is closed.
    private var savings: [URL: Saving] = [:]

    @ObservationIgnored private weak var reader: PDFReader?
    @ObservationIgnored private let library: Library
    @ObservationIgnored private let finder: any CitedPaperFinding
    @ObservationIgnored private let model: any ExplainModel
    @ObservationIgnored private var asking: [Task<Void, Never>] = []
    /// Goes up whenever something else is wanted, so that a late answer is known for one.
    @ObservationIgnored private var turn = 0

    init(reader: PDFReader, finder: any CitedPaperFinding, model: any ExplainModel) {
        self.reader = reader
        library = reader.library
        self.finder = finder
        self.model = model
    }

    func open(_ citation: Citation) {
        close()
        self.citation = citation
        guard isOpen else { return }
        opened += 1
        look(for: citation)
        askReason(for: citation)
    }

    func retry() {
        guard let citation, phase == .unavailable else { return }
        look(for: citation)
    }

    func close() {
        turn += 1
        asking.forEach { $0.cancel() }
        asking = []
        citation = nil
        lines = []
        card = .zero
        scrolls = false
        phase = .looking
        reason = nil
    }

    private func look(for citation: Citation) {
        phase = .looking
        let turn = turn
        asking.append(Task { [weak self, finder] in
            let phase: Phase
            let first: @Sendable (CitedPaper) async -> Void = { [weak self] in await self?.found($0, isWhole: false, turn) }
            do throws(LookupError) {
                let paper = try await finder.paper(for: Reference(citation.reference), meanwhile: first)
                phase = paper.map { .found($0, isWhole: true) } ?? .notFound
            } catch { phase = .unavailable }
            guard let self, self.turn == turn else { return }
            if case .found(let paper, _) = phase {
                found(paper, isWhole: true, turn)
            } else if let paper {
                // What was found first is still right.
                found(paper, isWhole: true, turn)
            } else {
                self.phase = phase
            }
        })
    }

    private func found(_ paper: CitedPaper, isWhole: Bool, _ turn: Int) {
        guard self.turn == turn else { return }
        let isNew = self.paper?.address != paper.address
        phase = .found(paper, isWhole: isWhole)
        if isNew { check(paper.address) }
    }

    private func askReason(for citation: Citation) {
        let turn = turn
        asking.append(Task { [weak self, weak reader, model] in
            guard let text = await reader?.wholeText(), let request = reader?.citationRequest(for: citation, in: text),
                  let reason = try? await model.reason(for: request) else { return }
            guard let self, self.turn == turn else { return }
            self.reason = reason
        })
    }

    // MARK: Saving

    private func check(_ address: URL) {
        switch savings[address] {
        // A failure is still to be told.
        case .saving, .failed, .checking: return
        case nil, .notSaved, .saved: break
        }
        savings[address] = .checking
        Task {
            let id = await library.savedID(of: address)
            guard savings[address] == .checking else { return }
            savings[address] = id.map(Saving.saved) ?? .notSaved
        }
    }

    /// The paper being read stays open, and in its place.
    func save() {
        guard let address = paper?.address, saving == .notSaved || saving == .failed else { return }
        savings[address] = .saving
        Task {
            do throws(AddFailure) {
                savings[address] = .saved(try await library.addQuietly(address).id)
            } catch { savings[address] = .failed }
        }
    }

    func openSaved() async {
        guard let paper, case .saved(let id) = saving else { return }
        await library.open(id, title: paper.title)
    }
}

/// What finds cited papers in this app.
@MainActor enum CitedPaperFinder {
    /// One for all papers read, as it keeps its answers. The sample library and the tests contact nothing.
    static let shared: any CitedPaperFinding = {
        #if DEBUG
        if KarakeepApp.isHostingTests || KarakeepApp.usesSampleLibrary { return SamplePaperFinder() }
        #endif
        return CitedPapers(arxiv: KarakeepApp.arxiv ?? ArxivService())
    }()
}

#if DEBUG
/// For `-sampleLibrary`: the papers of the sample PDF's citations, which say what they are.
struct SamplePaperFinder: CitedPaperFinding {
    func paper(for reference: Reference, meanwhile: @escaping @Sendable (CitedPaper) async -> Void) async throws(LookupError) -> CitedPaper? {
        try? await Task.sleep(for: .milliseconds(700))
        return PreviewCitations.papers.first { reference.text.contains($0.title) }
    }
}
#endif
