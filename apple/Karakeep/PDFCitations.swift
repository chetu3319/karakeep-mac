import KarakeepKit
import PDFKit

/// The citations of one PDF: which of its links are one, and what each leads to. Nothing is read before a link is pressed.
@MainActor final class PDFCitations {
    private let document: PDFDocument
    /// Every place that has a name, or none where the file names nothing.
    private lazy var names: [String: Destination] = document.documentRef.map(PDFNames.places) ?? [:]
    private lazy var pageLinks: [Int: [Link]] = [:]
    private lazy var pageLines: [Int: [TextLine]] = [:]
    /// The list when only links without a telling name lead to it, from the page of its heading on.
    private lazy var unnamed: ReferenceList? = heading.map { list(pages: $0..<document.pageCount, starts: unnamedStarts(from: $0)) }
    private lazy var named: ReferenceList? = {
        let starts = names.filter { Self.isCitation($0.key) }.map(\.value)
        guard let first = starts.map(\.page).min(), let last = starts.map(\.page).max() else { return nil }
        // The page before, to know what every page has at its head, and the one after, where the last reference may end.
        return list(pages: max(0, first - 1)..<min(document.pageCount, last + 2), starts: starts)
    }()

    init(_ document: PDFDocument) { self.document = document }

    private struct Link {
        let bounds: CGRect
        let name: String?
        let place: Destination
        let range: Range<Int>
    }

    /// Nil for a link to anything else, whose press is PDFKit's.
    func citation(for annotation: PDFAnnotation) -> Citation? {
        guard let page = annotation.page, let number = Optional(document.index(for: page)), number != NSNotFound else { return nil }
        let links = links(on: number)
        guard let index = links.firstIndex(where: { Self.areSame($0.bounds, annotation.bounds) }) else { return nil }
        let link = links[index]
        let list: ReferenceList?
        if link.name.map(Self.isCitation) == true {
            list = named
        } else if link.name.map(Self.mayBeCitation) ?? true, unnamed?.leadsIntoList(link.place) == true {
            list = unnamed
        } else {
            return nil
        }
        let text = (page.string ?? "") as NSString
        // The parts of one citation: over a line break, or an author and a year.
        var first = index, last = index
        while first > 0, Self.areOne(links[first - 1], links[first], in: text) { first -= 1 }
        while last + 1 < links.count, Self.areOne(links[last], links[last + 1], in: text) { last += 1 }
        let ranges = links[first...last].map(\.range).filter { !$0.isEmpty }
        let words = ranges.map { text.substring(with: NSRange($0)) }.joined(separator: " ")
        guard let reference = list?.reference(at: link.place, for: words) else { return nil }
        return Citation(spans: ranges.map { PageSpan(page: number, range: $0) }, reference: reference, destination: link.place)
    }

    // MARK: Names

    private static func isCitation(_ name: String) -> Bool { name.hasPrefix("cite.") }
    /// As publishers name theirs: "bib12", "CR12". Such a link has to lead into the list too.
    private static func mayBeCitation(_ name: String) -> Bool { name.contains(/(?i)bib|cit|ref|^cr\d/) }

    private static func areSame(_ one: CGRect, _ other: CGRect) -> Bool {
        abs(one.minX - other.minX) < 0.5 && abs(one.minY - other.minY) < 0.5 && abs(one.maxX - other.maxX) < 0.5 && abs(one.maxY - other.maxY) < 0.5
    }

    private static func areOne(_ one: Link, _ other: Link, in text: NSString) -> Bool {
        guard one.name == other.name, one.place == other.place, one.range.upperBound <= other.range.lowerBound, !one.range.isEmpty, !other.range.isEmpty else { return false }
        let between = text.substring(with: NSRange(one.range.upperBound..<other.range.lowerBound))
        return between.count <= 4 && !between.contains { $0.isLetter || $0.isNumber || $0 == "[" }
    }

    // MARK: Links

    private func links(on number: Int) -> [Link] {
        if let known = pageLinks[number] { return known }
        guard let page = document.page(at: number), let file = page.pageRef else { return [] }
        let targets = PDFNames.links(on: file)
        let links = page.annotations.compactMap { annotation -> Link? in
            guard annotation.type == "Link", annotation.url == nil,
                  let target = targets.first(where: { Self.areSame($0.bounds, annotation.bounds) }) else { return nil }
            var place = target.name.flatMap { names[$0] }
            if place == nil, let destination = annotation.destination ?? (annotation.action as? PDFActionGoTo)?.destination,
               let page = destination.page, destination.point.y != kPDFDestinationUnspecifiedValue {
                let x = destination.point.x == kPDFDestinationUnspecifiedValue ? nil : Double(destination.point.x)
                place = Destination(page: document.index(for: page), x: x, y: destination.point.y)
            }
            return place.map { Link(bounds: annotation.bounds, name: target.name, place: $0, range: range(of: annotation.bounds, on: page)) }
        }
        .sorted { $0.range.lowerBound < $1.range.lowerBound }
        pageLinks[number] = links
        return links
    }

    /// The words in the box. `characterBounds` counts otherwise than the page's text does, so it is no help here.
    private func range(of box: CGRect, on page: PDFPage) -> Range<Int> {
        guard let selection = page.selection(for: box) else { return 0..<0 }
        let ranges = (0..<selection.numberOfTextRanges(on: page)).map { selection.range(at: $0, on: page) }.filter { $0.length > 0 }
        guard var first = ranges.map(\.location).min(), var last = ranges.map(\.upperBound).max(), let text = page.string as NSString? else {
            return 0..<0
        }
        func isSpace(_ index: Int) -> Bool { Unicode.Scalar(text.character(at: index))?.properties.isWhitespace == true }
        while first < last, isSpace(first) { first += 1 }
        while first < last, isSpace(last - 1) { last -= 1 }
        return first..<last
    }

    // MARK: The list

    /// The page of the last heading of references.
    private var heading: Int? {
        (0..<document.pageCount).last { number in
            lines(on: number).contains { ReferenceList.isListHeading($0.text) }
        }
    }

    private func unnamedStarts(from first: Int) -> [Destination] {
        (0..<document.pageCount).flatMap(links).filter { $0.place.page >= first && ($0.name.map(Self.mayBeCitation) ?? true) }.map(\.place)
    }

    private func list(pages: Range<Int>, starts: [Destination]) -> ReferenceList {
        ReferenceList(lines: pages.flatMap(lines), starts: starts)
    }

    private func lines(on number: Int) -> [TextLine] {
        if let known = pageLines[number] { return known }
        guard let page = document.page(at: number), let text = page.string else { return [] }
        var start = 0
        var found: [(line: PDFSelection, box: CGRect, text: String)] = []
        for text in text.components(separatedBy: "\n") {
            let length = text.utf16.count
            if !text.allSatisfy(\.isWhitespace), let line = page.selection(for: NSRange(location: start, length: length)) {
                found.append((line, line.bounds(for: page), text))
            }
            start += length + 1
        }
        let usual = found.map(\.box.height).sorted().dropFirst(found.count / 2).first ?? 0
        let lines = found.flatMap { line, box, text -> [TextLine] in
            guard box.height > 1.6 * usual else { return [TextLine(page: number, box: box, text: text)] }
            // Several lines told as one, such as a column of numbers.
            return line.selectionsByLine().compactMap { part in
                part.string.map { TextLine(page: number, box: part.bounds(for: page), text: $0) }
            }
        }
        pageLines[number] = lines
        return lines
    }
}

/// What a PDF calls its places. PDFKit follows these names, but doesn't tell them.
private enum PDFNames {
    /// Where every name leads.
    static func places(in file: CGPDFDocument) -> [String: Destination] {
        var places: [String: Destination] = [:]
        guard let catalog = file.catalog, file.numberOfPages > 0 else { return places }
        var pages: [CGPDFDictionaryRef: Int] = [:]
        for number in 1...file.numberOfPages {
            if let page = file.page(at: number)?.dictionary { pages[page] = number - 1 }
        }
        func add(_ name: String, _ object: CGPDFObjectRef) {
            if let place = place(object, pages) { places[name] = place }
        }
        func walk(_ node: CGPDFDictionaryRef, _ depth: Int) {
            // A damaged file could go round in a circle.
            guard depth < 32 else { return }
            for index in 0..<(array(node, "Kids").map(CGPDFArrayGetCount) ?? 0) {
                var kid: CGPDFDictionaryRef?
                if let kids = array(node, "Kids"), CGPDFArrayGetDictionary(kids, index, &kid), let kid { walk(kid, depth + 1) }
            }
            guard let pairs = array(node, "Names") else { return }
            for index in stride(from: 0, to: CGPDFArrayGetCount(pairs) - 1, by: 2) {
                var name: CGPDFStringRef?
                var object: CGPDFObjectRef?
                if CGPDFArrayGetString(pairs, index, &name), let name, CGPDFArrayGetObject(pairs, index + 1, &object), let object {
                    add(string(name), object)
                }
            }
        }
        if let tree = dictionary(catalog, "Names").flatMap({ dictionary($0, "Dests") }) { walk(tree, 0) }
        // As it was before PDF 1.2.
        if let old = dictionary(catalog, "Dests") {
            CGPDFDictionaryApplyBlock(old, { key, object, _ in
                add(String(cString: key), object)
                return true
            }, nil)
        }
        return places
    }

    /// The links of a page that lead within the file, and the name of where, if it has one.
    static func links(on page: CGPDFPage) -> [(bounds: CGRect, name: String?)] {
        guard let annotations = page.dictionary.flatMap({ array($0, "Annots") }) else { return [] }
        return (0..<CGPDFArrayGetCount(annotations)).compactMap { index in
            var link: CGPDFDictionaryRef?
            var corners: CGPDFArrayRef?
            guard CGPDFArrayGetDictionary(annotations, index, &link), let link, CGPDFDictionaryGetArray(link, "Rect", &corners), let corners,
                  let left = number(corners, 0), let bottom = number(corners, 1), let right = number(corners, 2), let top = number(corners, 3)
            else { return nil }
            let bounds = CGRect(x: left, y: bottom, width: right - left, height: top - bottom).standardized
            return (bounds, name(link, "Dest") ?? dictionary(link, "A").flatMap { name($0, "D") })
        }
    }

    private static func place(_ object: CGPDFObjectRef, _ pages: [CGPDFDictionaryRef: Int]) -> Destination? {
        var parts: CGPDFArrayRef?
        var holder: CGPDFDictionaryRef?
        if CGPDFObjectGetValue(object, .dictionary, &holder), let holder { parts = array(holder, "D") } else {
            _ = CGPDFObjectGetValue(object, .array, &parts)
        }
        var page: CGPDFDictionaryRef?
        guard let parts, CGPDFArrayGetDictionary(parts, 0, &page), let number = page.flatMap({ pages[$0] }) else { return nil }
        var kind: UnsafePointer<CChar>?
        CGPDFArrayGetName(parts, 1, &kind)
        return switch kind.map({ String(cString: $0) }) {
        case "XYZ": self.number(parts, 3).map { Destination(page: number, x: self.number(parts, 2), y: $0) }
        case "FitH", "FitBH": self.number(parts, 2).map { Destination(page: number, x: nil, y: $0) }
        case "FitR": self.number(parts, 5).map { Destination(page: number, x: self.number(parts, 2), y: $0) }
        default: nil
        }
    }

    private static func dictionary(_ holder: CGPDFDictionaryRef, _ key: String) -> CGPDFDictionaryRef? {
        var value: CGPDFDictionaryRef?
        return CGPDFDictionaryGetDictionary(holder, key, &value) ? value : nil
    }

    private static func array(_ holder: CGPDFDictionaryRef, _ key: String) -> CGPDFArrayRef? {
        var value: CGPDFArrayRef?
        return CGPDFDictionaryGetArray(holder, key, &value) ? value : nil
    }

    private static func number(_ holder: CGPDFArrayRef, _ index: Int) -> Double? {
        var value: CGPDFReal = 0
        return CGPDFArrayGetNumber(holder, index, &value) ? Double(value) : nil
    }

    private static func name(_ holder: CGPDFDictionaryRef, _ key: String) -> String? {
        var text: CGPDFStringRef?
        if CGPDFDictionaryGetString(holder, key, &text), let text { return string(text) }
        var name: UnsafePointer<CChar>?
        return CGPDFDictionaryGetName(holder, key, &name) ? name.map { String(cString: $0) } : nil
    }

    private static func string(_ text: CGPDFStringRef) -> String { (CGPDFStringCopyTextString(text) as String?) ?? "" }
}
