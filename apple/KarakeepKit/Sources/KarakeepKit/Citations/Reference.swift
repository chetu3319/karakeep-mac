import Foundation

/// One entry of a paper's reference list, and what can be read from it to find the paper it means.
public struct Reference: Sendable, Hashable {
    /// As it is printed, with its lines joined.
    public let text: String
    public let arxiv: ArxivID?
    public let doi: String?
    public let year: Int?
    /// A guess, only to ask with: whether an answer is the paper meant is judged by the whole text.
    let title: String?

    public init(_ text: String) {
        self.text = text
        arxiv = Self.arxiv(in: text)
        doi = Self.doi(in: text)
        year = Self.year(in: text)
        title = Self.title(in: text)
    }

    // MARK: Numbers

    private static func arxiv(in text: String) -> ArxivID? {
        for match in text.matches(of: /(?i)(?:arxiv(?:\.org\/(?:abs|pdf|html)\/|[\s:.]*)|\babs\/)\s*(\d{4})\.\s?(\d{4,5})(?!\d)/) {
            if let id = ArxivID("\(match.1).\(match.2)") { return id }
        }
        // A hyphen may have gone with the end of a line.
        let old = /(?i)(?:^|[^\p{L}\d])(astro|cond|gr|hep|math|nucl|quant|nlin|physics|cs)(?:-?\s?(ph|mat|qc|ex|lat|th))?(?:\.[a-z]{2})?\/\s?(\d{7})(?!\d)/
        for match in text.matches(of: old) {
            let archive = [match.1, match.2].compactMap { $0?.lowercased() }.joined(separator: "-")
            if let id = ArxivID("\(archive)/\(match.3)") { return id }
        }
        return nil
    }

    private static func doi(in text: String) -> String? {
        for match in text.matches(of: /(?:^|[^\d.])(10\.\s?\d{4,9})\/\s?([^\s"“”<>,;]+)/) {
            var end = String(match.2)
            while let last = end.last, ".:'’".contains(last) || closesNothing(last, in: end) { end.removeLast() }
            // arXiv's own are its numbers, which are read above.
            guard end.contains(where: \.isNumber), !end.lowercased().hasPrefix("arxiv") else { continue }
            return match.1.filter { !$0.isWhitespace } + "/" + end
        }
        return nil
    }

    private static func closesNothing(_ last: Character, in text: String) -> Bool {
        guard let opening: Character = [")": "(", "]": "["][last] else { return false }
        return text.count { $0 == last } > text.count { $0 == opening }
    }

    private static func year(in text: String) -> Int? {
        if let match = text.firstMatch(of: /\(((?:19|20)\d\d)[a-z]?\)/) { return Int(match.1) }
        let plain = text.replacing(/(?i)https?:\S+|10\.\d{4,9}\/\s?\S+|\d{4}\.\s?\d{4,5}|\/\d{7}|\d+\s?[-–—]\s?\d+/, with: " ")
        return plain.matches(of: /(?:^|[^\d.])((?:19|20)\d\d)[a-z]?(?![\d\p{L}])/).last.flatMap { Int($0.1) }
    }

    // MARK: The title

    private static func title(in text: String) -> String? {
        let text = mended(text).replacing(/^\s*(?:\[[^\]]{1,12}\]|\d{1,3}\.)\s*/, with: "")
        if let quoted = text.firstMatch(of: /[“"]([^”"]{8,}?)[,.]?[”"]/), let title = wordy(String(quoted.1)) { return title }
        // "Authors. 2018. Title." and "Authors (2018). Title."
        if let match = text.firstMatch(of: /^(.{2,}?)[.,]?\s\(?(?:19|20)\d\d[a-z]?\)?[.:]\s+(\p{L}.+)$/), areNames(match.1),
           let title = wordy(sentence(match.2)) { return title }
        let person = /^(?:(?:and|&)\s+)?\p{L}[\p{L}’'`´¨˘ˇ\s\-]{0,40},\s(?:\p{Lu}\.[\s\-]?)+(?:Jr\.)?[,;]?\s*/
        if text.firstMatch(of: person) != nil {
            var rest = text[...]
            while let match = rest.firstMatch(of: person) { rest = rest[match.range.upperBound...] }
            if let match = rest.firstMatch(of: /^(?:and\s+)?(?:et al\.|others\.?),?\s+/) { rest = rest[match.range.upperBound...] }
            return wordy(sentence(rest))
        }
        // "Hinton, Geoffrey E. Title": the initial ends the names there.
        let last = /^\p{L}[^,.]*,\s(?:[^.]*(?:\p{Lu}\.[^.]*)*?\band\s\p{L}[^,.]*,\s)?\p{Lu}\p{Ll}+(?:\s\p{Lu}\.)+\s/
        if let match = text.firstMatch(of: last) {
            return wordy(sentence(text[match.range.upperBound...]))
        }
        let first = sentence(text[...])
        if areNames(first), let title = wordy(sentence(text.dropFirst(first.count).drop { ". ".contains($0) })) { return title }
        // "A. One and B. Two, Title, Journal 5 (1986)."
        var parts = first.split(separator: ", ")[...]
        guard parts.count > 1 else { return nil }
        while let part = parts.first, part.wholeMatch(of: /(?:and\s)?(?:\p{Lu}\.[\s\-]?)+\p{L}[^\d]*|(?:and\s)?Jr\.?|et al\.?/) != nil,
              areNames(part) { parts.removeFirst() }
        return parts.first.flatMap { wordy(String($0)) }
    }

    /// Words that a line's end broke in two, whole again.
    private static func mended(_ text: String) -> String { text.replacing(/(\p{L})[-‐]\s(\p{Ll})/) { "\($0.1)\($0.2)" } }

    /// Up to the first full stop that ends more than an initial.
    private static func sentence(_ text: Substring) -> String {
        for match in text.matches(of: /[.?!][”"’]?(?:\s|$)/) {
            let before = text[..<match.range.lowerBound]
            if text[match.range.lowerBound] != "." { return String(before) + String(text[match.range.lowerBound]) }
            if before.firstMatch(of: /(?:^|[\s.\-‐(])(?:\p{Lu}|vs|e\.g|i\.e|St|Jr)$/) == nil { return String(before) }
        }
        return String(text)
    }

    private static func areNames(_ text: some StringProtocol) -> Bool {
        let small: Set<String> = ["and", "et", "al", "al.", "others", "van", "von", "der", "den", "de", "la", "le", "del", "da", "di", "dos", "du", "ten", "ter", "el", "al-", "y"]
        guard !text.contains(where: \.isNumber) else { return false }
        return text.split { $0 == " " || $0 == "," || $0 == ";" }.allSatisfy { word in
            small.contains(word.lowercased()) || word == "&" || word.first { $0.isLetter }?.isUppercase == true
        }
    }

    /// Nil for what is too little to ask with, such as a journal's short name.
    private static func wordy(_ text: String) -> String? {
        let title = text.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:“”\""))
        let letters = title.filter(\.isLetter)
        guard title.split(separator: " ").count > 1, letters.count > 5, letters.count(where: \.isLowercase) * 3 > letters.count,
              title.firstMatch(of: /^(?i:https?:|url\b|doi\b|arxiv|in press|available)/) == nil else { return nil }
        return title
    }

    // MARK: Whether a paper is the one meant

    /// For a paper found by its title: all of the title is printed here, not as part of a longer one, with its first author's
    /// name before it, as different papers share a title. The years are at most one apart.
    func prints(title: String, year: Int?, authors: [String]) -> Bool {
        if let year, let printed = self.year, abs(year - printed) > 1 { return false }
        guard let first = authors.first else { return false }
        return places(of: title).contains { place in
            begins(place.lowerBound) && ends(place.upperBound) && Self.names([first], in: String(text[..<place.lowerBound]))
        }
    }

    /// For a paper found by its number, which may be misprinted: its title or one of its authors is here.
    func names(title: String, authors: [String]) -> Bool { !places(of: title).isEmpty || Self.names(authors, in: text) }

    private func places(of title: String) -> [Range<String.Index>] {
        let title = Self.folded(title).map(\.letter)
        let printed = Self.folded(text)
        guard !title.isEmpty, title.count <= printed.count else { return [] }
        return (0...(printed.count - title.count)).compactMap { start in
            guard (0..<title.count).allSatisfy({ printed[start + $0].letter == title[$0] }) else { return nil }
            return printed[start].index..<text.index(after: printed[start + title.count - 1].index)
        }
    }

    private func begins(_ index: String.Index) -> Bool {
        guard let before = text[..<index].last(where: { !$0.isWhitespace && !"“”\"‘'".contains($0) }) else { return true }
        return ".,;)]?!".contains(before)
    }

    private func ends(_ index: String.Index) -> Bool {
        let after = text[index...].drop { $0.isWhitespace || "“”\"’'".contains($0) }
        guard let next = after.first else { return true }
        return ".,;([?!".contains(next) || after.firstMatch(of: /^(?:[Ii]n|arXiv|CoRR)\b/) != nil
    }

    /// Whether the family name of one of the authors is there.
    private static func names(_ authors: [String], in text: String) -> Bool {
        func words(_ text: String) -> [String] {
            text.split { $0.isWhitespace || ",;.()[]&-‐".contains($0) }.map { String(folded(String($0)).map(\.letter)) }
        }
        let printed = Set(words(mended(text)))
        return authors.contains { author in
            words(author).last { $0.count > 1 && !["jr", "sr", "ii", "iii"].contains($0) }.map(printed.contains) ?? false
        }
    }

    /// Letters and digits alone, small and without accents, each with its place. Some PDFs have an accent beside its letter.
    private static func folded(_ text: String) -> [(letter: Character, index: String.Index)] {
        text.indices.flatMap { index -> [(letter: Character, index: String.Index)] in
            // These have no accent to take off.
            (["ł": "l", "Ł": "l", "ø": "o", "Ø": "o", "đ": "d", "Đ": "d", "ı": "i"][text[index]] ?? String(text[index])).precomposedStringWithCompatibilityMapping
                .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
                .filter { $0.isLetter || $0.isNumber }.map { ($0, index) }
        }
    }
}
