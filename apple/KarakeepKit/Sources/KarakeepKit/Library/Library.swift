import Foundation
import Observation

/// Why adding a bookmark did not finish.
public enum AddFailure: Error, Sendable, Equatable {
    /// Nothing was saved.
    case link(KarakeepError)
    case note(KarakeepError)
    case emptyNote
    case invalidDraft(String)
    /// Keep the server's ID so a retry only finishes the outstanding work.
    case details(AddedBookmark, BookmarkChange, KarakeepError)
    case list(AddedBookmark, KarakeepError)

    public var saved: AddedBookmark? {
        switch self {
        case .details(let result, _, _), .list(let result, _): result
        default: nil
        }
    }

    public var message: String {
        switch self {
        case .link(let error): error == .unauthorized ? "This API key isn't allowed to add links." : error.message
        case .note(let error): error == .unauthorized ? "This API key isn't allowed to add notes." : error.message
        case .emptyNote: "Write something in the note before saving."
        case .invalidDraft(let message): message
        case .details(_, _, let error): "The link was saved, but its details couldn't be updated. \(error.message)"
        case .list(let result, let error):
            "The \(result.bookmark.kind == .note ? "note" : "link") was saved, but couldn't be put in the list. \(error.message)"
        }
    }
}

/// A bookmark that could not be deleted, and is listed again.
public struct DeleteFailure: Sendable, Equatable {
    public let title: String
    public let error: KarakeepError

    public var message: String {
        error == .unauthorized ? "This API key isn't allowed to delete bookmarks." : error.message
    }
}

/// What the library window shows: the sidebar's lists and tags, the selected item's bookmarks as far as
/// they have been asked for, and the account total.
@Observable @MainActor
public final class Library {
    public enum Phase: Equatable {
        case idle, loading, loaded, failed(KarakeepError)
    }

    /// How the next page is getting on.
    public enum More: Equatable {
        case idle, loading, failed(KarakeepError)
    }

    /// Choosing a different item drops the old rows at once; the caller then calls `load()`.
    public var selection: SidebarItem = .all {
        didSet {
            guard selection != oldValue else { return }
            selectedBookmarkID = nil
            empty()
        }
    }
    /// What is searched for in the whole library, in place of the selection. Empty when nothing is.
    public private(set) var query = ""
    /// The search whose results are listed. It follows `query` once they have arrived.
    public private(set) var listedQuery = ""
    public private(set) var lists: [ListNode] = []
    public private(set) var tags: [Tag] = []
    public var bookmarks: [Bookmark] { deleted.isEmpty ? listed : listed.filter { !deleted.contains($0.id) } }
    /// As the server gave them, with any that are being deleted.
    private var listed: [Bookmark] = []
    /// Being deleted, or gone. An id is never used again, so these are kept.
    private var deleted: Set<Bookmark.ID> = []
    /// Set when a delete fails; whoever shows it sets it back to nil.
    public var deleteFailure: DeleteFailure?
    public private(set) var total: Int?
    public private(set) var nextCursor: String?
    public var selectedBookmarkID: Bookmark.ID? {
        didSet {
            if selectedBookmarkID != alreadySaved { alreadySaved = nil }
            if selectedBookmarkID != reading?.id { reading = nil }
        }
    }
    /// The chosen bookmark, when it was further down than the page a reload brought.
    private var reading: Bookmark?
    /// The bookmark added last.
    public private(set) var added: Bookmark?
    /// Set for a few seconds when the link just added was in the library already.
    public private(set) var alreadySaved: Bookmark.ID?
    public private(set) var phase: Phase = .idle
    public private(set) var more: More = .idle

    public var hasMore: Bool { nextCursor != nil }

    public var selectedBookmark: Bookmark? {
        guard let selectedBookmarkID else { return nil }
        // One just added may not have arrived with its list yet, or be far down it.
        return bookmarks.first { $0.id == selectedBookmarkID }
            ?? [added, reading].compactMap(\.self).first { $0.id == selectedBookmarkID }
    }

    /// The lists a bookmark can be put in, in the sidebar's order. Karakeep fills the smart ones itself.
    public var manualLists: [(list: BookmarkList, depth: Int)] {
        func walk(_ nodes: [ListNode], depth: Int) -> [(list: BookmarkList, depth: Int)] {
            nodes.flatMap { node in
                (node.list.type == "manual" ? [(node.list, depth)] : []) + walk(node.children, depth: depth + 1)
            }
        }
        return walk(lists, depth: 0)
    }

    /// The name of what is listed.
    public var title: String {
        guard listedQuery.isEmpty else { return "Results" }
        return switch selection {
        case .all: "All bookmarks"
        case .list(let id): listNames[id] ?? ""
        case .tag(let id): tags.first { $0.id == id }?.name ?? ""
        }
    }

    /// How many bookmarks that is, when it is known.
    public var count: Int? {
        // The server doesn't say how many it found, so it is known only once they have all arrived.
        guard listedQuery.isEmpty else { return hasMore ? nil : bookmarks.count }
        return switch selection {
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
    /// True once a page for the current selection or search has arrived.
    private var hasPage = false
    /// The selection's own rows, to go back to when the search ends.
    private var beforeSearch: (listed: [Bookmark], nextCursor: String?)?
    /// Bumped by every load and selection change; a load writes only while its own is current.
    private var generation = 0
    /// The last phase that was not `.loading`, restored when the newest load is cancelled.
    private var settledPhase = Phase.idle
    /// When to ask again for a link Karakeep has yet to read.
    private let followUpDelays: [Duration]
    private let noticeDuration: Duration
    @ObservationIgnored private var followUps: [Bookmark.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?

    /// - Parameter arxiv: Without one, arXiv is never contacted and nothing is saved about papers.
    public init(client: any KarakeepAPI, arxiv: (any ArxivProviding)? = nil, record: PaperRecord = PaperRecord(),
                followUpDelays: [Duration] = [1, 2, 3, 5, 8, 13, 20, 30, 40].map { .seconds($0) },
                noticeDuration: Duration = .seconds(6)) {
        self.client = client
        self.followUpDelays = followUpDelays
        self.noticeDuration = noticeDuration
        papers = Papers(client: client, arxiv: arxiv, record: record)
        papers.changed = { [weak self] in self?.replace($0) }
    }

    /// Puts a newer copy of a bookmark in the old one's place, if it is still listed.
    private func replace(_ bookmark: Bookmark) {
        if added?.id == bookmark.id { added = bookmark }
        if reading?.id == bookmark.id { reading = bookmark }
        guard let index = listed.firstIndex(where: { $0.id == bookmark.id }) else { return }
        listed[index] = bookmark
    }

    /// Drops the rows and any search at once; the caller then loads.
    private func empty() {
        generation += 1
        query = ""
        listedQuery = ""
        beforeSearch = nil
        listed = []
        nextCursor = nil
        more = .idle
        hasPage = false
        phase = .idle
    }

    /// Puts other rows in place of the ones there are. The chosen bookmark stays open, listed or not.
    private func list(_ rows: [Bookmark], nextCursor cursor: String?) {
        let chosen = selectedBookmark
        listed = rows
        nextCursor = cursor
        if let chosen, !rows.contains(where: { $0.id == chosen.id }) { reading = chosen }
    }

    // MARK: Searching

    /// Lists what the whole library has for `text`; an empty one goes back to the selection. The rows there
    /// are stay until the new ones arrive.
    public func search(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != query || text != listedQuery else { return }
        query = text
        if text.isEmpty, let before = beforeSearch {
            beforeSearch = nil
            listedQuery = ""
            list(before.listed, nextCursor: before.nextCursor)
            await load(keepsRest: true)
        } else {
            await load(keepsRest: false)
        }
    }

    // MARK: Adding

    /// Save the interpretation shown in the editor, keeping the original text for standalone notes.
    public func add(_ draft: BookmarkDraft, to list: BookmarkList.ID? = nil) async throws(AddFailure) {
        if let message = draft.lengthWarning { throw .invalidDraft(message) }
        switch draft.content {
        case .note, .multipleLinks:
            try await addNote(text: draft.text, title: draft.title, to: list)
        case .link(let url, let note):
            try await addLink(url, title: Bookmark.clean(draft.title), note: note, to: list)
        }
    }

    public func add(_ url: URL, to list: BookmarkList.ID? = nil) async throws(AddFailure) {
        try await addLink(url, title: nil, note: nil, to: list)
    }

    private func addLink(_ url: URL, title: String?, note: String?, to list: BookmarkList.ID?) async throws(AddFailure) {
        // Karakeep can replace a previous note on a repeated POST. Get the existing text before writing.
        let result: AddedBookmark
        do throws(KarakeepError) {
            result = try await client.addLink(url)
        } catch {
            throw .link(error)
        }
        let old = result.bookmark.note
        var change = BookmarkChange(title: title == result.bookmark.title ? nil : title)
        if let note, Bookmark.clean(old) != note, old?.hasSuffix("\n\n" + note) != true {
            change.note = old.flatMap { Bookmark.clean($0) == nil ? nil : $0 + "\n\n" + note } ?? note
            if let combined = change.note, combined.utf16.count > 50_000 {
                throw .invalidDraft("This link's existing note has room for \(max(0, 50_000 - (old?.utf16.count ?? 0) - 2)) more characters.")
            }
        }
        try await finishAdding(result, change: change, to: list)
    }

    /// Saves the text as written, with the first line used for display when there is no title.
    public func addNote(text: String, title: String? = nil, to list: BookmarkList.ID? = nil) async throws(AddFailure) {
        guard Bookmark.clean(text) != nil else { throw .emptyNote }
        let note: Bookmark
        do throws(KarakeepError) {
            note = try await client.addNote(text: text, title: Bookmark.clean(title))
        } catch {
            throw .note(error)
        }
        try await finishAdding(AddedBookmark(bookmark: note, alreadyExisted: false), to: list)
    }

    public func retry(_ failure: AddFailure, to list: BookmarkList.ID?) async throws(AddFailure) {
        switch failure {
        case .details(let result, let change, _): try await finishAdding(result, change: change, to: list)
        case .list(let result, _): try await finishAdding(result, to: list)
        default: throw failure
        }
    }

    private func finishAdding(_ result: AddedBookmark, change: BookmarkChange = BookmarkChange(),
                              to list: BookmarkList.ID?) async throws(AddFailure) {
        noticeTimer?.cancel()
        alreadySaved = nil
        var bookmark = result.bookmark
        if !change.isEmpty {
            do throws(KarakeepError) {
                try await client.updateBookmark(id: bookmark.id, change)
            } catch {
                if selection == .all { show(bookmark, in: nil) }
                throw .details(result, change, error)
            }
            bookmark.title = change.title ?? bookmark.title
            bookmark.note = change.note ?? bookmark.note
        }
        if let list {
            do throws(KarakeepError) {
                try await client.addBookmark(id: bookmark.id, toList: list)
            } catch {
                if selection == .all { show(bookmark, in: nil) }
                throw .list(AddedBookmark(bookmark: bookmark, alreadyExisted: result.alreadyExisted), error)
            }
        }
        show(bookmark, in: list)
        if result.alreadyExisted { notice(bookmark.id) }
    }

    private func show(_ bookmark: Bookmark, in list: BookmarkList.ID?) {
        added = bookmark
        // It may not match what is searched for, so the search ends.
        if !query.isEmpty || !listedQuery.isEmpty { empty() }
        if selection == .all || list.map({ selection == .list($0) }) == true {
            listed.removeAll { $0.id == bookmark.id }
            listed.insert(bookmark, at: 0)
            // A load already running may have asked before this was saved, so it is not to be written.
            generation += 1
            Task { await load(keepsRest: true) }
        } else {
            selection = list.map(SidebarItem.list) ?? .all
        }
        selectedBookmarkID = bookmark.id
        follow(bookmark)
    }

    private func notice(_ id: Bookmark.ID) {
        alreadySaved = id
        noticeTimer = Task { [weak self, noticeDuration] in
            guard (try? await Task.sleep(for: noticeDuration)) != nil else { return }
            self?.alreadySaved = nil
        }
    }

    /// Asks for a new bookmark again until Karakeep has read the page and tagged it.
    private func follow(_ bookmark: Bookmark) {
        followUps[bookmark.id]?.cancel()
        // Held weakly between waits, so signing out ends it.
        followUps[bookmark.id] = Task { [weak self, client, followUpDelays] in
            var latest = bookmark
            for delay in followUpDelays where latest.isBeingRead || latest.taggingStatus == "pending" {
                guard (try? await Task.sleep(for: delay)) != nil, self != nil else { return }
                guard let newer = try? await client.bookmark(id: bookmark.id) else { continue }
                if Task.isCancelled { return }
                latest = newer
                self?.replace(newer)
            }
            await self?.settle(latest)
        }
    }

    private func settle(_ bookmark: Bookmark) async {
        let isNewTag = bookmark.tags.contains { ref in !tags.contains { $0.id == ref.id } }
        if hasTags, isNewTag, let newTags = try? await client.tags() {
            tags = newTags.sorted(by: Self.precedes)
        }
        // A paper's details could not be saved while Karakeep was reading the page.
        if selectedBookmarkID == bookmark.id, let chosen = selectedBookmark { await papers.look(up: chosen) }
    }

    // MARK: Deleting

    /// Deletes a bookmark from Karakeep for good. Its row goes at once, and comes back if that fails.
    public func delete(_ bookmark: Bookmark) async {
        guard deleted.insert(bookmark.id).inserted else { return }
        if selectedBookmarkID == bookmark.id { selectedBookmarkID = nil }
        do throws(KarakeepError) {
            try await client.deleteBookmark(id: bookmark.id)
        } catch {
            deleted.remove(bookmark.id)
            deleteFailure = DeleteFailure(title: bookmark.displayTitle, error: error)
            return
        }
        followUps.removeValue(forKey: bookmark.id)?.cancel()
        if added?.id == bookmark.id { added = nil }
        // The total and the tags' counts have changed, and a full page has room for one more.
        hasTags = false
        await load(keepsRest: true)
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
        await load(keepsRest: false)
    }

    /// - Parameter keepsRest: Leaves the pages below the first as they are, for whoever has scrolled down to them.
    private func load(keepsRest: Bool) async {
        // A load cancelled before it began must not supersede a live one.
        if Task.isCancelled { return }
        generation += 1
        let current = generation
        if phase != .loading { settledPhase = phase }
        phase = .loading
        more = .idle
        let client = client
        let selection = selection
        let query = query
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
            try await Self.page(of: selection, query: query, from: client)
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
            if keepsRest, page.nextCursor != nil, let last = page.items.last?.id,
               let index = listed.firstIndex(where: { $0.id == last }), index < listed.count - 1 {
                let first = Set(page.items.map(\.id))
                listed = page.items + listed[(index + 1)...].filter { !first.contains($0.id) }
            } else {
                if !query.isEmpty, listedQuery.isEmpty, hasPage { beforeSearch = (listed, nextCursor) }
                list(page.items, nextCursor: page.nextCursor)
            }
            listedQuery = query
            hasPage = true
            phase = .loaded
        } catch {
            // Rows of another search would pass for this one's.
            if query != listedQuery {
                if listedQuery.isEmpty, hasPage { beforeSearch = (listed, nextCursor) }
                list([], nextCursor: nil)
                listedQuery = query
                hasPage = false
            }
            phase = .failed(error)
        }
    }

    /// Puts the next page below the rows there are. Does nothing at the end of the list, or while it or the
    /// list itself is being loaded.
    public func loadMore() async {
        guard hasPage, phase != .loading, more != .loading else { return }
        let current = generation
        while let cursor = nextCursor {
            more = .loading
            let page: Page<Bookmark>
            do throws(KarakeepError) {
                page = try await Self.page(of: selection, query: listedQuery, after: cursor, from: client)
            } catch {
                if current == generation { more = .failed(error) }
                return
            }
            guard current == generation else { return }
            let known = Set(listed.map(\.id))
            let new = page.items.filter { !known.contains($0.id) }
            listed += new
            nextCursor = page.nextCursor == cursor ? nil : page.nextCursor
            if !new.isEmpty { break }
        }
        more = .idle
    }

    private static func page(of item: SidebarItem, query: String, after cursor: String? = nil,
                             from client: any KarakeepAPI) async throws(KarakeepError) -> Page<Bookmark> {
        guard query.isEmpty else { return try await client.search(query: query, cursor: cursor, limit: 50) }
        return switch item {
        case .all: try await client.bookmarks(cursor: cursor, limit: 50, archived: false, favourited: nil)
        case .list(let id): try await client.bookmarks(inList: id, cursor: cursor, limit: 50)
        case .tag(let id): try await client.bookmarks(withTag: id, cursor: cursor, limit: 50)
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
