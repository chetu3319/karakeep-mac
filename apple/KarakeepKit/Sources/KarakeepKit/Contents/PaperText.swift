import Foundation

/// What a model is told of a paper to write a line on each section: its title, and each section's title and text. Nothing else of the
/// reader's goes with it.
public struct PaperText: Sendable, Equatable {
    public struct Part: Sendable, Equatable {
        /// The section's number in the list.
        public let id: Int
        public let level: Int
        public let title: String
        /// Its own words, without those of the parts under it, which follow it.
        public let text: String

        public init(id: Int, level: Int, title: String, text: String) {
            self.id = id
            self.level = level
            self.title = title
            self.text = text
        }
    }

    public let title: String?
    public let parts: [Part]

    public init(title: String?, parts: [Part]) {
        self.title = title
        self.parts = parts
    }

    /// References, acknowledgements and the like are left out, and so is a section with no words.
    public init(title: String?, sections: [PaperSection], of text: PDFText) {
        let all = sections.indices.compactMap { index -> Part? in
            let section = sections[index]
            guard !Headings.isAround(section.title) else { return nil }
            let under = sections[(index + 1)...].prefix { $0.level > section.level }
            // To its first part, wherever the file tells that.
            let end = under.map(\.text.lowerBound).filter { $0 >= section.text.lowerBound }.min() ?? section.text.upperBound
            let own = Self.withoutEnd(text.text(in: section.text.lowerBound..<min(end, section.text.upperBound)))
            guard !under.isEmpty || own.split(whereSeparator: \.isWhitespace).count >= 5 else { return nil }
            return Part(id: section.id, level: section.level, title: section.title, text: ExplainPrompt.squeezed(own))
        }
        self.init(title: title, parts: all)
    }

    /// Without the references or thanks that a list of sections may not tell of.
    private static func withoutEnd(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        let end = lines.firstIndex { line in
            line.count < 60 && Headings.isAround(line) || line.contains(/^\s*(?:Acknowledge?ments?|ACKNOWLEDGE?MENTS?)\b/)
        }
        return lines[..<(end ?? lines.count)].joined(separator: "\n")
    }
}
