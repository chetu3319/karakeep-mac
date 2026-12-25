import KarakeepKit
import SwiftUI

extension EnvironmentValues {
    /// Finds what Karakeep did not save for a link. Nil in tests and previews, so they contact no site.
    @Entry var linkDetails: (any LinkDetailsProviding)?
}

/// What was found for one bookmark's gaps, ready to draw. All of it arrives at once, so the column moves at most once.
final class LinkFill: Sendable {
    let bookmark: Bookmark
    let details: LinkDetails
    let picture: CGImage?
    let icon: CGImage?
    /// The photo of a post's author.
    let avatar: CGImage?
    let postPictures: [CGImage]

    /// Narrower pictures would blur across the column.
    private static let narrowestPicture = 320

    private init(bookmark: Bookmark, details: LinkDetails, picture: CGImage?, icon: CGImage?, avatar: CGImage?,
                 postPictures: [CGImage]) {
        self.bookmark = bookmark
        self.details = details
        self.picture = picture
        self.icon = icon
        self.avatar = avatar
        self.postPictures = postPictures
    }

    /// Nil when nothing in `details` can be shown.
    static func make(_ details: LinkDetails, for bookmark: Bookmark) async -> LinkFill? {
        var picture: CGImage?
        var icon: CGImage?
        if let data = details.picture { picture = await ImageCache.decode(data) }
        if let data = details.icon { icon = await ImageCache.decode(data) }
        if let found = picture, found.width < narrowestPicture { picture = nil }
        // Their bytes are not kept beside the drawn pictures.
        var post = details.post
        post?.avatar = nil
        post?.pictures = []
        var avatar: CGImage?
        if let data = details.post?.avatar { avatar = await ImageCache.decode(data) }
        var postPictures: [CGImage] = []
        for data in details.post?.pictures ?? [] {
            if let picture = await ImageCache.decode(data) { postPictures.append(picture) }
        }
        let words = LinkDetails(title: details.title, author: details.author, post: post)
        guard words != LinkDetails() || picture != nil || icon != nil else { return nil }
        return LinkFill(bookmark: bookmark, details: words, picture: picture, icon: icon, avatar: avatar, postPictures: postPictures)
    }
}

/// Fills already shown, so coming back to a bookmark draws it whole at once.
@MainActor
final class LinkFills {
    private let cache: NSCache<NSString, LinkFill> = {
        let cache = NSCache<NSString, LinkFill>()
        cache.countLimit = 24
        return cache
    }()

    /// A bookmark that has changed since, perhaps by gaining a title, starts again.
    subscript(bookmark: Bookmark) -> LinkFill? {
        guard let fill = cache.object(forKey: bookmark.id as NSString), fill.bookmark == bookmark else { return nil }
        return fill
    }

    func keep(_ fill: LinkFill) { cache.setObject(fill, forKey: fill.bookmark.id as NSString) }
}

extension View {
    /// Looks for `bookmark`'s gaps while the view is on screen; leaving stops the search.
    func fillsGaps(of bookmark: Bookmark, into fill: Binding<LinkFill?>, remembering fills: LinkFills) -> some View {
        modifier(GapFiller(bookmark: bookmark, fill: fill, fills: fills))
    }
}

private struct GapFiller: ViewModifier {
    let bookmark: Bookmark
    @Binding var fill: LinkFill?
    let fills: LinkFills
    @Environment(\.linkDetails) private var linkDetails

    func body(content: Content) -> some View {
        content.task(id: bookmark) {
            if let known = fills[bookmark] { return fill = known }
            guard let details = await linkDetails?.details(for: bookmark),
                  let found = await LinkFill.make(details, for: bookmark), !Task.isCancelled else { return }
            fills.keep(found)
            fill = found
        }
    }
}

#Preview("Detail, gaps filled") {
    Loaded { library in
        DetailView(library: library)
            .onChange(of: library.phase) { library.selectedBookmarkID = PreviewBookmarks.link.id }
    }
    .environment(\.linkDetails, PreviewDetails())
    .frame(width: 640, height: 800)
}

struct PreviewDetails: LinkDetailsProviding {
    var title: String?

    func details(for bookmark: Bookmark) async -> LinkDetails? {
        let picture = try? await PreviewAPI(result: .success(User(id: "u", name: "T"))).assetData(id: "picture")
        return LinkDetails(title: title, picture: picture, icon: picture)
    }
}
