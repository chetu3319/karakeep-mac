import KarakeepKit
import SwiftUI

/// The bookmark as the thing it is: a clipping, a ruled card or a document.
struct BookmarkObject: View {
    let bookmark: Bookmark
    /// A link's site icon, when it was found on the page.
    var siteIcon: CGImage?

    var body: some View {
        switch bookmark.content {
        case .link(let link):
            if bookmark.kind == .article {
                ArticleClipping(bookmark: bookmark, link: link, siteIcon: siteIcon)
            } else {
                LinkCard(bookmark: bookmark, link: link, siteIcon: siteIcon)
            }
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

/// A newspaper clipping: masthead, double rule, date and byline, standfirst, facts.
private struct ArticleClipping: View {
    let bookmark: Bookmark
    let link: LinkContent
    let siteIcon: CGImage?
    @ScaledMetric(relativeTo: .title2) private var iconSize = 20

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.space3) {
            if let masthead = link.publisher?.nonBlank ?? bookmark.domain {
                VStack(spacing: Metrics.space2) {
                    Text(masthead)
                        .font(.system(.title2, design: .serif).bold())
                        .textCase(.uppercase)
                        .foregroundStyle(Color.kk.ink)
                        .lineLimit(1)
                        .help(masthead)
                        .frame(maxWidth: .infinity)
                        // As much on the leading side keeps the masthead centred.
                        .padding(.leading, siteIcon == nil ? 0 : iconSize + Metrics.space2)
                        .siteIcon(siteIcon, size: iconSize)
                    VStack(spacing: 2) {
                        Color.kk.ink.frame(height: 1)
                        Color.kk.ink.frame(height: 1)
                    }
                }
            }
            byline
            if let description = link.description?.nonBlank {
                Text(description)
                    .font(.kk.reading)
                    .foregroundStyle(Color.kk.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: Metrics.space2) {
                DottedRule(.sub)
                FactRow(label: "URL", value: link.url.absoluteString, help: link.url.absoluteString)
                DottedRule(.sub)
                FactRow(label: "Saved", value: bookmark.createdAt.objectDate)
            }
        }
        .padding(.horizontal, Metrics.space4)
        .padding(.vertical, Metrics.space6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { ObjectSurface(TornEdgeShape()) }
    }

    /// Date leading and author trailing, or one under the other where they do not fit.
    @ViewBuilder private var byline: some View {
        let date = link.datePublished.map {
            Text($0.objectDate)
                .font(.kk.kicker)
                .textCase(.uppercase)
                .tracking(0.88)
                .foregroundStyle(Color.kk.inkMuted)
        }
        let author = link.author?.nonBlank.map {
            Text("By \($0)")
                .font(.kk.reading.italic())
                .foregroundStyle(Color.kk.ink)
        }
        if date != nil || author != nil {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Metrics.space3) {
                    date
                    Spacer(minLength: 0)
                    author.lineLimit(1)
                }
                VStack(alignment: .leading, spacing: Metrics.space1) {
                    date
                    author
                }
            }
            .textSelection(.enabled)
        }
    }
}

/// The frame shared by the two ruled cards.
private struct RuledCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.top, Metrics.space3)
            .padding(.horizontal, Metrics.space4)
            .padding(.bottom, Metrics.space4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { ObjectSurface(RoundedRectangle(cornerRadius: Metrics.radiusMd)) }
    }
}

private struct LinkCard: View {
    let bookmark: Bookmark
    let link: LinkContent
    let siteIcon: CGImage?
    @ScaledMetric(relativeTo: .body) private var lineHeight = 24
    @ScaledMetric(relativeTo: .title2) private var headerSize = 20

    var body: some View {
        RuledCard {
            VStack(alignment: .leading, spacing: Metrics.space1) {
                if let header = link.publisher?.nonBlank ?? bookmark.domain {
                    Text(header)
                        .font(.system(size: headerSize, weight: .semibold, design: .serif))
                        .foregroundStyle(Color.kk.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(header)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .siteIcon(siteIcon, size: headerSize)
                }
                Color.kk.pink.frame(height: 2)
            }
            if let description = link.description?.nonBlank {
                RuledText(text: description)
            }
            FactRow(label: "URL", value: link.url.absoluteString, help: link.url.absoluteString)
                .ruledLine(height: lineHeight)
            FactRow(label: "Saved", value: bookmark.createdAt.objectDate)
                .ruledLine(height: lineHeight)
        }
    }
}

private struct NoteCard: View {
    let bookmark: Bookmark
    let text: String
    @ScaledMetric(relativeTo: .body) private var lineHeight = 24

    var body: some View {
        RuledCard {
            Color.kk.pink.frame(height: 2)
            RuledText(text: text.trimmingCharacters(in: .newlines))
            FactRow(label: "Saved", value: bookmark.createdAt.objectDate)
                .ruledLine(height: lineHeight)
        }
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
