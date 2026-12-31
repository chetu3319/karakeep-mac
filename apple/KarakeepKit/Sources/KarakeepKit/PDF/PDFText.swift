import Foundation

/// Part of one page, in UTF-16 units of that page's text.
public struct PageSpan: Sendable, Equatable {
    public let page: Int
    public let range: Range<Int>

    public init(page: Int, range: Range<Int>) {
        self.page = page
        self.range = range
    }
}

/// How a highlight is kept: Karakeep has no page or position, only offsets into the text and the words themselves.
public struct Quote: Sendable, Equatable {
    public let startOffset: Int
    public let endOffset: Int
    public let text: String
    public let prefix: String?
    public let suffix: String?

    public init(startOffset: Int, endOffset: Int, text: String, prefix: String?, suffix: String?) {
        self.startOffset = startOffset
        self.endOffset = endOffset
        self.text = text
        self.prefix = prefix
        self.suffix = suffix
    }
}

/// A PDF's text, with all pages laid end to end, and the finding of quotes in it.
public struct PDFText: Sendable {
    private static let context = 32

    private let units: [UInt16]
    /// Where each page begins in `units`, and the total.
    private let starts: [Int]
    /// Compared form, and the same with no spaces or hyphens at all, for lines and pages joined differently.
    private let loose: Folded
    private let tight: Folded

    public init(pages: [String]) {
        var units: [UInt16] = []
        var starts = [0]
        var folder = Folder()
        for page in pages {
            for unit in page.utf16 {
                folder.add(unit, at: units.count)
                units.append(unit)
            }
            // The next page starts a new line, which is not part of the text.
            folder.lineBreak()
            starts.append(units.count)
        }
        folder.finish()
        self.units = units
        self.starts = starts
        loose = folder.folded
        tight = folder.folded.tightened()
    }

    public var isEmpty: Bool { loose.units.isEmpty }
    /// In UTF-16 units, as the offsets are.
    public var length: Int { units.count }

    /// Where a place on a page is in the whole text.
    public func offset(page: Int, unit: Int) -> Int {
        guard page >= 0, page < starts.count - 1 else { return page < 0 ? 0 : units.count }
        return min(starts[page] + max(unit, 0), starts[page + 1])
    }

    /// Part of the whole text, with a new line between pages.
    public func text(in range: Range<Int>) -> String { paged(range.clamped(to: 0..<units.count)) }

    // MARK: Describing a selection

    /// The record of a selection, or nil if there are no words in it.
    public func quote(_ spans: [PageSpan]) -> Quote? {
        var ranges: [Range<Int>] = []
        for span in spans where span.page >= 0 && span.page < starts.count - 1 {
            let length = starts[span.page + 1] - starts[span.page]
            var lower = starts[span.page] + min(max(span.range.lowerBound, 0), length)
            var upper = starts[span.page] + min(max(span.range.upperBound, 0), length)
            while lower < upper, Self.isSpace(units[lower]) { lower += 1 }
            while lower < upper, Self.isSpace(units[upper - 1]) { upper -= 1 }
            if lower < upper { ranges.append(lower..<upper) }
        }
        guard let start = ranges.first?.lowerBound, let end = ranges.last?.upperBound else { return nil }
        var from = max(0, start - Self.context)
        if from > 0, UTF16.isTrailSurrogate(units[from]) { from += 1 }
        var to = min(units.count, end + Self.context)
        if to < units.count, UTF16.isTrailSurrogate(units[to]) { to -= 1 }
        return Quote(startOffset: start, endOffset: end,
                     text: ranges.map { string($0) }.joined(separator: "\n"),
                     prefix: from < start ? string(from..<start) : nil,
                     suffix: end < to ? string(end..<to) : nil)
    }

    // MARK: Placing a highlight

    /// Where the highlight's words are, or nil. The stored offsets are used if the words are there and what surrounds them
    /// agrees; otherwise the occurrence with the best context, then the nearest to the old offset.
    public func place(_ highlight: Highlight) -> [PageSpan]? {
        guard let text = highlight.text else { return nil }
        let quote = Folded(text)
        let squashed = quote.tightened()
        guard !squashed.units.isEmpty else { return nil }
        let before = Folded(highlight.prefix ?? "").tightened().units
        let after = Folded(highlight.suffix ?? "").tightened().units

        let (start, end) = (highlight.startOffset, highlight.endOffset)
        if start >= 0, end <= units.count, start < end, Folded(string(start..<end)).tightened().units == squashed.units {
            let first = tight.index(atOrAfter: start), last = tight.index(atOrAfter: end)
            if agreement(before, before: first) == before.count, agreement(after, after: last) == after.count {
                return spans(start..<end)
            }
        }

        var found = loose.occurrences(of: quote.units)
        if found.isEmpty { found = tight.occurrences(of: squashed.units) }
        var best: (range: Range<Int>, score: Int, distance: Int)?
        for range in found {
            let score = agreement(before, before: tight.index(atOrAfter: range.lowerBound))
                + agreement(after, after: tight.index(atOrAfter: range.upperBound))
            // Offsets come from a server, so this must not overflow.
            let distance = abs(range.lowerBound - min(max(start, 0), units.count))
            if best == nil || score > best!.score || (score == best!.score && distance < best!.distance) {
                best = (range, score, distance)
            }
        }
        return best.map { spans($0.range) }
    }

    /// How many units of `prefix` match, going back from `index` in the tight form.
    private func agreement(_ prefix: [UInt16], before index: Int) -> Int {
        var count = 0
        while count < prefix.count, count < index, tight.units[index - 1 - count] == prefix[prefix.count - 1 - count] {
            count += 1
        }
        return count
    }

    private func agreement(_ suffix: [UInt16], after index: Int) -> Int {
        var count = 0
        while count < suffix.count, index + count < tight.units.count, tight.units[index + count] == suffix[count] { count += 1 }
        return count
    }

    private func spans(_ range: Range<Int>) -> [PageSpan] {
        // The page holding the first unit: the last start at or before it.
        var low = 0, high = starts.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if starts[middle] <= range.lowerBound { low = middle } else { high = middle }
        }
        var spans: [PageSpan] = []
        var page = low
        while page < starts.count - 1, starts[page] < range.upperBound {
            let from = max(range.lowerBound, starts[page]) - starts[page]
            let to = min(range.upperBound, starts[page + 1]) - starts[page]
            if from < to { spans.append(PageSpan(page: page, range: from..<to)) }
            page += 1
        }
        return spans
    }

    // MARK: For an explanation

    /// Where these words are, however the PDF has them written. Nil for fewer than four words, which are found by chance.
    public func find(_ quote: String) -> [PageSpan]? {
        guard quote.split(whereSeparator: \.isWhitespace).count >= 4 else { return nil }
        let quote = Folded(quote)
        let found = loose.occurrences(of: quote.units).first ?? tight.occurrences(of: quote.tightened().units).first
        return found.map(spans)
    }

    /// Up to so many units of the text on each side of a selection, with a new line between pages.
    public func surroundings(of spans: [PageSpan], characters: Int) -> (before: String, after: String) {
        guard let quote = quote(spans) else { return ("", "") }
        var from = max(0, quote.startOffset - characters)
        if from < quote.startOffset, UTF16.isTrailSurrogate(units[from]) { from += 1 }
        var to = min(units.count, quote.endOffset + characters)
        if to < units.count, UTF16.isTrailSurrogate(units[to]) { to -= 1 }
        return (paged(from..<quote.startOffset), paged(quote.endOffset..<to))
    }

    private func paged(_ range: Range<Int>) -> String {
        guard !range.isEmpty else { return "" }
        return spans(range).map { string(starts[$0.page] + $0.range.lowerBound..<starts[$0.page] + $0.range.upperBound) }
            .joined(separator: "\n")
    }

    /// What follows the word on the first page, or that page's beginning. Roughly a paragraph: no more is needed.
    public var abstract: String? {
        guard starts.count > 1 else { return nil }
        let page = string(0..<starts[1])
        let start = page.range(of: "abstract", options: .caseInsensitive)?.upperBound ?? page.startIndex
        return String(page[start...].trimmingCharacters(in: .whitespacesAndNewlines).prefix(1500)).worded
    }

    private func string(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }

    private static func isSpace(_ unit: UInt16) -> Bool {
        unit <= 32 ? unit == 32 || (9...13).contains(unit) : Unicode.Scalar(unit)?.properties.isWhitespace == true
    }

    // MARK: Folding

    /// Text reduced to what is compared, each unit knowing where in the original it came from.
    private struct Folded: Sendable {
        var units: [UInt16] = []
        var origins: [Int32] = []

        init() {}

        init(_ string: String) {
            var folder = Folder()
            for (index, unit) in string.utf16.enumerated() { folder.add(unit, at: index) }
            folder.finish()
            self = folder.folded
            if units.last == 32 {
                units.removeLast()
                origins.removeLast()
            }
        }

        mutating func append(_ unit: UInt16, _ origin: Int) {
            units.append(unit)
            origins.append(Int32(truncatingIfNeeded: origin))
        }

        func tightened() -> Folded {
            var tight = Folded()
            tight.units.reserveCapacity(units.count)
            tight.origins.reserveCapacity(units.count)
            for (unit, origin) in zip(units, origins) where unit != 32 && unit != 45 {
                tight.units.append(unit)
                tight.origins.append(origin)
            }
            return tight
        }

        /// The first unit that came from `origin` or later.
        func index(atOrAfter origin: Int) -> Int {
            var low = 0, high = origins.count
            while low < high {
                let middle = (low + high) / 2
                if origins[middle] < origin { low = middle + 1 } else { high = middle }
            }
            return low
        }

        /// Every place `needle` is, as ranges of the original. Boyer–Moore–Horspool: it skips most of a long book.
        func occurrences(of needle: [UInt16]) -> [Range<Int>] {
            let length = needle.count
            guard length > 0, length <= units.count else { return [] }
            var skip = [Int](repeating: length, count: 256)
            for index in 0..<(length - 1) { skip[Int(needle[index] & 0xff)] = length - 1 - index }
            var found: [Range<Int>] = []
            units.withUnsafeBufferPointer { text in
                needle.withUnsafeBufferPointer { needle in
                    var at = 0
                    while at <= text.count - length {
                        var index = length - 1
                        while index >= 0, text[at + index] == needle[index] { index -= 1 }
                        if index < 0 {
                            found.append(Int(origins[at])..<Int(origins[at + length - 1]) + 1)
                        }
                        at += skip[Int(text[at + length - 1] & 0xff)]
                    }
                }
            }
            return found
        }
    }

    /// The loose matching of `src/shared/quoteMatch.ts`: lower case, one space for any run of it, ligatures spelled out,
    /// straight quotes, and no hyphen where a line was broken.
    private struct Folder {
        var folded = Folded()
        /// A hyphen after a letter, held until it is known whether the line ends there.
        private var hyphen: Int?
        private var space: Int?
        private var broke = false
        private var high: (unit: UInt16, at: Int)?

        mutating func add(_ unit: UInt16, at index: Int) {
            if unit == 0xAD { return }
            if PDFText.isSpace(unit) {
                space = space ?? index
                if unit == 10 || unit == 13 || unit == 0x2028 { broke = true }
                return
            }
            if let hyphen {
                self.hyphen = nil
                if broke {
                    space = nil
                } else {
                    folded.append(45, hyphen)
                }
            }
            if let space, !folded.units.isEmpty { folded.append(32, space) }
            space = nil
            broke = false
            if unit == 45 || unit == 0x2010, let last = folded.units.last, last != 32, isWordUnit(last) {
                hyphen = index
                return
            }
            emit(unit, at: index)
        }

        mutating func lineBreak() {
            space = space ?? folded.origins.last.map { Int($0) }
            broke = true
        }

        mutating func finish() {
            if let hyphen { folded.append(45, hyphen) }
            if let space, !folded.units.isEmpty { folded.append(32, space) }
            hyphen = nil
            space = nil
        }

        private func isWordUnit(_ unit: UInt16) -> Bool {
            if unit < 128 { return (48...57).contains(unit) || (97...122).contains(unit) }
            // Half of a surrogate pair is taken for a letter.
            guard let scalar = Unicode.Scalar(unit) else { return true }
            return scalar.properties.isAlphabetic || scalar.properties.numericType != nil
        }

        private mutating func emit(_ unit: UInt16, at index: Int) {
            switch unit {
            case 65...90: folded.append(unit + 32, index)
            case 0..<128: folded.append(unit, index)
            case 0xFB00: spell("ff", index)
            case 0xFB01: spell("fi", index)
            case 0xFB02: spell("fl", index)
            case 0xFB03: spell("ffi", index)
            case 0xFB04: spell("ffl", index)
            case 0xFB05, 0xFB06: spell("st", index)
            case 0x201C...0x201F: folded.append(34, index)
            case 0x2018...0x201B: folded.append(39, index)
            case 0x2010: folded.append(45, index)
            default:
                guard let scalar = Unicode.Scalar(unit), scalar.properties.changesWhenLowercased else {
                    return folded.append(unit, index)
                }
                for lower in scalar.properties.lowercaseMapping.utf16 { folded.append(lower, index) }
            }
        }

        private mutating func spell(_ letters: String, _ index: Int) {
            for unit in letters.utf16 { folded.append(unit, index) }
        }
    }
}
