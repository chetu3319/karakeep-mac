import CoreGraphics
import Foundation

/// A place on a page, in the page's own measure, as a link in a PDF gives it. Some tell only how high it is.
public struct Destination: Sendable, Hashable {
    public let page: Int
    public let x: Double?
    public let y: Double

    public init(page: Int, x: Double?, y: Double) {
        self.page = page
        self.x = x
        self.y = y
    }
}

/// A citation in a PDF: its own words, the reference it leads to as it is printed, and where that is.
public struct Citation: Sendable, Equatable {
    public let spans: [PageSpan]
    public let reference: String
    public let destination: Destination

    public init(spans: [PageSpan], reference: String, destination: Destination) {
        self.spans = spans
        self.reference = reference
        self.destination = destination
    }
}

/// A line of a page, in the order the page is read.
public struct TextLine: Sendable, Equatable {
    public let page: Int
    /// From the bottom left, as a PDF counts.
    public let box: CGRect
    public let text: String
    /// Where it is in the page's text, and the size of its largest letters. Only for whoever looks for headings.
    public let range: Range<Int>
    public let size: Double

    public init(page: Int, box: CGRect, text: String, range: Range<Int> = 0..<0, size: Double = 0) {
        self.page = page
        self.box = box
        self.text = text
        self.range = range
        self.size = size
    }
}

extension TextLine {
    func joined(to other: TextLine, by space: String) -> TextLine {
        TextLine(page: page, box: box.union(other.box), text: text + space + other.text,
                 range: min(range.lowerBound, other.range.lowerBound)..<max(range.upperBound, other.range.upperBound), size: max(size, other.size))
    }
}

/// A paper's list of references, told apart by where the links to them lead, and by how a list is set where nothing leads to one.
public struct ReferenceList: Sendable {
    /// Without what is repeated at the head or foot of each page.
    private let lines: [TextLine]
    /// The first line of each reference something leads to, in reading order.
    private let starts: [Int]
    /// The lines under the last heading of references, up to the next heading.
    private let listed: Range<Int>?

    /// How far from its place a line may begin and still be of the same column.
    private static let column = 60.0
    private static let longest = 1000

    public init(lines: [TextLine], starts: [Destination]) {
        let lines = Self.inReadingOrder(Self.withoutFurniture(Self.whole(lines.filter { Self.hasWords($0.text) })))
        self.lines = lines
        let found = Set(Set(starts).flatMap { Self.lines(at: $0, in: lines) }).sorted()
        let numbered = found.filter { Self.number(lines[$0].text) != nil }
        // Where most have a number, one without was led to beside its reference.
        self.starts = numbered.count * 2 > found.count ? numbered : found
        listed = lines.lastIndex { Self.isListHeading($0.text) }.flatMap { heading in
            guard heading + 1 < lines.count else { return nil }
            let height = lines[heading + 1].box.height
            let end = lines.indices.dropFirst(heading + 2).first { Self.isHeading(lines[$0], over: height) }
            return heading + 1..<(end ?? lines.count)
        }
    }

    /// The whole reference a link leads to, in one line. Nil if there are no words there, or if the place is in either of two
    /// columns and the link's own words don't tell which.
    public func reference(at start: Destination, for words: String = "") -> String? {
        let places = Self.lines(at: start, in: lines)
        let found = (numbered(words, near: places) ?? places).compactMap { first in
            // Some name hundreds of authors before the title.
            Self.joined(lines[first..<end(of: first)], longest: first == starts.last ? Self.longest : 5 * Self.longest)
        }
        guard found.count > 1 else { return found.first }
        let agreeing = found.map { (reference: $0, score: Self.agreement(words, with: $0)) }.sorted { $0.score > $1.score }
        return agreeing[0].score > agreeing[1].score ? agreeing[0].reference : nil
    }

    /// The one line with the number that the link has, if the place isn't quite at it.
    private func numbered(_ words: String, near places: [Int]) -> [Int]? {
        guard let number = Int(words.filter { !$0.isWhitespace && !$0.isPunctuation }), let place = places.first,
              !places.contains(where: { Self.number(lines[$0].text) == number }) else { return nil }
        let found = lines.indices.filter { abs(lines[$0].page - lines[place].page) <= 1 && Self.number(lines[$0].text) == number }
        return found.count == 1 ? found : nil
    }

    public func leadsIntoList(_ destination: Destination) -> Bool {
        guard let listed else { return false }
        return Self.lines(at: destination, in: lines).contains(where: listed.contains)
    }

    /// How many of a link's words a reference has: its number, or names and a year. The first author's name counts twice.
    private static func agreement(_ words: String, with reference: String) -> Int {
        func parts(_ text: String) -> [String] {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let words = parts(words.replacing(/-\s+/, with: ""))
        if words.count == 1, let number = Int(words[0]), number < 1000 { return self.number(reference) == number ? 1 : 0 }
        let there = parts(reference)
        let isFirst = words.first.map(there.prefix(3).contains) ?? false
        return words.count { !["and", "et", "al"].contains($0) && there.contains($0) } + (isFirst ? 1 : 0)
    }

    // MARK: Where one begins

    /// The line under and beside the place, or one in each column if it doesn't say which. LaTeX puts it a little higher than the
    /// line, and sometimes at the foot of a column when the reference had to go to the next.
    private static func lines(at place: Destination, in lines: [TextLine]) -> [Int] {
        let page = lines.indices.filter { lines[$0].page == place.page }
        guard let left = page.map({ lines[$0].box.minX }).min() else { return [] }
        func highest(_ some: [Int]) -> Int? {
            let under = some.filter { lines[$0].box.maxY <= place.y + 3 }.sorted { lines[$0].box.maxY > lines[$1].box.maxY }
            guard let first = under.first, under.count > 1, lines[first].box.maxY > place.y + 1 else { return under.first }
            // It reaches over the place: a tall first line, whose next is set further in, or the last of the reference before.
            return lines[under[1]].box.minX > lines[first].box.minX + 3 ? first : under[1]
        }
        guard let x = place.x else {
            guard let one = highest(page) else { return [] }
            let box = lines[one].box
            let other = highest(page.filter { lines[$0].box.minX > box.maxX || lines[$0].box.maxX < box.minX })
            return [one, other].compactMap(\.self).filter { index in
                let box = lines[index].box
                // Beside it, and not the middle of another reference.
                return place.y - box.maxY < 2 * box.height && !page.contains {
                    (box.minX - column..<box.minX - 3).contains(lines[$0].box.minX) && abs(lines[$0].box.midY - box.midY) < 15 * box.height
                }
            }
        }
        let from = x < left - column ? left : x
        let beside = page.filter { (from - 8..<from + column).contains(lines[$0].box.minX) }
        if var under = highest(beside) {
            // Its number may be a line of its own.
            while under > 0, isOneRow(lines[under - 1], lines[under]), lines[under].box.minX - lines[under - 1].box.minX < column { under -= 1 }
            return [under]
        }
        guard let last = beside.last, last + 1 < lines.count, lines[last + 1].page <= place.page + 1 else { return [] }
        return [last + 1]
    }

    // MARK: Where it ends

    private func end(of first: Int) -> Int {
        let next = starts.first { $0 > first }
        let number = Self.number(lines[first].text)
        let height = lines[first].box.height
        let isHung = isHung(first)
        var length = 0
        for index in lines.indices.dropFirst(first) {
            if index == next { return index }
            let line = lines[index]
            length += line.text.count + 1
            guard index > first else { continue }
            if next == nil, length > Self.longest { return index + 1 }
            if Self.isHeading(line, over: height), !(isHung && isIndented(index)) { return index }
            if let number, Self.number(line.text) == number + 1, !(isHung && isIndented(index)) { return index }
            if isHung, isOutdented(index, from: first) { return index }
            let before = lines[index - 1]
            if Self.areInOneColumn(before, line) {
                if before.box.minY - line.box.maxY > 1.5 * height { return index }
            } else if next == nil, before.text.hasSuffix(".") {
                return index
            }
        }
        return lines.count
    }

    private static func areInOneColumn(_ one: TextLine, _ other: TextLine) -> Bool {
        one.page == other.page && abs(one.box.minX - other.box.minX) < column && other.box.midY < one.box.maxY
    }

    /// Whether the lines after the first are set further in, as this one's are, or most others' if it has only one.
    private func isHung(_ first: Int) -> Bool {
        func hangs(_ start: Int) -> Bool? {
            guard start + 1 < lines.count, !starts.contains(start + 1), Self.areInOneColumn(lines[start], lines[start + 1]) else { return nil }
            return lines[start + 1].box.minX > lines[start].box.minX + 3
        }
        if hangs(first) == true { return true }
        let others = starts.filter { $0 != first }.compactMap(hangs)
        return others.count >= 3 && others.count(where: \.self) * 5 >= others.count * 4
    }

    /// Where references begin in a line's column, if one is known to.
    private func margin(of index: Int, from first: Int? = nil) -> Double? {
        let known = (starts + [first].compactMap(\.self)).filter {
            lines[$0].page == lines[index].page && abs(lines[$0].box.minX - lines[index].box.minX) < Self.column
        }
        let sorted = known.map { lines[$0].box.minX }.sorted()
        // Most of them: the odd one may be led to wrongly.
        return sorted.isEmpty ? nil : sorted[sorted.count / 2]
    }

    private func isIndented(_ index: Int) -> Bool { margin(of: index).map { lines[index].box.minX > $0 + 3 } ?? false }

    private func isOutdented(_ index: Int, from first: Int) -> Bool {
        margin(of: index, from: first).map { lines[index].box.minX <= $0 + 1.5 } ?? false
    }

    // MARK: What lines are

    /// 12 from "[12] A. One" or "12. A. One".
    private static func number(_ text: String) -> Int? {
        guard let match = text.prefixMatch(of: /\[(\d{1,4})\]|(\d{1,3})\.\s/) else { return nil }
        return (match.1 ?? match.2).flatMap { Int($0) }
    }

    public static func isListHeading(_ text: String) -> Bool {
        guard text.count < 40 else { return false }
        // Small capitals come with a space after the first letter.
        let letters = text.filter(\.isLetter).lowercased()
        return ["references", "bibliography", "referencesandnotes", "literaturecited", "workscited"].contains(letters)
    }

    /// A short line in larger letters than the list's, or with a heading's words.
    private static func isHeading(_ line: TextLine, over height: Double) -> Bool {
        guard line.text.count <= 80, line.text.first?.isUppercase == true || line.text.first?.isNumber == true else { return false }
        return line.box.height >= height * 1.15
            || line.text.contains(/^(?:[A-Z\d]{1,3}\.?\s+)?(?:Appendix|Appendices|APPENDIX|Supplementa\w+|SUPPLEMENTA\w+|Acknowledge?ments?)\b/)
    }

    /// An accent can come as a line of its own.
    static func hasWords(_ text: String) -> Bool {
        text.unicodeScalars.contains { ($0.properties.isAlphabetic && $0.properties.generalCategory != .modifierLetter) || $0.properties.numericType != nil }
    }

    static func isOneRow(_ one: TextLine, _ other: TextLine) -> Bool {
        one.page == other.page && abs(one.box.midY - other.box.midY) < other.box.height / 3
    }

    /// PDFKit ends a line at some accents, though it goes on.
    static func whole(_ lines: [TextLine]) -> [TextLine] {
        lines.reduce(into: []) { whole, line in
            guard let last = whole.last, isOneRow(last, line), (-line.box.height..<line.box.height / 2).contains(line.box.minX - last.box.maxX) else {
                return whole.append(line)
            }
            let space = line.box.minX - last.box.maxX < 1.5 ? "" : " "
            whole[whole.count - 1] = last.joined(to: line, by: space)
        }
    }

    /// PDFKit goes from column to column, but may tell the lines of one out of their order.
    static func inReadingOrder(_ lines: [TextLine]) -> [TextLine] {
        var sorted: [TextLine] = [], run: [TextLine] = []
        func finish() {
            var rows: [[TextLine]] = []
            for line in run.sorted(by: { $0.box.midY > $1.box.midY }) {
                if let above = rows.last?.first, isOneRow(above, line) {
                    rows[rows.count - 1].append(line)
                } else {
                    rows.append([line])
                }
            }
            sorted += rows.flatMap { $0.sorted { $0.box.minX < $1.box.minX } }
            run = []
        }
        for line in lines {
            if let last = run.last, last.page != line.page || abs(last.box.minX - line.box.minX) >= column { finish() }
            run.append(line)
        }
        finish()
        return sorted
    }

    /// Page numbers, and what stands at the head or foot of more than one page.
    static func withoutFurniture(_ lines: [TextLine]) -> [TextLine] {
        var edges: [String: Set<Int>] = [:]
        var atEdge: [Int: String] = [:]
        for page in Dictionary(grouping: lines.indices, by: { lines[$0].page }).values {
            let down = page.sorted { lines[$0].box.midY > lines[$1].box.midY }
            for index in Set(down.prefix(2) + down.suffix(2)) {
                let text = lines[index].text
                // More digits than a page number's are a reference's own.
                let key = text.count(where: \.isNumber) <= 3 ? text.filter { !$0.isNumber && !$0.isWhitespace } : text
                atEdge[index] = key
                edges[key, default: []].insert(lines[index].page)
            }
        }
        return lines.enumerated().filter { index, line in
            guard let key = atEdge[index] else { return true }
            // Left and right pages may differ. Farther off it is a reference printed twice.
            return !key.isEmpty && !edges[key, default: []].contains { $0 != line.page && abs($0 - line.page) <= 2 }
        }
        .map(\.element)
    }

    // MARK: Its words

    private static func joined(_ lines: ArraySlice<TextLine>, longest: Int) -> String? {
        var text = ""
        for line in lines {
            let words = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let next = words.first else { continue }
            if let last = text.last, last == "-" || last == "\u{2010}", let before = text.dropLast().last, before.isLetter || before.isNumber {
                if before.isLetter, next.isLowercase { text.removeLast() }
            } else if !text.isEmpty {
                text += " "
            }
            text += words
        }
        guard text.count > longest else { return text.isEmpty ? nil : text }
        let cut = text.prefix(longest)
        return String(cut[..<(cut.lastIndex(of: " ") ?? cut.endIndex)])
    }
}
