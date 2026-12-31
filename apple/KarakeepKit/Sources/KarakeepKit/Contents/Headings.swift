import Foundation

/// Headings found in a paper's lines, for a file without an outline: numbers in one unbroken order, and the few titles that nearly
/// every paper has. Only what can be told for certain counts, as a wrong list is worse than none. A PDF doesn't tell bold letters
/// from others here, so what tells a heading is its size, its capitals or the room above it.
public struct Headings {
    /// `text` is the title without its number.
    private struct Candidate {
        let line: Int
        let number: Number
        let text: String
    }

    private enum Number: Equatable {
        case arabic(Int), roman(Int), letter(Int)
        /// "2.1", or "A.1" in an appendix, whose letter counts from 1 too.
        case part(of: String, Int)
    }

    private let lines: [TextLine]
    /// The size of most of the text, and how far one of its lines is under the last.
    private let size: Double
    private let leading: Double
    /// How wide the columns are.
    private let measure: Double
    /// How much text there is before each line, in characters.
    private let before: [Int]

    public static func find(in lines: [TextLine]) -> [Heading] { Headings(lines).found() }

    private init(_ all: [TextLine]) {
        let whole = Self.withNumbers(ReferenceList.whole(Self.withoutContents(all).filter { ReferenceList.hasWords($0.text) }))
        lines = ReferenceList.inReadingOrder(ReferenceList.withoutFurniture(whole))
        var sizes: [Double: Int] = [:]
        for line in lines { sizes[(line.size * 5).rounded() / 5, default: 0] += line.text.count }
        let size = sizes.max { $0.value < $1.value }?.key ?? 0
        self.size = size
        let ofText = lines.filter { abs($0.size - size) < 0.3 && $0.text.count > 20 }
        let steps = zip(lines, lines.dropFirst()).filter { $0.page == $1.page && abs($0.box.minX - $1.box.minX) < 3 && abs($0.size - $1.size) < 0.3 }
            .map { $0.box.midY - $1.box.midY }.filter { $0 > 0 }.sorted()
        leading = steps.isEmpty ? size * 1.2 : steps[steps.count / 2]
        let widths = ofText.map(\.box.width).sorted()
        measure = widths.isEmpty ? 0 : widths[widths.count * 3 / 4]
        before = lines.reduce(into: [0]) { $0.append($0[$0.count - 1] + $1.text.count) }
    }

    private func found() -> [Heading] {
        let numbered = sections()
        var headings = numbered.isEmpty ? alike(known(Self.ofAnyPaper, among: 0..<lines.count)) : numbered
        if let first = numbered.first?.line, let last = numbered.last(where: { $0.level == 0 && !$0.isAppendix })?.line {
            headings += known(Self.beforeFirst, among: 0..<first)
            // Between two sections, only as they are set.
            headings += known(Self.afterLast, among: first + 1..<lines.count).filter { new in
                !numbered.contains { $0.line == new.line } && (new.line > last || looksAlike(new.line, first))
            }
        }
        guard headings.count >= 3, !numbered.isEmpty || headings.count(where: { !Self.isAround(lines[$0.line].text) && !Self.isAbstract(lines[$0.line].text) }) >= 2 else { return [] }
        return headings.sorted { $0.line < $1.line }.map(heading)
    }

    // MARK: Numbers

    private struct Found {
        let line: Int
        let level: Int
        var isAppendix = false
    }

    private func sections() -> [Found] {
        let all = lines.indices.compactMap(candidate)
        // An appendix may have references of its own.
        let lists = lines.indices.filter { ReferenceList.isListHeading(lines[$0].text) }
        func end(after line: Int) -> Int { lists.first { $0 > line } ?? lines.count }
        var best: [Candidate] = []
        for isRoman in [false, true] {
            let tops = all.filter { if case .arabic = $0.number { !isRoman } else if case .roman = $0.number { isRoman } else { false } }
            func value(_ candidate: Candidate) -> Int {
                switch candidate.number { case .arabic(let number), .roman(let number), .letter(let number), .part(_, let number): number }
            }
            for start in tops where value(start) == 1 && stands(start.line) {
                let alike = tops.filter { $0.line >= start.line && looksAlike($0.line, start.line) && stands($0.line) }
                var chain = [start]
                while let next = alike.first(where: { $0.line > chain[chain.count - 1].line && value($0) == chain.count + 1 }) { chain.append(next) }
                let ends = end(after: chain[chain.count - 1].line)
                // A number is missing, or this is something else that is counted.
                if alike.contains(where: { value($0) == chain.count + 2 && $0.line < ends }) { continue }
                guard isSpread(chain, until: ends) else { continue }
                if chain.count > best.count || chain.count == best.count && length(chain) > length(best) { best = chain }
            }
        }
        guard best.count >= 2 else { return [] }
        var found: [Found] = []
        for (index, top) in best.enumerated() {
            found.append(Found(line: top.line, level: 0))
            let end = index + 1 < best.count ? best[index + 1].line : end(after: top.line)
            found += parts(of: top, among: all.filter { $0.line > top.line && $0.line < end })
        }
        return found + appendices(after: best, among: all)
    }

    private func length(_ chain: [Candidate]) -> Int { before[chain[chain.count - 1].line] - before[chain[0].line] }

    /// Sections hold text and go through the paper. The items of a list do neither.
    private func isSpread(_ chain: [Candidate], until end: Int) -> Bool {
        guard chain.count >= 2 else { return false }
        let gaps = zip(chain, chain.dropFirst()).map { before[$1.line] - before[$0.line] }.sorted()
        return gaps[gaps.count / 2] >= 500 && length(chain) * 3 >= before[min(end, lines.count)]
    }

    /// "2.1", "2.2" under "2", or "A.", "B." under "II.".
    private func parts(of top: Candidate, among some: [Candidate]) -> [Found] {
        var found: [Found] = []
        for candidate in some where stands(candidate.line, asPartOf: top.line) {
            switch (top.number, candidate.number) {
            case (.arabic(let number), .part(let of, let part)) where of == String(number) && part == found.count + 1: break
            case (.letter(let number), .part(let of, let part)) where of == Self.letter(number) && part == found.count + 1: break
            case (.roman, .letter(let part)) where part == found.count + 1: break
            // Letters that are Roman numbers too.
            case (.roman, .roman) where Self.letterValue(lines[candidate.line].text) == found.count + 1: break
            default: continue
            }
            found.append(Found(line: candidate.line, level: 1))
        }
        // One alone is no division, but more likely a list or a sentence.
        return found.count > 1 ? found : []
    }

    /// "A Proofs", as the sections are set, after the last of them.
    private func appendices(after chain: [Candidate], among all: [Candidate]) -> [Found] {
        guard let last = chain.last else { return [] }
        if case .roman = last.number { return [] }
        let letters = all.compactMap { candidate -> Candidate? in
            guard candidate.line > last.line, looksAlike(candidate.line, last.line), stands(candidate.line) else { return nil }
            return switch candidate.number {
            case .letter: candidate
            // "I" is one of each.
            case .roman where lines[candidate.line].text.prefixMatch(of: /[IVX][.:\s]/) != nil:
                Candidate(line: candidate.line, number: .letter(Self.letterValue(lines[candidate.line].text) ?? 0), text: candidate.text)
            default: nil
            }
        }
        var found: [Candidate] = []
        for candidate in letters where candidate.number == .letter(found.count + 1) { found.append(candidate) }
        guard !letters.contains(where: { $0.number == .letter(found.count + 2) }) else { return [] }
        return found.enumerated().flatMap { index, top -> [Found] in
            let end = index + 1 < found.count ? found[index + 1].line : lines.count
            return [Found(line: top.line, level: 0, isAppendix: true)]
                + parts(of: top, among: all.filter { $0.line > top.line && $0.line < end }).map { Found(line: $0.line, level: 1, isAppendix: true) }
        }
    }

    private func candidate(_ index: Int) -> Candidate? {
        let text = lines[index].text.trimmingCharacters(in: .whitespaces)
        guard Self.mayBeNumbered(text), let match = text.prefixMatch(of: /(?:(\d{1,2}|[A-Z])\.(\d{1,2})|(\d{1,2})|([IVX]{1,5})|([A-Z]))(?:[.:]\s*|\s+)(?=\S)/) else { return nil }
        let title = String(text[match.range.upperBound...])
        guard Self.isTitle(title) else { return nil }
        let number: Number
        if let of = match.1, let part = match.2.flatMap({ Int($0) }) {
            number = .part(of: String(of), part)
        } else if let arabic = match.3.flatMap({ Int($0) }) {
            number = .arabic(arabic)
        } else if let roman = match.4, text.dropFirst(roman.count).first == "." || roman.count > 1, let value = Self.roman(String(roman)) {
            number = .roman(value)
        } else {
            number = .letter(Self.letterValue(text) ?? 0)
        }
        return Candidate(line: index, number: number, text: title)
    }

    /// Whether the start can be a number and what parts it from a title. Most lines are ruled out by this, at far less than the cost
    /// of an expression.
    private static func mayBeNumbered(_ text: String) -> Bool {
        guard let first = text.first, first.isNumber || ("A"..."Z").contains(first) else { return false }
        return text.prefix(6).contains { $0 == "." || $0 == ":" || $0.isWhitespace }
    }

    private static func isTitle(_ text: String) -> Bool {
        guard let first = text.first, first.isUppercase || first.isNumber, text.count(where: \.isLetter) >= 3, text.count <= 130 else { return false }
        // A row of a table, a line of a list of contents, a sentence.
        let words = text.split(separator: " ")
        let numbers = words.count { $0.allSatisfy { !$0.isLetter } }
        return numbers * 3 <= words.count && !text.contains(/\.\s?\.\s?\.|[.,;:]$|\. [A-Z][a-z]+ [a-z]|\s\d{1,3}$/) || text.wholeMatch(of: /[A-Z][\w ]+ \d/) != nil
    }

    private static func letter(_ number: Int) -> String { String(UnicodeScalar(UInt8(64 + min(max(number, 1), 26)))) }

    private static func letterValue(_ text: String) -> Int? {
        text.unicodeScalars.first.flatMap { (65...90).contains($0.value) ? Int($0.value) - 64 : nil }
    }

    private static func roman(_ text: String) -> Int? {
        ["I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII", "XIII", "XIV", "XV", "XVI", "XVII", "XVIII", "XIX", "XX"]
            .firstIndex(of: text).map { $0 + 1 }
    }

    // MARK: How a line is set

    private func isLarge(_ index: Int) -> Bool { lines[index].size >= size * 1.07 }

    private static func isCapitals(_ text: String) -> Bool {
        let letters = text.filter(\.isLetter)
        return letters.count >= 4 && letters.allSatisfy(\.isUppercase)
    }

    /// Whether it can be a heading. A part's number tells more, so less is asked of it.
    private func stands(_ index: Int, asPartOf top: Int? = nil) -> Bool {
        let line = lines[index]
        guard !runsIn(index) else { return false }
        if isLarge(index) { return true }
        guard hasRoomAbove(index) else { return false }
        if line.size >= size * 1.03 { return true }
        // Some journals set theirs in smaller capitals.
        let isCapitals = Self.isCapitals(line.text)
        guard line.size >= min(size * (isCapitals ? 0.85 : top == nil ? 0.97 : 0.93), top.map { lines[$0].size * 0.97 } ?? .infinity) else { return false }
        return (isCapitals || line.box.width < measure * (top == nil ? 0.8 : 0.92)) && hasRoomBelow(index)
    }

    /// The first words of a paragraph, set as a heading is.
    private func runsIn(_ index: Int) -> Bool {
        let line = lines[index]
        return lines[max(index - 3, 0)..<min(index + 4, lines.count)].contains {
            $0.page == line.page && abs($0.box.midY - line.box.midY) < 3 && $0.box.minX > line.box.maxX - 1
                && $0.box.minX - line.box.maxX < 1.5 * line.box.height
        }
    }

    private func isUnder(_ one: TextLine, _ other: TextLine) -> Bool {
        one.page == other.page && other.box.midY < one.box.midY && other.box.minX < one.box.maxX && other.box.maxX > one.box.minX
    }

    private func hasRoomAbove(_ index: Int) -> Bool {
        guard index > 0, isUnder(lines[index - 1], lines[index]) else { return true }
        return lines[index - 1].box.midY - lines[index].box.midY > leading * 1.2
    }

    /// Or a second line of the heading.
    private func hasRoomBelow(_ index: Int) -> Bool {
        guard index + 1 < lines.count, isUnder(lines[index], lines[index + 1]) else { return true }
        return lines[index].box.midY - lines[index + 1].box.midY > leading * 1.04 || lines[index + 1].box.width < measure * 0.8
    }

    private func looksAlike(_ one: Int, _ other: Int) -> Bool {
        abs(lines[one].size - lines[other].size) <= lines[other].size * 0.06
            && (isLarge(other) || Self.isCapitals(lines[one].text) == Self.isCapitals(lines[other].text))
    }

    // MARK: Without a number

    private static let beforeFirst: Set = ["abstract", "summary"]
    private static let afterLast: Set = [
        "acknowledgements", "acknowledgments", "acknowledgement", "acknowledgment", "appendix", "appendices", "references", "bibliography",
        "literaturecited", "authorcontributions", "competinginterests", "conflictsofinterest", "conflictofinterest", "dataavailability", "funding",
        "supplementarymaterial", "supplementaryinformation", "supplementarymaterials",
    ]
    private static func isAbstract(_ title: String) -> Bool { beforeFirst.contains(title.filter(\.isLetter).lowercased()) }

    /// Stands around what the paper says: references, thanks and the like.
    static func isAround(_ title: String) -> Bool {
        let letters = title.replacing(/^\s*(?:\d{1,2}|[A-Z]|[IVX]{1,5})(?:[.:]\s*|\s+)/, with: "").filter(\.isLetter).lowercased()
        return ["acknowledg", "references", "bibliography", "literaturecited", "authorcontribution", "competinginterest", "conflictofinterest",
                "conflictsofinterest", "dataavailability", "codeavailability"].contains { letters.hasPrefix($0) } || letters == "funding"
    }

    private static let ofAnyPaper: Set = beforeFirst.union(afterLast).union([
        "introduction", "background", "relatedwork", "methods", "method", "materialsandmethods", "methodsandmaterials", "results", "resultsanddiscussion",
        "discussion", "discussionandconclusion", "discussionandconclusions", "conclusion", "conclusions", "limitations",
    ])

    private func known(_ titles: Set<String>, among range: Range<Int>) -> [Found] {
        let places = range.filter { index in
            guard lines[index].text.count < 45 else { return false }
            return titles.contains(lines[index].text.filter(\.isLetter).lowercased()) && !lines[index].text.contains(where: \.isNumber) && stands(index)
        }
        // The same twice, as in a summary with its own headings: those set as most are.
        let groups = Dictionary(grouping: places) { (lines[$0].size * 2).rounded() }
        let usual = groups.max { ($0.value.count, $0.key) < ($1.value.count, $1.key) }?.key
        var seen: Set<String> = []
        return places.sorted { ((lines[$0].size * 2).rounded() == usual ? 0 : 1, -$0) < ((lines[$1].size * 2).rounded() == usual ? 0 : 1, -$1) }
            .filter { seen.insert(lines[$0].text.filter(\.isLetter).lowercased()).inserted }
            .sorted().map { Found(line: $0, level: 0, isAppendix: true) }
    }

    /// Where three of these are set larger than the text and alike, so are the sections with titles of their own.
    private func alike(_ known: [Found]) -> [Found] {
        guard known.count >= 3, let first = known.first?.line else { return known }
        let sizes = Dictionary(grouping: known) { (lines[$0.line].size * 10).rounded() }
        guard let most = sizes.values.max(by: { $0.count < $1.count }), most.count >= 3, let size = most.first.map({ lines[$0.line].size }),
              size >= self.size * 1.15 else { return known }
        var all = known
        var last = first
        for index in first + 1..<lines.count where abs(lines[index].size - size) < 0.05 {
            // The next line of a long one.
            defer { last = index }
            if index == last + 1, isRest(index, of: last, first: last) || lines[index].page == lines[last].page && !hasRoomAbove(index) { continue }
            guard !known.contains(where: { $0.line == index }), Self.isTitle(candidate(index)?.text ?? lines[index].text),
                  lines[index].text.filter(\.isLetter).lowercased() != "contents", !runsIn(index) else { continue }
            all.append(Found(line: index, level: 0))
        }
        return all
    }

    /// A paper's own list of contents has every title too, a few pages early.
    private static func withoutContents(_ all: [TextLine]) -> [TextLine] {
        let starts = Set(all.filter { ["contents", "tableofcontents"].contains($0.text.filter { !$0.isWhitespace }.lowercased()) }.map(\.page))
        return all.filter { line in
            if line.text.utf8.count(where: { $0 == UInt8(ascii: ".") }) >= 5, line.text.contains(/(?:\.\s?){5}\d*\s*$/) { return false }
            return !(starts.contains(line.page) || starts.contains(line.page - 1)) || !line.text.contains(/^\s*(?:\d|[A-Z]\b).*\s\d{1,3}\s*$/)
        }
    }

    // MARK: Titles

    private func heading(_ found: Found) -> Heading {
        var line = lines[found.line]
        var title = line.text
        var words = [PageSpan(page: line.page, range: line.range)]
        // The rest of a long one.
        var next = found.line + 1
        let end = isLarge(found.line) ? found.line + 4 : endOfBlock(found.line)
        while next < min(lines.count, end), isRest(next, of: next - 1, first: found.line) {
            title = title.hasSuffix("-") && lines[next].text.first?.isLowercase == true ? title.dropLast() + lines[next].text
                : title + (title.hasSuffix("-") ? "" : " ") + lines[next].text
            words.append(PageSpan(page: lines[next].page, range: lines[next].range))
            line = lines[next]
            next += 1
        }
        let first = lines[found.line]
        return Heading(level: found.level, title: Self.clean(title),
                       place: Destination(page: first.page, x: first.box.minX, y: first.box.maxY), words: words)
    }

    private func isRest(_ index: Int, of last: Int, first: Int) -> Bool {
        guard isUnder(lines[last], lines[index]), candidate(index) == nil, abs(lines[index].size - lines[first].size) <= size * 0.06,
              !isLarge(first) || lines[index].size >= size * 1.03,
              lines[last].box.midY - lines[index].box.midY < (isLarge(first) ? lines[first].size * 2 : max(leading, lines[first].box.height) * 1.5) else { return false }
        return isLarge(first) || Self.isCapitals(lines[first].text) == Self.isCapitals(lines[index].text)
    }

    /// The line after a title of the text's own size, which goes on until there is room under it. A title with no room at all under
    /// it is one line.
    private func endOfBlock(_ index: Int) -> Int {
        for end in index + 1..<min(index + 4, lines.count + 1) {
            guard end < lines.count, isUnder(lines[end - 1], lines[end]) else { return end }
            if lines[end - 1].box.midY - lines[end].box.midY > max(leading * 1.04, lines[index].size * 1.3) { return end }
        }
        return index + 1
    }

    /// In one line, without what LaTeX leaves of bold mathematics.
    public static func clean(_ title: String) -> String {
        title.replacing(/bold0mu mumu(?:\s*\d{4}\/\d\d\/\d\d ver: [\d.]+ subfig package)?/, with: "")
            .replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A number set apart from its title comes as a line of its own.
    private static func withNumbers(_ lines: [TextLine]) -> [TextLine] {
        lines.reduce(into: []) { whole, line in
            guard let last = whole.last, last.text.count <= 6, ReferenceList.isOneRow(last, line), line.box.minX > last.box.maxX,
                  line.box.minX - last.box.maxX < 4 * line.box.height,
                  last.text.trimmingCharacters(in: .whitespaces).wholeMatch(of: /(?:\d{1,2}(?:\.\d{1,2})?|[IVX]{1,5}|[A-Z](?:\.\d{1,2})?)\.?/) != nil else {
                return whole.append(line)
            }
            whole[whole.count - 1] = last.joined(to: line, by: " ")
        }
    }
}
