import Foundation
import Observation

/// What the library window shows: the sidebar's lists and tags, the first page of bookmarks for the
/// selected item, and the account total.
@Observable @MainActor
public final class Library {
    public enum Phase: Equatable {
        case idle, loading, loaded, failed(KarakeepError)
    }

    /// Choosing a different item drops the old rows at once; the caller then calls `load()`.
    public var selection: SidebarItem = .all {
        didSet {
            guard selection != oldValue else { return }
            generation += 1
            bookmarks = []
            nextCursor = nil
            selectedBookmarkID = nil
            hasPage = false
            phase = .idle
        }
    }
    public private(set) var lists: [ListNode] = []
    public private(set) var tags: [Tag] = []
    public private(set) var bookmarks: [Bookmark] = []
    public private(set) var total: Int?
    public private(set) var nextCursor: String?
    public var selectedBookmarkID: Bookmark.ID?
    public private(set) var phase: Phase = .idle

    public var hasMore: Bool { nextCursor != nil }

    public var selectedBookmark: Bookmark? {
        guard let selectedBookmarkID else { return nil }
        return bookmarks.first { $0.id == selectedBookmarkID }
    }

    /// The name of the selected item.
    public var title: String {
        switch selection {
        case .all: "All bookmarks"
        case .list(let id): listNames[id] ?? ""
        case .tag(let id): tags.first { $0.id == id }?.name ?? ""
        }
    }

    /// How many bookmarks the selected item holds, when that is known.
    public var count: Int? {
        switch selection {
        case .all: total
        case .tag(let id): tags.first { $0.id == id }?.numBookmarks
        // The server gives lists no count, so it is known only once every bookmark has arrived.
        case .list: hasPage && !hasMore ? bookmarks.count : nil
        }
    }

    /// What is known of the arXiv papers among the bookmarks.
    public let papers: Papers

    private let client: any KarakeepAPI
    private var listNames: [BookmarkList.ID: String] = [:]
    private var hasLists = false
    private var hasTags = false
    /// True once a page for the current selection has arrived.
    private var hasPage = false
    /// Bumped by every load and selection change; a load writes only while its own is current.
    private var generation = 0
    /// The last phase that was not `.loading`, restored when the newest load is cancelled.
    private var settledPhase = Phase.idle

    /// - Parameter arxiv: Without one, arXiv is never contacted and nothing is saved about papers.
    public init(client: any KarakeepAPI, arxiv: (any ArxivProviding)? = nil, record: PaperRecord = PaperRecord()) {
        self.client = client
        papers = Papers(client: client, arxiv: arxiv, record: record)
        papers.changed = { [weak self] in self?.replace($0) }
    }

    /// Puts a newer copy of a bookmark in the old one's place, if it is still listed.
    private func replace(_ bookmark: Bookmark) {
        guard let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }) else { return }
        bookmarks[index] = bookmark
    }

    /// Selects a tag the sidebar knows; any other id changes nothing.
    public func showTag(id: Tag.ID) {
        guard tags.contains(where: { $0.id == id }) else { return }
        selection = .tag(id)
    }

    public func assetData(id: String) async throws(KarakeepError) -> Data {
        try await client.assetData(id: id)
    }

    public func highlights(forBookmark id: Bookmark.ID) async throws(KarakeepError) -> [Highlight] {
        try await client.highlights(forBookmark: id)
    }

    public func pdfData(id: String) async throws(KarakeepError) -> Data {
        try await client.pdfData(id: id)
    }

    public func createHighlight(_ new: NewHighlight) async throws(KarakeepError) -> Highlight {
        try await client.createHighlight(new)
    }

    public func updateHighlight(id: Highlight.ID, _ change: HighlightChange) async throws(KarakeepError) -> Highlight {
        try await client.updateHighlight(id: id, change)
    }

    public func deleteHighlight(id: Highlight.ID) async throws(KarakeepError) {
        try await client.deleteHighlight(id: id)
    }

    /// Loads stats, lists, tags and the selection's first page together. Any failing fails the whole
    /// load, keeping earlier data. Lists and tags are fetched only until they have arrived once.
    public func load() async {
        // A load cancelled before it began must not supersede a live one.
        if Task.isCancelled { return }
        generation += 1
        let current = generation
        if phase != .loading { settledPhase = phase }
        phase = .loading
        let client = client
        let selection = selection
        let needsLists = !hasLists
        let needsTags = !hasTags

        async let statsResult = Result { () async throws(KarakeepError) -> UserStats in try await client.stats() }
        async let listsResult = Result { () async throws(KarakeepError) -> [BookmarkList]? in
            needsLists ? try await client.lists() : nil
        }
        async let tagsResult = Result { () async throws(KarakeepError) -> [Tag]? in
            needsTags ? try await client.tags() : nil
        }
        async let pageResult = Result { () async throws(KarakeepError) -> Page<Bookmark> in
            switch selection {
            case .all: try await client.bookmarks(cursor: nil, limit: 50, archived: false, favourited: nil)
            case .list(let id): try await client.bookmarks(inList: id, cursor: nil, limit: 50)
            case .tag(let id): try await client.bookmarks(withTag: id, cursor: nil, limit: 50)
            }
        }
        let results = await (statsResult, listsResult, tagsResult, pageResult)

        guard current == generation else { return }
        // A cancelled call surfaces as .unreachable; leave state as it was rather than report a failure.
        if Task.isCancelled { phase = settledPhase; return }
        do throws(KarakeepError) {
            let stats = try results.0.get()
            let newLists = try results.1.get()
            let newTags = try results.2.get()
            let page = try results.3.get()

            if let newLists {
                lists = ListNode.tree(newLists)
                listNames = Dictionary(newLists.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
                hasLists = true
            }
            if let newTags {
                tags = newTags.sorted(by: Self.precedes)
                hasTags = true
            }
            total = max(0, stats.numBookmarks - stats.numArchived)
            bookmarks = page.items
            nextCursor = page.nextCursor
            hasPage = true
            phase = .loaded
        } catch {
            phase = .failed(error)
        }
    }

    /// Most used first, then by name.
    private static func precedes(_ a: Tag, _ b: Tag) -> Bool {
        let (countA, countB) = (a.numBookmarks ?? 0, b.numBookmarks ?? 0)
        if countA != countB { return countA > countB }
        return switch a.name.localizedStandardCompare(b.name) {
        case .orderedAscending: true
        case .orderedDescending: false
        case .orderedSame: a.id < b.id
        }
    }
}
