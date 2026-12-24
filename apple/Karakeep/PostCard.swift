import KarakeepKit
import SwiftUI

/// A post from a social site: who, what they wrote, and their pictures. Until the site has answered, or if it won't, what
/// Karakeep saved stands in.
struct PostCard<SavedPicture: View>: View {
    let bookmark: Bookmark
    let link: LinkContent
    let post: PostLink
    let fill: LinkFill?
    /// Karakeep's own, for when the site gave nothing.
    @ViewBuilder let savedPicture: SavedPicture
    @ScaledMetric(relativeTo: .headline) private var photoSide = 40

    var body: some View {
        let details = fill?.details.post
        VStack(alignment: .leading, spacing: Metrics.space4) {
            author(details)
            if let text = details?.text?.nonBlank ?? link.description?.nonBlank ?? link.title?.nonBlank {
                Text(text.withLinks)
                    .font(.system(.title3, design: .serif))
                    .foregroundStyle(Color.kk.ink)
                    .tint(Color.kk.blueInk)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let pictures = fill?.postPictures, !pictures.isEmpty {
                VStack(alignment: .leading, spacing: Metrics.space2) {
                    ForEach(Array(pictures.enumerated()), id: \.offset) { PictureFrame(image: $0.element, maxHeight: 760) }
                }
            } else if details?.text == nil {
                savedPicture
            }
            LinkFacts(bookmark: bookmark, link: link)
        }
        .padding(Metrics.space4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { ObjectSurface(RoundedRectangle(cornerRadius: Metrics.radiusMd)) }
    }

    @ViewBuilder private func author(_ details: PostDetails?) -> some View {
        let handle = (details?.handle?.nonBlank ?? post.handle).map { "@\($0)" }
        let name = details?.author?.nonBlank ?? link.author?.nonBlank ?? handle ?? "Post on \(post.site.rawValue)"
        HStack(spacing: Metrics.space3) {
            Group {
                if let photo = fill?.avatar {
                    Image(decorative: photo, scale: 1).resizable().interpolation(.high).scaledToFill()
                } else {
                    // X gives the photo of few authors.
                    Color.kk.paperSunk.overlay {
                        Text(name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "@")
                            .font(.kk.title)
                            .foregroundStyle(Color.kk.inkMuted)
                    }
                }
            }
            .frame(width: photoSide, height: photoSide)
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(Color.kk.hairline, lineWidth: 1) }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.kk.headline)
                    .foregroundStyle(Color.kk.ink)
                    .help(name)
                if let handle, handle != name {
                    Text(handle)
                        .font(.kk.callout)
                        .foregroundStyle(Color.kk.inkMuted)
                        .help(handle)
                }
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

extension String {
    /// The same words, with web addresses in them to click. One the site cut short ("example.com/a-long…") leads nowhere.
    var withLinks: AttributedString {
        var words = AttributedString(self)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return words }
        for match in detector.matches(in: self, range: NSRange(startIndex..., in: self)) {
            guard let url = match.url, LinkPolicy.isWeb(url), let range = Range(match.range, in: self),
                  !self[range].hasSuffix("…"), !self[range.upperBound...].hasPrefix("…"),
                  let place = Range(range, in: words) else { continue }
            words[place].link = url
        }
        return words
    }
}
