import KarakeepKit
import PDFKit
import SwiftUI

#if os(macOS)
typealias PlatformColor = NSColor
#else
typealias PlatformColor = UIColor
#endif

/// The colour on one line of a highlight. It is only ever on the copy on screen; the file is not changed.
///
/// PDFKit paints a highlight itself, over the page as a marker would, and on screen ignores a drawing of one's own.
final class MarkAnnotation: PDFAnnotation {
    struct Look: Equatable {
        var color: HighlightColor
        /// Not yet on the server: a dashed outline and no fill.
        var pending: Bool
        /// On a dark page.
        var isOnDark = false
    }

    private(set) var markID = ""
    private(set) var line = CGRect.zero
    private(set) var look = Look(color: .yellow, pending: false)

    convenience init(markID: String, line: CGRect, look: Look) {
        self.init(bounds: line, forType: .highlight, withProperties: nil)
        self.markID = markID
        self.line = line
        self.look = look
        // A dark page has a `DarkFill` to show it, as PDFKit's own would multiply it away. This one is still what is clicked.
        color = look.pending || look.isOnDark ? .clear : Self.shade("mark-\(look.color.rawValue)")
    }

    /// For the page there is, which may be light in dark mode.
    static func shade(_ token: String, isOnDark: Bool = false) -> PlatformColor {
        (isOnDark ? onDark : onLight)[token] ?? .black
    }

    // Read once: they are asked for with every step of a scroll.
    private static let onLight = Palette.tokens.compactMapValues { color(written: $0.light) }
    private static let onDark = Palette.tokens.compactMapValues { color(written: $0.dark) }

    private static func color(written: String) -> PlatformColor? {
        Palette.parse(written).map { PlatformColor(red: $0.red / 255, green: $0.green / 255, blue: $0.blue / 255, alpha: $0.alpha) }
    }
}

/// Dashes around a highlight still saving, which its colour can't say. Dots under a noted one are drawn with the
/// line to its note (`NoteLayer`): PDFKit keeps an annotation's drawing at the page's own size, which blurs dots.
final class PendingOutline: PDFAnnotation {
    // Set once, before the annotation is on a page: PDFKit draws off the main actor.
    private(set) var line = CGRect.zero
    private var stroke = PlatformColor.clear.cgColor

    convenience init(line: CGRect, isOnDark: Bool) {
        // A stamp is one that PDFKit leaves to us, with room for the outline.
        self.init(bounds: line.insetBy(dx: -3, dy: -4), forType: .stamp, withProperties: nil)
        self.line = line
        stroke = MarkAnnotation.shade("ink-muted", isOnDark: isOnDark).cgColor
    }

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard let page else { return }
        context.saveGState()
        defer { context.restoreGState() }
        page.transform(context, for: box)
        context.setStrokeColor(stroke)
        context.setLineWidth(Dots.pending.dotSize)
        context.setLineDash(phase: 0, lengths: Dots.pending.style.dash)
        context.stroke(line.insetBy(dx: -1, dy: -1))
    }
}

/// A mark's colour on a dark page: the theme's translucent one, over the words.
final class DarkFill: PDFAnnotation {
    // Set once, before the annotation is on a page: PDFKit draws off the main actor.
    private var fill = PlatformColor.clear.cgColor

    convenience init(line: CGRect, color: HighlightColor) {
        self.init(bounds: line, forType: .stamp, withProperties: nil)
        fill = MarkAnnotation.shade("mark-\(color.rawValue)", isOnDark: true).cgColor
    }

    /// Over a mark for a moment, to show which one was gone to.
    convenience init(flash line: CGRect, isOnDark: Bool) {
        self.init(bounds: line, forType: .stamp, withProperties: nil)
        fill = Self.flash(isOnDark: isOnDark).cgColor
    }

    static let flashTime = Duration.milliseconds(900)
    static func flash(isOnDark: Bool) -> PlatformColor { MarkAnnotation.shade("ink", isOnDark: isOnDark).withAlphaComponent(0.16) }

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard let page else { return }
        context.saveGState()
        defer { context.restoreGState() }
        page.transform(context, for: box)
        context.setFillColor(fill)
        context.fill(bounds)
    }
}

/// Under the words that a card is about. It is no mark: there is nothing to click, and nothing is saved.
final class CardWords: PDFAnnotation {
    // Set once, before the annotation is on a page: PDFKit draws off the main actor.
    private var fill: CGColor?

    /// Violet for an explanation, as that is AI's; grey for a citation.
    convenience init(line: CGRect, isAI: Bool, isOnDark: Bool) {
        guard isAI else {
            self.init(bounds: line, forType: .stamp, withProperties: nil)
            fill = DarkFill.flash(isOnDark: isOnDark).cgColor
            return
        }
        // On a light page PDFKit's own highlight, as marks are; on a dark one that would hide them.
        self.init(bounds: line, forType: isOnDark ? .stamp : .highlight, withProperties: nil)
        if isOnDark { fill = Self.darkShade.cgColor } else { color = MarkAnnotation.shade("violet-soft") }
    }

    /// `violet-soft` is opaque, and would cover the words.
    static let darkShade = MarkAnnotation.shade("violet", isOnDark: true).withAlphaComponent(0.38)

    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        guard let fill else { return super.draw(with: box, in: context) }
        guard let page else { return }
        context.saveGState()
        defer { context.restoreGState() }
        page.transform(context, for: box)
        context.setFillColor(fill)
        context.fill(bounds)
    }
}

/// PDFKit's dark mode, which Preview has too: print turned light on a dark page, sharp, with hues kept and pictures left alone.
/// It isn't in PDFKit's public headers (as of macOS 27), so it is asked for first; without it pages stay as they are in the file.
/// A filter over the pages does the same with public means, but blurs them.
enum DarkPages {
    private static let allows = "allowsDarkAppearanceContent"
    private static let paper = "darkModeBackgroundColor"

    /// False if this system can't.
    @MainActor static func set(_ isDark: Bool, on view: PDFView) -> Bool {
        guard view.responds(to: NSSelectorFromString("setAllowsDarkAppearanceContent:")),
              view.responds(to: NSSelectorFromString("setDarkModeBackgroundColor:")) else { return false }
        view.setValue(MarkAnnotation.shade("paper-raised", isOnDark: true), forKey: paper)
        view.setValue(isDark, forKey: allows)
        return true
    }
}

/// Between places on the pages and the reader's.
extension PDFView {
    /// The link within the file under a point of the view, if there is one.
    func link(at point: CGPoint) -> PDFAnnotation? {
        guard let page = page(for: point, nearest: false) else { return nil }
        let onPage = convert(point, to: page)
        return page.annotations.last { $0.isLinkWithin && $0.bounds.contains(onPage) }
    }

    /// Where PDFKit goes when a link is pressed.
    func go(to destination: Destination) {
        guard let page = document?.page(at: destination.page) else { return }
        go(to: PDFDestination(page: page, at: CGPoint(x: destination.x ?? kPDFDestinationUnspecifiedValue, y: destination.y)))
    }

    func lines(of spans: [PageSpan]) -> [(PDFPage, CGRect)] {
        spans.flatMap { span -> [(PDFPage, CGRect)] in
            guard let page = document?.page(at: span.page),
                  let selection = page.selection(for: NSRange(span.range)) else { return [] }
            return selection.selectionsByLine().compactMap { line in
                let bounds = line.bounds(for: page)
                return bounds.width > 0.5 ? (page, bounds) : nil
            }
        }
    }

    var selectedSpans: [PageSpan] {
        guard let document, let selection = currentSelection else { return [] }
        return selection.pages.compactMap { page -> PageSpan? in
            let ranges = (0..<selection.numberOfTextRanges(on: page)).map { selection.range(at: $0, on: page) }
                .filter { $0.location != NSNotFound && $0.length > 0 }
            guard let start = ranges.map(\.location).min(), let end = ranges.map(\.upperBound).max() else { return nil }
            return PageSpan(page: document.index(for: page), range: start..<end)
        }
        .sorted { $0.page < $1.page }
    }

    /// The topmost mark under a point of the view, unless a link is there.
    func markID(at point: CGPoint) -> PDFReader.Mark.ID? {
        guard let page = page(for: point, nearest: false) else { return nil }
        let onPage = convert(point, to: page)
        let here = page.annotations.filter { annotation in
            // A mark takes a press a little around its words.
            let slack = (annotation as? MarkAnnotation).map { $0.line.insetBy(dx: -1, dy: -2) }
            return (slack ?? annotation.bounds).contains(onPage)
        }
        if here.contains(where: { $0.url != nil || $0.destination != nil }) { return nil }
        let marks = here.compactMap { $0 as? MarkAnnotation }
        return marks.last?.markID
    }
}

extension PDFAnnotation {
    var isLinkWithin: Bool { type == "Link" && url == nil && (destination != nil || action is PDFActionGoTo || action is PDFActionNamed) }
}

extension PDFPage {
    /// Its box as it is shown, turned if the page is.
    var shownBox: CGRect { bounds(for: .cropBox).applying(transform(for: .cropBox)) }
}

extension NoteGeometry {
    /// The page a mark's note belongs to, its lines there, and the side the note goes.
    static func place(of all: [MarkAnnotation]) -> (page: PDFPage, lines: [CGRect], side: Side)? {
        guard let page = all.first?.page else { return nil }
        let lines = all.filter { $0.page === page }.map(\.line)
        let turn = page.transform(for: .cropBox)
        let box = lines.reduce(CGRect.null) { $0.union($1.applying(turn)) }
        return (page, lines, side(of: box, page: page.shownBox))
    }
}

/// Which links leave the app. Its own object: as its own delegate, `PDFView` calls itself for ever.
@MainActor final class PDFLinks: NSObject, @MainActor PDFViewDelegate {
    func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        guard LinkPolicy.opensFromPDF(url) else { return }
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
    }

    /// A link to another file goes nowhere.
    func pdfViewOpenPDF(_ sender: PDFView, forRemoteGoToAction action: PDFActionRemoteGoTo) {}
}
