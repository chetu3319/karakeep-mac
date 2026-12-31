import CoreGraphics
import Foundation

/// A section of a paper, or a part right under one.
public struct PaperSection: Sendable, Equatable, Identifiable {
    /// Its number in the list, from 0.
    public let id: Int
    /// 0 for a section, 1 for a part of one.
    public let level: Int
    public let title: String
    public let place: Destination
    /// Its title as printed, if that was found.
    public let words: [PageSpan]
    /// All it says, with its parts', in units of the whole text.
    public let text: Range<Int>

    public init(id: Int, level: Int, title: String, place: Destination, words: [PageSpan] = [], text: Range<Int>) {
        self.id = id
        self.level = level
        self.title = title
        self.place = place
        self.words = words
        self.text = text
    }
}

/// A title found in a paper, before it is known how far its section goes.
public struct Heading: Sendable, Equatable {
    public let level: Int
    public let title: String
    public let place: Destination
    public let words: [PageSpan]

    public init(level: Int, title: String, place: Destination, words: [PageSpan]) {
        self.level = level
        self.title = title
        self.place = place
        self.words = words
    }
}

extension PaperSection {
    /// Each goes on to the next of its level or above. Where a page is told in another order than it is read, that is the next one
    /// in the text.
    public static func sections(_ headings: [Heading], in text: PDFText) -> [PaperSection] {
        let places = headings.map { heading -> Range<Int> in
            guard let first = heading.words.first, let last = heading.words.last else {
                let start = text.offset(page: heading.place.page, unit: 0)
                return start..<start
            }
            return text.offset(page: first.page, unit: first.range.lowerBound)..<text.offset(page: last.page, unit: last.range.upperBound)
        }
        return headings.indices.map { index in
            let start = places[index].upperBound
            let next = headings.indices.filter { $0 != index && headings[$0].level <= headings[index].level && places[$0].lowerBound >= start }
                .map { places[$0].lowerBound }.min() ?? text.length
            return PaperSection(id: index, level: headings[index].level, title: headings[index].title, place: headings[index].place,
                                words: headings[index].words, text: start..<max(start, next))
        }
    }
}
