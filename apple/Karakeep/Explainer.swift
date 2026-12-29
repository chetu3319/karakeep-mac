import CoreGraphics
import Foundation
import ImageIO
import KarakeepKit
import Observation
import PDFKit
import UniformTypeIdentifiers

/// The one explanation open over a PDF: what is explained, how, and what came of it. Nothing is asked of the model before the
/// reader wants it, and nothing is kept once this is closed, unless they save it as a note.
@Observable @MainActor
final class Explainer {
    enum Phase: Equatable {
        case writing
        case ready(Explanation, source: Source?)
        case failed(ExplainError)
    }

    /// The sentence of the paper that an explanation rests on, found there.
    struct Source: Equatable {
        let page: Int
        let quote: String
        let spans: [PageSpan]
    }

    /// The words explained. Empty while closed.
    private(set) var spans: [PageSpan] = []
    private(set) var style = ExplainStyle.plain
    private(set) var phase = Phase.writing
    var isOpen: Bool { !spans.isEmpty }
    /// Another number for each time it is opened.
    private(set) var opened = 0
    /// Where the words are in the pane, line by line from its top left, as the view last put them.
    var lines: [CGRect] = []
    /// Where the card is there.
    @ObservationIgnored var card = CGRect.zero

    @ObservationIgnored private weak var reader: PDFReader?
    @ObservationIgnored private let model: any ExplainModel
    @ObservationIgnored private var answers: [ExplainStyle: Phase] = [:]
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// Goes up whenever something else is wanted, so that a late answer is known for one.
    @ObservationIgnored private var turn = 0

    init(reader: PDFReader, model: any ExplainModel) {
        self.reader = reader
        self.model = model
    }

    func open(_ spans: [PageSpan]) {
        close()
        self.spans = spans
        opened += 1
        if isOpen { ask() }
    }

    /// The chosen one again goes back to the first answer.
    func choose(_ style: ExplainStyle) {
        guard isOpen else { return }
        self.style = style == self.style ? .plain : style
        if let answer = answers[self.style] {
            stop()
            phase = answer
        } else {
            ask()
        }
    }

    func retry() {
        if case .failed = phase { ask() }
    }

    func close() {
        stop()
        spans = []
        lines = []
        card = .zero
        style = .plain
        phase = .writing
        answers = [:]
    }

    /// As the note of the words explained: a new yellow highlight, or the one that is there, whose note is kept.
    func saveAsNote() {
        guard let reader, isOpen, case .ready(let explanation, _) = phase else { return }
        let spans = spans
        close()
        reader.addNote(explanation.text, to: spans)
    }

    private func stop() {
        turn += 1
        asking?.cancel()
    }

    private func ask() {
        stop()
        phase = .writing
        let (turn, style, spans) = (turn, style, spans)
        asking = Task { [weak self, weak reader, model] in
            var phase = Phase.failed(.failed)
            if let text = await reader?.wholeText(), let request = reader?.explainRequest(for: spans, in: text) {
                do throws(ExplainError) {
                    let explanation = try await model.explain(request, style: style)
                    phase = .ready(explanation, source: Self.source(of: explanation, in: text, for: spans))
                } catch { phase = .failed(error) }
            }
            guard let self, self.turn == turn else { return }
            if case .ready = phase { answers[style] = phase }
            self.phase = phase
        }
    }

    /// None if the words aren't in the paper, or are only those being explained.
    private static func source(of explanation: Explanation, in text: PDFText, for spans: [PageSpan]) -> Source? {
        guard let quote = explanation.quote, let found = text.find(quote), let first = found.first,
              !found.allSatisfy({ part in spans.contains { $0.page == part.page && $0.range.contains(part.range) } }) else { return nil }
        return Source(page: first.page, quote: quote, spans: found)
    }

    // MARK: Mathematics

    /// Whether the words are, or have in them, a formula, whose text a PDF jumbles.
    static func isMathematics(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            scalar.properties.generalCategory == .mathSymbol && !"|~<>+".unicodeScalars.contains(scalar)
                || (0x370...0x3FF).contains(scalar.value) || (0x1D400...0x1D7FF).contains(scalar.value)
        }
    }

    /// The area as it is in the file, without highlights or anything else of the reader's.
    static func picture(of area: CGRect, on page: PDFPage) -> Data? {
        // A turned page would come out on its side.
        guard page.rotation == 0, let file = page.pageRef else { return nil }
        let area = area.insetBy(dx: -8, dy: -8)
        // As sharp as print, but not huge.
        let scale = min(3, 1600 / max(area.width, area.height))
        guard let context = CGContext(data: nil, width: Int(area.width * scale), height: Int(area.height * scale), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -area.minX, y: -area.minY)
        context.drawPDFPage(file)
        let data = NSMutableData()
        guard let image = context.makeImage(),
              let png = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(png, image, nil)
        return CGImageDestinationFinalize(png) ? data as Data : nil
    }
}
