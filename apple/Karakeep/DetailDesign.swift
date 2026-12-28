import KarakeepKit
import SwiftUI

/// How a bookmark is laid out between its keys and its sections. To give another type of link its own look: add a case, say in
/// `init` which bookmarks it is for, and draw it in `DetailColumn.content`.
enum DetailDesign: Hashable {
    /// Any page, note or file.
    case general
    case paper(ArxivID)
    case video(VideoLink)
    case post(PostLink)

    /// - Parameter paper: What arXiv was found to say of it: an uploaded paper can't be told by its address.
    init(_ bookmark: Bookmark, paper: ArxivPaper? = nil) {
        if let id = bookmark.arxivID ?? paper?.id {
            self = .paper(id)
        } else if let video = bookmark.video {
            self = .video(video)
        } else if let post = bookmark.post {
            self = .post(post)
        } else {
            self = .general
        }
    }

    /// The name and symbol of the type, and of its site where that is always the same.
    func label(for bookmark: Bookmark) -> (kind: String, systemImage: String, site: String?) {
        switch self {
        case .general: (bookmark.kind.label, bookmark.kind.systemImage, nil)
        case .paper: ("Paper", "text.document", "arXiv")
        case .video(let video): ("Video", "play.rectangle", video.site.rawValue)
        case .post(let post): ("Post", "text.bubble", post.site.rawValue)
        }
    }
}

/// Where a bookmark is from: the site's icon and name, then its kind and date. A note or a file has only its kind.
struct SourceLine: View {
    let bookmark: Bookmark
    let design: DetailDesign
    let icon: CGImage?
    let date: Date?

    var body: some View {
        let label = design.label(for: bookmark)
        SourceHeading(icon: icon, symbol: label.systemImage, name: name(label.site), facts: facts(label.kind, site: label.site))
    }

    private func name(_ site: String?) -> String? {
        guard case .link(let link) = bookmark.content else { return site }
        return site ?? link.publisher?.nonBlank ?? bookmark.domain
    }

    private func facts(_ kind: String, site: String?) -> String {
        // The address is only news beside a publisher's name.
        let domain = name(site) == bookmark.domain || site != nil ? nil : bookmark.domain
        return [kind, domain, date?.objectDate].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The tile, and beside it a name over a line of facts.
struct SourceHeading: View {
    let icon: CGImage?
    let symbol: String
    let name: String?
    let facts: String
    var tileColor: Color = .kk.paper
    @ScaledMetric(relativeTo: .headline) private var side = 36

    var body: some View {
        HStack(spacing: Metrics.space3) {
            SiteTile(icon: icon, symbol: symbol, side: side, tileColor: tileColor)
            VStack(alignment: .leading, spacing: 2) {
                if let name {
                    Text(name)
                        .font(.kk.headline)
                        .foregroundStyle(Color.kk.ink)
                        .help(name)
                }
                Text(facts)
                    .font(.kk.kicker)
                    .textCase(.uppercase)
                    .tracking(0.88)
                    .foregroundStyle(Color.kk.inkMuted)
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A site's icon on a small tile. The symbol keeps the icon's place, so nothing moves when one arrives.
private struct SiteTile: View {
    let icon: CGImage?
    let symbol: String
    let side: CGFloat
    let tileColor: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusSm)
        ZStack {
            // White in the dark theme too: many icons are black on nothing.
            shape.fill(icon == nil ? tileColor : .white)
            if let icon {
                // The smallest icons are 16 px, and only blur when stretched.
                let size = min(side * 2 / 3, CGFloat(max(icon.width, 16)))
                Image(decorative: icon, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            } else {
                Image(systemName: symbol)
                    .foregroundStyle(Color.kk.inkMuted)
            }
            shape.strokeBorder(Color.kk.hairline, lineWidth: 1)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}
