import KarakeepKit
import SwiftUI

/// The bookmark as the thing it is: a clipping, a ruled card or a document.
struct BookmarkObject<Picture: View>: View {
    let bookmark: Bookmark
    var hasPicture = false
    /// A link's, printed at the top of its clipping.
    @ViewBuilder var picture: Picture

    var body: some View {
        switch bookmark.content {
        case .link(let link):
            LinkClipping(bookmark: bookmark, link: link, hasPicture: hasPicture) { picture }
        case .text(let text):
            NoteCard(bookmark: bookmark, text: text.text)
        case .asset(let asset):
            DocumentSheet(bookmark: bookmark, fileName: asset.fileName?.nonBlank)
        case .unknown:
            DocumentSheet(bookmark: bookmark, fileName: nil)
        }
    }
}

extension String {
    /// The trimmed string, or nil when there is nothing in it.
    var nonBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension Date {
    /// "17 Nov 2026", in the system's order.
    var objectDate: String { formatted(.dateTime.day().month(.abbreviated).year()) }
}

/// Something cut from a page: its picture, what it says it is about, and the facts.
private struct LinkClipping<Picture: View>: View {
    let bookmark: Bookmark
    let link: LinkContent
    let hasPicture: Bool
    @ViewBuilder let picture: Picture

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space4) {
            picture
            if let description = link.description?.nonBlank {
                Text(description)
                    .font(.kk.reading)
                    .foregroundStyle(Color.kk.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            LinkFacts(bookmark: bookmark, link: link, isRuledOff: hasPicture || link.description?.nonBlank != nil)
        }
        .padding(.horizontal, Metrics.space4)
        .padding(.vertical, Metrics.space6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { ObjectSurface(TornEdgeShape()) }
    }
}

/// The printed-form rows at the foot of anything made from a link.
struct LinkFacts: View {
    let bookmark: Bookmark
    let link: LinkContent
    /// Whether there is something above for the first line to divide them from.
    var isRuledOff = true

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space2) {
            if isRuledOff { DottedRule(.sub) }
            FactRow(label: "URL", value: link.url.absoluteString, help: link.url.absoluteString)
            DottedRule(.sub)
            FactRow(label: "Saved", value: bookmark.createdAt.objectDate)
        }
    }
}

private struct NoteCard: View {
    let bookmark: Bookmark
    let text: String
    @ScaledMetric(relativeTo: .body) private var lineHeight = 24

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.kk.pink.frame(height: 2)
            RuledText(text: text.trimmingCharacters(in: .newlines))
            FactRow(label: "Saved", value: bookmark.createdAt.objectDate)
                .ruledLine(height: lineHeight)
        }
        .padding(.top, Metrics.space3)
        .padding(.horizontal, Metrics.space4)
        .padding(.bottom, Metrics.space4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { ObjectSurface(RoundedRectangle(cornerRadius: Metrics.radiusMd)) }
    }
}

/// A sheet with its corner folded: a PDF or other file.
private struct DocumentSheet: View {
    let bookmark: Bookmark
    let fileName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space2) {
            if let fileName {
                FactRow(label: "File", value: fileName, help: fileName)
                DottedRule(.sub)
            }
            FactRow(label: "Saved", value: bookmark.createdAt.objectDate)
        }
        .padding(.horizontal, Metrics.space4)
        .padding(.top, Metrics.space8)
        .padding(.bottom, Metrics.space4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let shape = FoldedCornerShape()
            ObjectSurface(shape)
            GeometryReader { geometry in
                let flap = shape.flap(in: CGRect(origin: .zero, size: geometry.size).insetBy(dx: 0.5, dy: 0.5))
                flap.fill(Color.kk.paperRaised)
                flap.stroke(Color.kk.hairline, style: StrokeStyle(lineWidth: 1, lineJoin: .round))
            }
        }
    }
}
