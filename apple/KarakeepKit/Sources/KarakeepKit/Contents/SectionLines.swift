import Foundation

/// What of a model's lines is shown.
enum SectionLines {
    /// Without a line that has a number its section doesn't, or for a section that wasn't asked about.
    static func checked(_ lines: [Int: String], for paper: PaperText) -> [Int: String] {
        var kept: [Int: String] = [:]
        for (index, part) in paper.parts.enumerated() {
            guard let line = lines[part.id]?.worded else { continue }
            let under = paper.parts[(index + 1)...].prefix { $0.level > part.level }
            let own = ([part] + under).map { $0.title + "\n" + $0.text }.joined(separator: "\n")
            if numbers(in: line).isSubset(of: numbers(in: own, orSpaced: true)) { kept[part.id] = line }
        }
        return kept
    }

    /// "1,000" and "1000" are one number, and so is "1 000", which may be two as well.
    private static func numbers(in text: String, orSpaced: Bool = false) -> Set<String> {
        var found = Set(text.matches(of: /\d+(?:[.,]\d+)*/).map { plain(String($0.output)) })
        if orSpaced {
            found.formUnion(text.matches(of: /\d{1,3}(?:[ \u{A0}\u{2009}\u{202F}]\d{3})+(?!\d)/).map { $0.output.filter(\.isNumber) })
            // A point set apart by the page.
            found.formUnion(text.matches(of: /(\d+)\s?\.\s?(\d+)/).map { "\($0.1).\($0.2)" })
        }
        return found
    }

    private static func plain(_ number: String) -> String {
        number.wholeMatch(of: /\d{1,3}(?:,\d{3})+(?:\.\d+)?/) != nil ? number.replacing(",", with: "") : number
    }
}
