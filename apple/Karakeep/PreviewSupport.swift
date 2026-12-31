import ImageIO
import KarakeepKit
import os
import SwiftUI
import UniformTypeIdentifiers

/// Network-free sessions for previews.
struct PreviewAPI: KarakeepAPI {
    var result: Result<User, KarakeepError>
    var bookmarks: [Bookmark] = PreviewBookmarks.all
    private let saved = OSAllocatedUnfairLock(initialState: [Bookmark]())
    private let changedHighlights = OSAllocatedUnfairLock(initialState: [String: Highlight]())
    private var highlights: [Highlight] {
        let changed = changedHighlights.withLock { $0 }
        return PreviewBookmarks.highlights.map { changed[$0.id] ?? $0 }
    }
    private var allBookmarks: [Bookmark] {
        let saved = saved.withLock { $0 }
        return saved.filter { new in !bookmarks.contains { $0.id == new.id } }
            + bookmarks.map { old in saved.first { $0.id == old.id } ?? old }
    }
    var libraryError: KarakeepError?
    /// Fails every page but the first.
    var moreError: KarakeepError?
    /// How long the calls made at launch take.
    var delay = Duration.zero

    /// Any id starting "picture" is a drawn picture, and "page" is the first page of the PDF; there are no others.
    func assetData(id: String) async throws(KarakeepError) -> Data {
        if id == "page", let data = Self.page { return data }
        guard id.hasPrefix("picture"), let data = Self.picture else { throw .server(status: 404) }
        return data
    }

    private static let page: Data? = {
        guard let provider = CGDataProvider(data: PreviewPDF.data(PreviewPDF.pages) as CFData),
              let page = CGPDFDocument(provider)?.page(at: 1),
              let context = CGContext(data: nil, width: 480, height: 640, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 480, height: 640))
        context.drawPDFPage(page)
        return png(context.makeImage())
    }()

    private static func png(_ image: CGImage?) -> Data? {
        let data = NSMutableData()
        guard let image, let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// A 2000 x 1000 PNG of hills and a sun.
    private static let picture: Data? = {
        let (width, height) = (2000, 1000)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        func fill(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) {
            context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
        }
        fill(0.78, 0.86, 0.90)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        fill(0.95, 0.72, 0.30)
        context.fillEllipse(in: CGRect(x: 1400, y: 560, width: 260, height: 260))
        fill(0.45, 0.62, 0.48)
        context.fillEllipse(in: CGRect(x: -400, y: -500, width: 1800, height: 1000))
        fill(0.30, 0.47, 0.38)
        context.fillEllipse(in: CGRect(x: 700, y: -650, width: 1900, height: 1100))
        return png(context.makeImage())
    }()

    func highlights(forBookmark id: String) async throws(KarakeepError) -> [Highlight] {
        if let libraryError { throw libraryError }
        return highlights.filter { $0.bookmarkId == id }
    }

    func highlights(cursor: String?, limit: Int) async throws(KarakeepError) -> Page<QuotedHighlight> {
        if let libraryError { throw libraryError }
        return Page(items: PreviewBookmarks.quoted, nextCursor: nil)
    }

    func bookmark(id: String) async throws(KarakeepError) -> Bookmark {
        if let libraryError { throw libraryError }
        guard let bookmark = allBookmarks.first(where: { $0.id == id }) else { throw .server(status: 404) }
        return bookmark
    }

    func pdfData(id: String) async throws(KarakeepError) -> Data {
        guard id == "a1" else { throw .server(status: 404) }
        return PreviewPDF.sample
    }

    // Highlight writes succeed and are forgotten.
    func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight {
        if let libraryError { throw libraryError }
        return Highlight(id: UUID().uuidString, bookmarkId: new.bookmarkId, startOffset: new.startOffset,
                         endOffset: new.endOffset, color: new.color, text: new.text, note: new.note,
                         prefix: new.prefix, suffix: new.suffix)
    }

    func updateHighlight(id: String, _ change: HighlightChange) async throws(KarakeepError) -> Highlight {
        if let libraryError { throw libraryError }
        guard let old = highlights.first(where: { $0.id == id }) else {
            return Highlight(id: id, bookmarkId: "", startOffset: 0, endOffset: 0,
                             color: change.color ?? .yellow, note: change.note ?? nil)
        }
        let new = Highlight(id: id, bookmarkId: old.bookmarkId, startOffset: old.startOffset, endOffset: old.endOffset,
                            color: change.color ?? old.color, text: old.text, note: change.note ?? old.note)
        changedHighlights.withLock { $0[id] = new }
        return new
    }

    func deleteHighlight(id: String) async throws(KarakeepError) {
        if let libraryError { throw libraryError }
    }

    func addLink(_ url: URL) async throws(KarakeepError) -> AddedBookmark {
        if let libraryError { throw libraryError }
        if let old = allBookmarks.first(where: { $0.webURL == url }) {
            return AddedBookmark(bookmark: old, alreadyExisted: true)
        }
        let new = Bookmark(id: UUID().uuidString, createdAt: .now, content: .link(LinkContent(url: url)))
        saved.withLock { $0.insert(new, at: 0) }
        return AddedBookmark(bookmark: new, alreadyExisted: false)
    }

    func savedBookmark(at url: URL) async throws(KarakeepError) -> Bookmark.ID? {
        if let libraryError { throw libraryError }
        return allBookmarks.first { $0.webURL == url }?.id
    }

    func addNote(text: String, title: String?) async throws(KarakeepError) -> Bookmark {
        if let libraryError { throw libraryError }
        let note = Bookmark(id: UUID().uuidString, createdAt: .now, title: title, content: .text(TextContent(text: text)))
        saved.withLock { $0.insert(note, at: 0) }
        return note
    }

    func updateBookmark(id: String, _ change: BookmarkChange) async throws(KarakeepError) {
        if let libraryError { throw libraryError }
        guard var bookmark = allBookmarks.first(where: { $0.id == id }) else { throw .server(status: 404) }
        bookmark.title = change.title ?? bookmark.title
        if let text = change.text { bookmark.content = .text(TextContent(text: text)) }
        bookmark.note = change.note ?? bookmark.note
        saved.withLock { [bookmark] in
            if let place = $0.firstIndex(where: { $0.id == id }) { $0[place] = bookmark } else { $0.append(bookmark) }
        }
    }

    func addBookmark(id: String, toList listID: String) async throws(KarakeepError) {
        if let libraryError { throw libraryError }
    }

    func removeBookmark(id: String, fromList listID: String) async throws(KarakeepError) {
        if let libraryError { throw libraryError }
    }

    /// Two for the one with everything.
    func lists(ofBookmark id: String) async throws(KarakeepError) -> [BookmarkList] {
        if let libraryError { throw libraryError }
        return id == PreviewBookmarks.everything.id ? [PreviewSidebar.lists[1], PreviewSidebar.lists[3]] : []
    }

    func addTag(_ tag: TagChoice, toBookmark id: String) async throws(KarakeepError) -> String? {
        if let libraryError { throw libraryError }
        return switch tag {
        case .id(let id): id
        case .name(let name): "t-\(name)"
        }
    }

    func removeTag(_ tag: TagChoice, fromBookmark id: String) async throws(KarakeepError) {
        if let libraryError { throw libraryError }
    }

    func deleteBookmark(id: String) async throws(KarakeepError) {
        if let libraryError { throw libraryError }
        saved.withLock { $0.removeAll { $0.id == id } }
    }

    func me() async throws(KarakeepError) -> User {
        try? await Task.sleep(for: delay)
        switch result {
        case .success(let user): return user
        case .failure(let error): throw error
        }
    }

    func stats() async throws(KarakeepError) -> UserStats {
        try? await Task.sleep(for: delay)
        if let libraryError { throw libraryError }
        return UserStats(numBookmarks: allBookmarks.count, numFavorites: allBookmarks.count(where: \.favourited),
                         numArchived: allBookmarks.count(where: \.archived),
                         numTags: PreviewSidebar.tags.count, numLists: PreviewSidebar.lists.count, numHighlights: PreviewBookmarks.highlights.count)
    }

    func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark> {
        try? await Task.sleep(for: delay)
        if let libraryError { throw libraryError }
        var some = self
        some.bookmarks = bookmarks.filter { $0.archived == archived ?? $0.archived && $0.favourited == favourited ?? $0.favourited }
        return try await some.page(after: cursor, limit: limit)
    }

    /// Looks in titles only.
    func search(query: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        if let libraryError { throw libraryError }
        let found = allBookmarks.filter { $0.displayTitle.localizedStandardContains(query) }
        return try await page(after: cursor, limit: limit, rows: found)
    }

    /// The cursor is the place to go on from. Later pages take a moment, as a server's would.
    private func page(after cursor: String?, limit: Int, rows: [Bookmark]? = nil) async throws(KarakeepError) -> Page<Bookmark> {
        let bookmarks = rows ?? allBookmarks
        let start = cursor.flatMap { Int($0) } ?? 0
        if start > 0 {
            try? await Task.sleep(for: .milliseconds(400))
            if let moreError { throw moreError }
        }
        let end = min(start + limit, bookmarks.count)
        return Page(items: Array(bookmarks[min(start, end)..<end]), nextCursor: end < bookmarks.count ? String(end) : nil)
    }

    func lists() async throws(KarakeepError) -> [BookmarkList] {
        try? await Task.sleep(for: delay)
        if let libraryError { throw libraryError }
        return PreviewSidebar.lists
    }

    func tags() async throws(KarakeepError) -> [Tag] {
        try? await Task.sleep(for: delay)
        if let libraryError { throw libraryError }
        return PreviewSidebar.tags
    }

    func bookmarks(inList id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        if let libraryError { throw libraryError }
        return try await page(after: cursor, limit: limit)
    }

    func bookmarks(withTag id: String, cursor: String?, limit: Int) async throws(KarakeepError) -> Page<Bookmark> {
        if let libraryError { throw libraryError }
        return try await page(after: cursor, limit: limit)
    }
}

/// Invented bookmarks: one of each kind, one with everything and one with very long text.
enum PreviewBookmarks {
    private static let saved = Date(timeIntervalSince1970: 1_794_900_000)
    private static let published = Date(timeIntervalSince1970: 1_793_500_000)
    private static func url(_ string: String) -> URL { URL(string: string)! }

    static let link = Bookmark(
        id: "b1", createdAt: saved, title: "Notes on a quieter interface",
        content: .link(LinkContent(
            url: url("https://www.example.com/essays/quiet?ref=1"),
            description: "A short collection of habits for screens that stay out of the way until you need them.",
            publisher: "The Quiet Review")))
    static let note = Bookmark(
        id: "b2", createdAt: saved,
        content: .text(TextContent(text: "Ask about the reading list export\nand the shelf order")))
    static let pdf = Bookmark(
        id: "b3", createdAt: saved,
        content: .asset(AssetContent(assetType: "pdf", assetId: "a1", fileName: "field-guide-to-paper.pdf")),
        assets: [AssetRef(id: "page", assetType: "assetScreenshot")])
    static let article = Bookmark(
        id: "b4", createdAt: saved, title: "The small press that prints one book a year", favourited: true,
        content: .link(LinkContent(
            url: url("https://news.example.org/craft/one-book-a-year"),
            description: "In a shed behind a bakery, two printers set every page by hand and refuse to hurry.",
            imageAssetId: "picture-article", author: "Ines Marlowe", publisher: "The Harbour Gazette",
            datePublished: published)))
    static let image = Bookmark(
        id: "b5", createdAt: saved, title: "Shelf sketch",
        content: .asset(AssetContent(assetType: "image", assetId: "a2", fileName: "shelf-sketch.png")))
    static let file = Bookmark(
        id: "b6", createdAt: saved,
        content: .asset(AssetContent(assetType: "epub", assetId: "a3", fileName: "letters-on-type.epub")))
    static let everything = Bookmark(
        id: "b7", createdAt: saved, title: "Ten ways to fold a map, and why the eleventh matters",
        note: "Try the third fold on the walking map.\n\nThe creases in the photo are wrong for thin paper.",
        summary: "A folding guide that compares ten map folds by how fast they open, how well they survive rain "
            + "and whether you can read one panel without opening the rest.",
        tags: [TagRef(id: "t2", name: "paper"), TagRef(id: "t1", name: "design"),
               TagRef(id: "t4", name: "gardening"), TagRef(id: "t9", name: "maps")],
        content: .link(LinkContent(
            url: url("https://www.example.net/folding/maps"), description: "Folds, ranked.",
            imageAssetId: "picture-everything", author: "Rowan Teague", publisher: "Field Notes Quarterly",
            datePublished: published)))
    static let long = Bookmark(
        id: "b8", createdAt: saved,
        title: String(repeating: "An exceedingly patient account of how one library catalogued its pamphlets ", count: 3),
        note: String(repeating: "Come back to the part about drawer labels and the order they were filed in. ", count: 8)
            + "\n" + String(repeating: "x", count: 120),
        tags: [TagRef(id: "t8", name: String(repeating: "unbroken-tag-name-", count: 8))],
        content: .link(LinkContent(
            url: url("https://archive.example.edu/collections/" + String(repeating: "pamphlets-", count: 20)),
            publisher: "The Very Long Named Society for the Preservation of Printed Ephemera and Related Matters")))
    static let video = Bookmark(
        id: "b9", createdAt: saved, title: "Folding a map in one hand",
        content: .link(LinkContent(
            url: url("https://www.youtube.com/watch?v=preview0000"), description: "The third fold, slowly, then in the wind.",
            imageAssetId: "picture-video", author: "Field Notes Quarterly", datePublished: published)))
    static let post = Bookmark(
        id: "b10", createdAt: saved,
        content: .link(LinkContent(
            url: url("https://bsky.app/profile/rowan.example.org/post/3kpreview22"), title: "Rowan Teague (@rowan.example.org)",
            description: "The eleventh fold is the one your glovebox invented. Notes at https://example.org/folds and in the "
                + "back of every road atlas.",
            imageAssetId: "picture-post", datePublished: published)))
    static let highlights = [
        Highlight(id: "h1", bookmarkId: "b1", startOffset: 0, endOffset: 0,
                  text: "A short collection of habits for screens"),
        Highlight(id: "h2", bookmarkId: "b3", startOffset: 0, endOffset: 0, color: .green,
                  text: "Grain runs the way the fibres settled", note: "Check this on the walking map."),
        Highlight(id: "h3", bookmarkId: "b3", startOffset: 0, endOffset: 0, color: .blue,
                  text: "A sentence from an earlier edition of this guide.", note: "Where did this go?"),
        Highlight(id: "h4", bookmarkId: "b4", startOffset: 0, endOffset: 0, color: .red,
                  text: "What is worth keeping is often near the end."),
        Highlight(id: "h5", bookmarkId: "b3", startOffset: 0, endOffset: 0,
                  text: "a poster ripples on a wet day"),
    ]
    /// The same, as the list of all highlights has them.
    static let quoted = highlights.enumerated().map { number, highlight in
        let bookmark = all.first { $0.id == highlight.bookmarkId }
        return QuotedHighlight(
            highlight: Highlight(id: highlight.id, bookmarkId: highlight.bookmarkId, startOffset: highlight.startOffset,
                                 endOffset: highlight.endOffset, color: highlight.color, text: highlight.text, note: highlight.note,
                                 createdAt: saved.addingTimeInterval(-86_400 * Double(number))),
            bookmarkTitle: bookmark?.displayTitle, bookmarkURL: bookmark?.webURL)
    }
    /// The invented ones and as many links after them as it takes, two in three with a picture.
    static func many(_ count: Int) -> [Bookmark] {
        all + (all.count..<max(count, all.count)).map { number in
            Bookmark(id: "m\(number)", createdAt: saved, title: "Pamphlet \(number + 1), from the back of the drawer",
                     content: .link(LinkContent(url: url("https://archive.example.edu/pamphlets/\(number + 1)"),
                                                imageAssetId: number.isMultiple(of: 3) ? nil : "picture-\(number)")))
        }
    }
    static let all = [link, note, pdf, article, image, file, everything, long, video, post]
}

/// The papers of the sample PDF's citations: one that is among the bookmarks, one that isn't. The third isn't found.
enum PreviewCitations {
    static let saved = CitedPaper(
        title: "Ten ways to fold a map, and why the eleventh matters", authors: ["Rowan Teague"], year: 2026,
        summary: .abstract("This is a sample summary of an invented paper. It compares ten map folds."),
        address: URL(string: "https://www.example.net/folding/maps")!, semanticScholar: nil)
    static let new = CitedPaper(
        title: "The grain of handmade sheets", authors: ["Ines Marlowe", "Tomas Reed", "Ada Quill", "Bo Lind"], year: 2019,
        summary: .semanticScholar("This is a sample summary of an invented paper. The way a sheet is shaken sets its grain."),
        address: URL(string: "https://www.example.org/papers/grain")!, semanticScholar: URL(string: "https://www.semanticscholar.org"))
    static let papers = [saved, new]
}

/// A small PDF with real text, drawn here.
enum PreviewPDF {
    static let pages = [
        "A field guide to paper\n\nPaper is made of fibres that lie in a mat. Grain runs the way the fibres settled as the "
            + "sheet was formed, and a fold along the grain is clean where a fold across it cracks. Tear a strip each way: "
            + "the straight tear shows the grain.\n\nWeight is given in grams per square metre. Office paper is near "
            + "80 gsm; a postcard is three or four times that.",
        "Keeping paper\n\nStore sheets flat, out of the sun and away from damp walls. Paper takes up water from the air "
            + "and grows across the grain more than along it, which is why a poster ripples on a wet day.\n\nMaps are folded "
            + "along the grain first [1]. How a sheet was made shows in its grain for good [2], and old papermakers knew it by "
            + "ear [3].",
        "References\n\n[1] Rowan Teague. \(PreviewCitations.saved.title). Field Notes Quarterly, 2026.\n"
            + "[2] Ines Marlowe, Tomas Reed, Ada Quill and Bo Lind. \(PreviewCitations.new.title). Sample Press, 2019.\n"
            + "[3] Cy Harrow. What paper sounds like, an invented reference that nobody has online. 1987.",
    ]

    /// With titles over its parts, and an outline.
    static var sample: Data {
        data(pages.map { $0.replacing("\nWeight is", with: "\nWeight\n\nWeight is").replacing("\nMaps are", with: "\nMaps\n\nMaps are") },
             outline: outline)
    }

    /// Each entry leads to its page. Core Graphics can't say where on it, so the app finds the title there.
    private static let outline: [Entry] = [
        Entry(title: "A field guide to paper", page: 0, parts: [Entry(title: "Weight", page: 0)]),
        Entry(title: "Keeping paper", page: 1, parts: [Entry(title: "Maps", page: 1)]),
        Entry(title: "References", page: 2),
    ]

    struct Entry: Sendable {
        let title: String
        let page: Int
        var parts: [Entry] = []
    }

    static func data(_ pages: [String], outline: [Entry] = []) -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 480, height: 640)
        guard let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        let font = CTFontCreateWithName("Times New Roman" as CFString, 17, nil)
        for page in pages {
            context.beginPDFPage(nil)
            let text = NSAttributedString(string: page, attributes: [.init(kCTFontAttributeName as String): font])
            let setter = CTFramesetterCreateWithAttributedString(text)
            let path = CGPath(rect: box.insetBy(dx: 48, dy: 56), transform: nil)
            let frame = CTFramesetterCreateFrame(setter, CFRange(), path, nil)
            CTFrameDraw(frame, context)
            cite(page, frame, in: context, isList: page.hasPrefix("References"))
            context.endPDFPage()
        }
        func outlined(_ entry: Entry) -> [CFString: Any] {
            [kCGPDFOutlineTitle: entry.title, kCGPDFOutlineDestination: entry.page + 1, kCGPDFOutlineChildren: entry.parts.map(outlined)]
        }
        if !outline.isEmpty { CGPDFContextSetOutline(context, [kCGPDFOutlineChildren: outline.map(outlined)] as CFDictionary) }
        context.closePDF()
        return data as Data
    }

    /// Makes a link of each "[1]", or the place it leads to in the list.
    private static func cite(_ page: String, _ frame: CTFrame, in context: CGContext, isList: Bool) {
        let lines = CTFrameGetLines(frame) as! [CTLine]
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(), &origins)
        for match in page.matches(of: /\[\d\]/) {
            let range = NSRange(match.range, in: page)
            guard let index = lines.firstIndex(where: { NSRange(location: CTLineGetStringRange($0).location, length: CTLineGetStringRange($0).length).contains(range.location) })
            else { continue }
            // The frame's origins are within its path.
            let (left, base) = (48 + origins[index].x, 56 + origins[index].y)
            let name = String(match.output) as CFString
            if isList {
                context.addDestination(name, at: CGPoint(x: left, y: base + 17))
            } else {
                let from = CTLineGetOffsetForStringIndex(lines[index], range.location, nil)
                let to = CTLineGetOffsetForStringIndex(lines[index], range.upperBound, nil)
                context.setDestination(name, for: CGRect(x: left + from, y: base - 4, width: to - from, height: 17))
            }
        }
    }
}

/// Invented lists (nested, one without an emoji) and tags.
enum PreviewSidebar {
    static let lists = [
        BookmarkList(id: "l1", name: "Reading", icon: "📚"),
        BookmarkList(id: "l2", name: "Typography", icon: "🔤", parentId: "l1"),
        BookmarkList(id: "l3", name: "Letterpress and other slow ways to print", icon: "🗄️", parentId: "l2"),
        BookmarkList(id: "l4", name: "Workshop", icon: "book"),
    ]
    static let tags = [
        Tag(id: "t1", name: "design", numBookmarks: 24),
        Tag(id: "t2", name: "paper", numBookmarks: 11),
        Tag(id: "t3", name: "tools", numBookmarks: 11),
        Tag(id: "t4", name: "gardening", numBookmarks: 2),
    ]
}

@MainActor
enum PreviewSession {
    static let user = User(id: "od9g41x", name: "Chaitanya Shah", email: "chait@example.com")
    static let address = "https://karakeep.example.ts.net"

    static func make(signedIn: Bool = false, error: KarakeepError? = nil, bookmarks: [Bookmark] = PreviewBookmarks.all,
                     delay: Duration = .zero) -> Session {
        let defaults = UserDefaults(suiteName: "karakeep.preview")!
        defaults.removePersistentDomain(forName: "karakeep.preview")
        let store = InMemoryCredentialStore()
        let result: Result<User, KarakeepError> = error.map { .failure($0) } ?? .success(user)
        if signedIn || error != nil, let parsed = try? ServerAddress.parse(address) {
            try? store.save(key: "preview", for: parsed)
            defaults.set(parsed.string, forKey: "serverAddress")
            if signedIn { defaults.set(["id": user.id, "name": user.displayName], forKey: "savedUser") }
        }
        return Session(store: store, defaults: defaults, makeClient: { _, _ in PreviewAPI(result: result, bookmarks: bookmarks, delay: delay) },
                       issueKey: { _, _, _ throws(KarakeepError) in IssuedKey(id: "preview", key: "preview") })
    }
}

extension PreviewSession {
    /// A signed-in session whose library calls fail with `error`, or succeed with the invented bookmarks.
    static func makeLibrary(error: KarakeepError? = nil, bookmarks: [Bookmark] = PreviewBookmarks.all) -> Library {
        Library(client: PreviewAPI(result: .success(user), bookmarks: bookmarks, libraryError: error))
    }
}

/// Builds a preview library and loads it from the stub.
struct Loaded<Content: View>: View {
    @State private var library: Library
    private let content: (Library) -> Content

    init(error: KarakeepError? = nil, @ViewBuilder content: @escaping (Library) -> Content) {
        _library = State(initialValue: PreviewSession.makeLibrary(error: error))
        self.content = content
    }

    var body: some View {
        content(library).task { await library.load() }
    }
}
