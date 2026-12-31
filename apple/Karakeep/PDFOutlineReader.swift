import KarakeepKit
import PDFKit

/// The sections of a PDF: from its own outline if that is of use, and otherwise from its headings.
enum PDFOutlineReader {
    /// Empty if there is nothing to go by.
    nonisolated static func sections(of document: PDFDocument, text: PDFText) -> [PaperSection] {
        var headings = outlined(document)
        if headings.isEmpty {
            headings = Headings.find(in: (0..<document.pageCount).flatMap { number in
                autoreleasepool { document.page(at: number).map { PDFLines.lines(of: $0, number: number, sized: true) } ?? [] }
            })
        }
        return PaperSection.sections(headings, in: text)
    }

    // MARK: The outline

    private struct Entry {
        let level: Int
        let title: String
        let place: Destination?
    }

    private nonisolated static func outlined(_ document: PDFDocument) -> [Heading] {
        guard var root = document.outlineRoot else { return [] }
        // The paper's own title over all the rest.
        while root.numberOfChildren == 1, let only = root.child(at: 0), only.numberOfChildren > 0 { root = only }
        let entries = children(of: root).flatMap { top in [entry(top, 0, document)] + children(of: top).map { entry($0, 1, document) } }
            .filter { !$0.title.isEmpty && !$0.title.hasPrefix("_") }
        let leading = entries.filter { $0.place != nil }
        let pages = leading.compactMap(\.place?.page)
        guard leading.count >= 3, leading.count * 5 >= entries.count * 4, zip(pages, pages.dropFirst()).allSatisfy({ $0 <= $1 }),
              document.pageCount == 1 || Set(pages).count > 1 else { return [] }
        var pages: [Int: PageLines] = [:]
        func onPage(_ number: Int) -> PageLines {
            if let known = pages[number] { return known }
            let new = PageLines(document.page(at: number).map { PDFLines.lines(of: $0, number: number) } ?? [])
            pages[number] = new
            return new
        }
        return leading.compactMap { entry in
            guard let place = entry.place else { return nil }
            // A place at the foot of a page may be meant for the top of the next.
            let found = printed(entry.title, near: place, in: onPage(place.page)) ?? printed(entry.title, near: nil, in: onPage(place.page + 1))
            let lines = found ?? numbered(entry.title, under: place, in: onPage(place.page).lines)
            guard let first = lines?.first else {
                return Heading(level: entry.level, title: entry.title, place: place, words: under(place, in: onPage(place.page).lines))
            }
            // Mathematics is often lost in an outline, and sometimes on the page.
            let shown = Headings.clean(lines?.map(\.text).joined(separator: " ") ?? "")
            return Heading(level: entry.level, title: found == nil && letters(shown).count > letters(entry.title).count ? shown : entry.title,
                           place: Destination(page: first.page, x: first.box.minX, y: first.box.maxY),
                           words: lines?.map { PageSpan(page: $0.page, range: $0.range) } ?? [])
        }
    }

    /// A page's lines, and what titles are compared with. Every title on the page is compared with all of them.
    private struct PageLines {
        let lines: [TextLine]
        let letters: [String]
        /// Without the line's number.
        let unnumbered: [String]

        nonisolated init(_ lines: [TextLine]) {
            self.lines = lines
            letters = lines.map { PDFOutlineReader.letters($0.text) }
            unnumbered = lines.map { PDFOutlineReader.letters(PDFOutlineReader.unnumbered($0.text)) }
        }
    }

    private nonisolated static func children(of item: PDFOutline) -> [PDFOutline] {
        (0..<item.numberOfChildren).compactMap(item.child(at:))
    }

    private nonisolated static func entry(_ item: PDFOutline, _ level: Int, _ document: PDFDocument) -> Entry {
        var place: Destination?
        if let destination = item.destination ?? (item.action as? PDFActionGoTo)?.destination, let page = destination.page {
            let number = document.index(for: page), point = destination.point
            if number != NSNotFound {
                place = Destination(page: number, x: point.x == kPDFDestinationUnspecifiedValue ? nil : point.x,
                                    y: point.y == kPDFDestinationUnspecifiedValue ? page.bounds(for: .cropBox).maxY : point.y)
            }
        }
        return Entry(level: level, title: Headings.clean(item.label ?? ""), place: place)
    }

    /// The lines that have the title, with or without its number, nearest to the place.
    private nonisolated static func printed(_ title: String, near place: Destination?, in page: PageLines) -> [TextLine]? {
        let lines = page.lines
        let wanted = letters(title)
        guard wanted.count >= 3 else { return nil }
        var best: (lines: [TextLine], distance: Double)?
        for index in lines.indices {
            var there = "", end = index
            while end < lines.count, end < index + 4, there.count < wanted.count {
                there += page.letters[end]
                end += 1
            }
            // "1Introduction" and "Introduction", either way round.
            guard [there, String(there.drop { $0.isNumber }), page.unnumbered[index] + there.dropFirst(page.letters[index].count)].contains(where: { $0.hasPrefix(wanted) && $0.count <= wanted.count + 3 })
                    || there == String(wanted.drop { $0.isNumber }) else { continue }
            let line = lines[index]
            let across = place?.x.map { abs($0 - line.box.minX) > 150 ? 1000.0 : 0 } ?? 0
            let distance = abs((place?.y ?? 10_000) - line.box.maxY) + across
            if best == nil || distance < best!.distance { best = (Array(lines[index..<end]), distance) }
        }
        return best?.lines
    }

    /// Without "A.1" or "Appendix A".
    private nonisolated static func unnumbered(_ text: String) -> String {
        text.replacing(/^\s*(?:Appendix\s+)?(?:[A-Z]|\d+|[IVX]+)(?:\.\d+)*[.:]?\s+/, with: "")
    }

    private nonisolated static func numbered(_ title: String, under place: Destination, in lines: [TextLine]) -> [TextLine]? {
        guard let number = title.prefixMatch(of: /(\d+(?:\.\d+)*|[A-Z](?:\.\d+)*)\.?\s/)?.1 else { return nil }
        guard let first = lines.firstIndex(where: { line in
            line.box.maxY <= place.y + 5 && line.box.maxY > place.y - 60 && (place.x.map { abs(line.box.minX - $0) < 40 } ?? true)
                && line.text.prefixMatch(of: /\s*(\d+(?:\.\d+)*|[A-Z](?:\.\d+)*)\.?\s+\S/)?.1 == number
        }) else { return nil }
        // A long one goes on for as many lines as the title has words for.
        var end = first + 1
        while end < min(lines.count, first + 3), let word = title.split(separator: " ").last.map({ letters(String($0)) }), word.count > 2,
              !letters(lines[first..<end].map(\.text).joined()).hasSuffix(word), letters(lines[end].text).hasSuffix(word) { end += 1 }
        return Array(lines[first..<end])
    }

    private nonisolated static func letters(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    /// The line a place leads to, whose words are not the title's. Empty: it is where the text goes on from, and doesn't flash.
    private nonisolated static func under(_ place: Destination, in lines: [TextLine]) -> [PageSpan] {
        let beside = lines.filter { line in line.box.maxY <= place.y + 3 && (place.x.map { line.box.minX > $0 - 20 } ?? true) }
        return beside.max { $0.box.maxY < $1.box.maxY }.map { [PageSpan(page: $0.page, range: $0.range.lowerBound..<$0.range.lowerBound)] } ?? []
    }
}
