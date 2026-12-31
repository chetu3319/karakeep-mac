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

/// Something that could not be done to a bookmark, which is as it was again.
public struct ActionFailure: Sendable, Equatable {
    public enum Action: Sendable, Equatable {
        case delete, favourite, unfavourite, archive, unarchive, note, text, open
        /// By the name of the tag or list.
        case add(to: String), remove(from: String), tag(String), untag(String)
    }

    public let action: Action
    public let title: String
    public let error: KarakeepError

    public var heading: String {
        switch action {
        case .delete: "“\(title)” wasn't deleted."
        case .favourite: "“\(title)” wasn't added to Favourites."
        case .unfavourite: "“\(title)” wasn't removed from Favourites."
        case .archive: "“\(title)” wasn't archived."
        case .unarchive: "“\(title)” wasn't taken out of the Archive."
        case .note: "The note on “\(title)” wasn't saved."
        case .text: "The changes to “\(title)” weren't saved."
        case .open: "“\(title)” couldn't be opened."
        case .add(let list): "“\(title)” wasn't added to “\(list)”."
        case .remove(let list): "“\(title)” wasn't removed from “\(list)”."
        case .tag(let tag): "“\(title)” wasn't tagged “\(tag)”."
        case .untag(let tag): "The tag “\(tag)” wasn't removed from “\(title)”."
        }
    }

    public var message: String {
        guard error == .unauthorized, action != .open else { return error.message }
        return "This API key isn't allowed to \(action == .delete ? "delete" : "change") bookmarks."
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
            selectedHighlight = nil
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
    /// Being marked a favourite or archived, or the other way.
    @ObservationIgnored private var marking: Set<Bookmark.ID> = []
    /// The last change sent for each bookmark. The next waits for it, so they arrive in the order they were made.
    @ObservationIgnored private var writing: [Bookmark.ID: Task<Void, Never>] = [:]
    /// The manual lists each bookmark is in, once asked for.
    private var memberships: [Bookmark.ID: Set<BookmarkList.ID>] = [:]
    /// Goes up with every change to a bookmark's lists.
    @ObservationIgnored private var membershipEdits: [Bookmark.ID: Int] = [:]
    /// Notes the server refused, to be tried again.
    private var unsavedNotes: [Bookmark.ID: String] = [:]
    private var unsavedTexts: [Bookmark.ID: NoteText] = [:]
    /// Set when a delete or a mark fails; whoever shows it sets it back to nil.
    public var actionFailure: ActionFailure?
    /// All but the archived ones.
    public private(set) var total: Int?
    public private(set) var favouriteCount: Int?
    public private(set) var archivedCount: Int?
    public private(set) var highlightCount: Int?
    public private(set) var nextCursor: String?
    public var selectedBookmarkID: Bookmark.ID? {
        didSet {
            if selectedBookmarkID != alreadySaved { alreadySaved = nil }
            if selectedBookmarkID != reading?.id { reading = nil }
            if selectedBookmarkID != selectedHighlight?.highlight.bookmarkId { selectedHighlight = nil }
            if selectedBookmarkID != jump?.bookmarkID { jump = nil }
        }
    }
    /// The one chosen in the list of all highlights. Its bookmark is chosen too once that has arrived.
    public private(set) var selectedHighlight: QuotedHighlight?
    /// Where the open bookmark's page or file is to go. Whoever shows that takes it with `takeJump(in:)`.
    public private(set) var jump: HighlightJump?
    @ObservationIgnored private var jumps = 0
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
    public var manualLists: [(list: BookmarkList, depth: Int)] { allLists.filter(\.list.takesBookmarks) }

    /// Every list in the sidebar's order, and how deep it is there.
    public var allLists: [(list: BookmarkList, depth: Int)] { ListNode.flat(lists) }

    /// The name of what is listed.
    public var title: String {
        guard listedQuery.isEmpty else { return "Results" }
        return switch selection {
        case .all: "All bookmarks"
        case .favourites: "Favourites"
        case .archive: "Archive"
        case .highlights: "Highlights"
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
        case .favourites: favouriteCount
        case .archive: archivedCount
        case .highlights: highlightCount
        case .tag(let id): tags.first { $0.id == id }?.numBookmarks
        // The server gives lists no count, so it is known only once every bookmark has arrived.
        case .list: hasPage && !hasMore ? bookmarks.count : nil
        }
    }

    /// What is known of the arXiv papers among the bookmarks.
    public let papers: Papers
    public let allHighlights: AllHighlights
    /// Kept with the bookmarks in Karakeep.
    public let sharedLines: any SharedLines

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
        allHighlights = AllHighlights(client: client)
        sharedLines = KarakeepLines(client: client)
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

    /// Saves an address for someone who is reading something else: it is listed where it belongs, but what is chosen, searched
    /// for and open stays.
    @discardableResult
    public func addQuietly(_ url: URL) async throws(AddFailure) -> Bookmark {
        let result: AddedBookmark
        do throws(KarakeepError) { result = try await client.addLink(url) } catch { throw .link(error) }
        let bookmark = result.bookmark
        if result.alreadyExisted {
            replace(bookmark)
        } else {
            total = total.map { $0 + 1 }
            if selection == .all {
                func with(_ rows: [Bookmark]) -> [Bookmark] { [bookmark] + rows.filter { $0.id != bookmark.id } }
                if let before = beforeSearch { beforeSearch = (with(before.listed), before.nextCursor) }
                if listedQuery.isEmpty { listed = with(listed) }
            }
        }
        follow(bookmark)
        // A list asked for before it was saved would come without it.
        if phase == .loading { await load(keepsRest: true) }
        return bookmark
    }

    /// The bookmark of an address, or nil if there is none or that can't be told. An arXiv paper may have been saved in
    /// another form.
    public func savedID(of url: URL) async -> Bookmark.ID? {
        let paper = ArxivID(url: url)
        if let paper, let listed = bookmarks.first(where: { $0.arxivID?.number == paper.number }) { return listed.id }
        for address in paper.map({ [$0.abstractURL, $0.pdfURL] }) ?? [url] {
            if let id = try? await client.savedBookmark(at: address), !deleted.contains(id) { return id }
        }
        return nil
    }

    /// Opens a bookmark, listed or not. The one that is open stays until the other has arrived.
    public func open(_ id: Bookmark.ID, title: String) async {
        if !bookmarks.contains(where: { $0.id == id }) {
            let before = selectedBookmarkID
            let bookmark: Bookmark
            do throws(KarakeepError) { bookmark = try await client.bookmark(id: id) } catch {
                actionFailure = ActionFailure(action: .open, title: title, error: error)
                return
            }
            // Another may have been chosen meanwhile.
            guard selectedBookmarkID == before, !deleted.contains(id) else { return }
            selectedBookmarkID = id
            reading = bookmark
        }
        selectedBookmarkID = id
    }

    /// Brings in what the Share button saved. Neither the choice nor the place in the list moves.
    public func loadSavedElsewhere() async {
        let known = Set(listed.map(\.id))
        await load(keepsRest: true)
        guard phase == .loaded, selection == .all, listedQuery.isEmpty else { return }
        // Karakeep is likely still reading the page of one saved just now.
        for bookmark in listed.prefix(5) where !known.contains(bookmark.id) { follow(bookmark) }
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
            actionFailure = ActionFailure(action: .delete, title: bookmark.displayTitle, error: error)
            return
        }
        allHighlights.removed(allOf: bookmark.id)
        var files = Set(bookmark.assets.map(\.id))
        if case .asset(let asset) = bookmark.content { files.insert(asset.assetId) }
        await client.forgetPDFs(ids: files)
        followUps.removeValue(forKey: bookmark.id)?.cancel()
        if added?.id == bookmark.id { added = nil }
        // The total and the tags' counts have changed, and a full page has room for one more.
        hasTags = false
        await load(keepsRest: true)
    }

    // MARK: Marking

    /// Shows at once, and is undone if the server refuses it. Until it has answered, the bookmark takes no other mark.
    public func setFavourite(_ bookmark: Bookmark, _ favourited: Bool) async {
        await mark(bookmark, as: bookmark.with(favourited: favourited), BookmarkChange(favourited: favourited),
                   favourited ? .favourite : .unfavourite)
    }

    /// An archived one leaves All, and stays in its lists and under its tags. If it is open, it stays open.
    public func setArchived(_ bookmark: Bookmark, _ archived: Bool) async {
        await mark(bookmark, as: bookmark.with(archived: archived), BookmarkChange(archived: archived),
                   archived ? .archive : .unarchive)
    }

    private func mark(_ old: Bookmark, as new: Bookmark, _ change: BookmarkChange, _ action: ActionFailure.Action) async {
        guard old != new, marking.insert(old.id).inserted else { return }
        defer { marking.remove(old.id) }
        let client = client
        func marked(_ bookmark: Bookmark, as other: Bookmark) -> Bookmark {
            bookmark.with(favourited: other.favourited, archived: other.archived)
        }
        await edit(old, action, to: { marked($0, as: new) }, back: { marked($0, as: old) }) { () async throws(KarakeepError) in
            try await client.updateBookmark(id: old.id, change)
        }
    }

    // MARK: Note, tags and lists

    /// An empty note takes it away. One the server refuses is kept, for `unsavedNote(of:)`.
    public func setNote(_ bookmark: Bookmark, _ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = bookmark.id
        let before = latest(bookmark).note ?? ""
        unsavedNotes[id] = nil
        guard text != before, !deleted.contains(id) else { return }
        let client = client
        let saved = await edit(bookmark, .note, to: { $0.with(note: text) },
                               // Only its own words: another may have been written since.
                               back: { $0.note == text ? $0.with(note: before) : $0 }) { () async throws(KarakeepError) in
            try await client.updateBookmark(id: id, BookmarkChange(note: text))
        }
        if !saved { unsavedNotes[id] = text }
    }

    public func unsavedNote(of id: Bookmark.ID) -> String? { unsavedNotes[id] }

    /// Changes a bookmark that is a note. The words are kept as written, and there have to be some; the title may be taken away.
    /// What the server refuses is kept, for `unsavedText(of:)`.
    public func setText(_ bookmark: Bookmark, _ written: NoteText) async {
        let id = bookmark.id
        unsavedTexts[id] = nil
        guard let before = NoteText(latest(bookmark)), !deleted.contains(id), Bookmark.clean(written.text) != nil else { return }
        let new = NoteText(title: Bookmark.clean(written.title) ?? "", text: written.text)
        guard new != before else { return }
        let change = BookmarkChange(title: new.title == before.title ? nil : new.title, text: new.text == before.text ? nil : new.text)
        let client = client
        let saved = await edit(bookmark, .text, to: { $0.with(new) },
                               // Only its own words: others may have been written since.
                               back: { NoteText($0) == new ? $0.with(before) : $0 }) { () async throws(KarakeepError) in
            try await client.updateBookmark(id: id, change)
        }
        if !saved { unsavedTexts[id] = new }
    }

    public func unsavedText(of id: Bookmark.ID) -> NoteText? { unsavedTexts[id] }

    /// Leaves the note as it was before the change the server refused.
    public func discardUnsavedText(of id: Bookmark.ID) { unsavedTexts[id] = nil }

    /// Gives the bookmark a tag; one from `TagRef(named:)` is made if there is none.
    public func addTag(_ tag: TagRef, to bookmark: Bookmark) async {
        // A name there is already is that tag, not a second one.
        let tag = tags.first { $0.id == tag.id || $0.name == tag.name }.map { TagRef(id: $0.id, name: $0.name) } ?? tag
        guard !latest(bookmark).tags.contains(where: { $0.id == tag.id }) else { return }
        let client = client
        var id: String?
        let saved = await edit(bookmark, .tag(tag.name), to: { $0.with(tags: $0.tags + [tag]) },
                               back: { $0.with(tags: $0.tags.filter { $0.id != tag.id }) }) { () async throws(KarakeepError) in
            id = try await client.addTag(tag.choice, toBookmark: bookmark.id)
        }
        guard saved, tag.isUnsaved else { return }
        if let id {
            let now = latest(bookmark)
            show(now.with(tags: now.tags.map { $0.id == tag.id ? TagRef(id: id, name: tag.name) : $0 }), for: now)
        }
        if let newTags = try? await client.tags() { tags = newTags.sorted(by: Self.precedes) }
    }

    public func removeTag(_ tag: TagRef, from bookmark: Bookmark) async {
        guard let place = latest(bookmark).tags.firstIndex(where: { $0.id == tag.id }) else { return }
        let client = client
        await edit(bookmark, .untag(tag.name), to: { $0.with(tags: $0.tags.filter { $0.id != tag.id }) },
                   back: { now in
                       guard !now.tags.contains(where: { $0.id == tag.id }) else { return now }
                       var tags = now.tags
                       tags.insert(tag, at: min(place, tags.count))
                       return now.with(tags: tags)
                   }) { () async throws(KarakeepError) in
            try await client.removeTag(tag.choice, fromBookmark: bookmark.id)
        }
    }

    /// The manual lists a bookmark is in, or nil until `loadLists(of:)` has found out.
    public func listIDs(of id: Bookmark.ID) -> Set<BookmarkList.ID>? { memberships[id] }

    public func loadLists(of id: Bookmark.ID) async throws(KarakeepError) {
        let edits = membershipEdits[id]
        let found = try await client.lists(ofBookmark: id)
        // Asked before a change made here, so it doesn't know of it.
        guard edits == membershipEdits[id] else { return }
        memberships[id] = Set(found.map(\.id))
    }

    /// Puts a bookmark in a list or takes it out. Does nothing until its lists are known.
    public func set(_ bookmark: Bookmark, in list: BookmarkList, _ isIn: Bool) async {
        let id = bookmark.id
        guard let lists = memberships[id], lists.contains(list.id) != isIn else { return }
        func put(_ isIn: Bool) {
            membershipEdits[id, default: 0] += 1
            if isIn { memberships[id]?.insert(list.id) } else { memberships[id]?.remove(list.id) }
        }
        put(isIn)
        let client = client
        let saved = await edit(bookmark, isIn ? .add(to: list.name) : .remove(from: list.name), to: { $0 }, back: { $0 },
                               leaves: isIn ? nil : list.id) { () async throws(KarakeepError) in
            if isIn {
                try await client.addBookmark(id: id, toList: list.id)
            } else {
                try await client.removeBookmark(id: id, fromList: list.id)
            }
        }
        if !saved { put(!isIn) }
        // The list on screen has one more, wherever its order puts it.
        if saved, isIn, selection == .list(list.id), listedQuery.isEmpty { await load(keepsRest: true) }
    }

    // MARK: Changing

    /// Shows a change at once, then sends it, after any others to the same bookmark. If the server refuses, `back` undoes it.
    /// - Parameter list: One it is taken out of.
    /// - Returns: Whether it was saved.
    @discardableResult
    private func edit(_ bookmark: Bookmark, _ action: ActionFailure.Action, to: (Bookmark) -> Bookmark,
                      back: (Bookmark) -> Bookmark, leaves list: BookmarkList.ID? = nil,
                      send: @escaping () async throws(KarakeepError) -> Void) async -> Bool {
        let id = bookmark.id
        let old = latest(bookmark)
        let place = listed.firstIndex { $0.id == id }
        let current = generation
        let new = to(old)
        show(new, for: old, leaves: list)

        let previous = writing[id]
        var failure: KarakeepError?
        let write = Task {
            await previous?.value
            do throws(KarakeepError) { try await send() } catch { failure = error }
        }
        writing[id] = write
        await write.value
        if writing[id] == write { writing[id] = nil }

        if let failure {
            let now = latest(new)
            let undone = back(now)
            show(undone, for: now)
            // Its row had gone. A list loaded since has it if it should.
            if let place, current == generation, !listed.contains(where: { $0.id == id }) {
                listed.insert(undone, at: min(place, listed.count))
            }
            actionFailure = ActionFailure(action: action, title: old.displayTitle, error: failure)
        }
        // A list asked for before the server knew would bring the old one back.
        if current != generation || (failure == nil && phase == .loading) { await load(keepsRest: true) }
        return failure == nil
    }

    /// As it is now, wherever it is held.
    private func latest(_ bookmark: Bookmark) -> Bookmark {
        listed.first { $0.id == bookmark.id }
            ?? [reading, added].compactMap(\.self).first { $0.id == bookmark.id }
            ?? bookmark
    }

    /// Changes the bookmark wherever it is held, and the counts, and takes it out of a list it no longer belongs in.
    private func show(_ new: Bookmark, for old: Bookmark, leaves list: BookmarkList.ID? = nil) {
        let isOpen = selectedBookmarkID == new.id
        func changed(_ rows: [Bookmark]) -> [Bookmark] {
            rows.map { $0.id == new.id ? new : $0 }
        }
        func leaves(_ row: Bookmark) -> Bool {
            guard row.id == new.id else { return false }
            return switch selection {
            case .all: new.archived
            case .favourites: !new.favourited
            case .archive: !new.archived
            case .highlights: false
            case .list(let id): id == list
            case .tag(let id): old.tags.contains { $0.id == id } && !new.tags.contains { $0.id == id }
            }
        }
        if added?.id == new.id { added = new }
        if isOpen { reading = new }
        if listedQuery.isEmpty {
            listed = changed(listed).filter { !leaves($0) }
        } else {
            listed = changed(listed)
            if let before = beforeSearch { beforeSearch = (changed(before.listed).filter { !leaves($0) }, before.nextCursor) }
        }
        let favourites = (new.favourited ? 1 : 0) - (old.favourited ? 1 : 0)
        let archived = (new.archived ? 1 : 0) - (old.archived ? 1 : 0)
        favouriteCount = favouriteCount.map { max(0, $0 + favourites) }
        archivedCount = archivedCount.map { max(0, $0 + archived) }
        total = total.map { max(0, $0 - archived) }
        if new.tags != old.tags {
            // Counted in place: the sidebar's order waits for the next load.
            tags = tags.map { tag in
                let change = (new.tags.contains { $0.id == tag.id } ? 1 : 0) - (old.tags.contains { $0.id == tag.id } ? 1 : 0)
                return change == 0 ? tag : Tag(id: tag.id, name: tag.name, numBookmarks: tag.numBookmarks.map { max(0, $0 + change) })
            }
        }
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
        let made = try await client.createHighlight(new)
        allHighlights.made(made, on: [selectedBookmark].compactMap(\.self).first { $0.id == new.bookmarkId })
        highlightCount = highlightCount.map { $0 + 1 }
        return made
    }

    public func updateHighlight(id: Highlight.ID, _ change: HighlightChange) async throws(KarakeepError) -> Highlight {
        let changed = try await client.updateHighlight(id: id, change)
        allHighlights.changed(changed)
        return changed
    }

    public func deleteHighlight(id: Highlight.ID) async throws(KarakeepError) {
        try await client.deleteHighlight(id: id)
        allHighlights.removed(id)
        if selectedHighlight?.id == id { selectedHighlight = nil }
        highlightCount = highlightCount.map { max(0, $0 - 1) }
    }

    /// Opens the bookmark a highlight is on, there. The one that is open stays until the other has arrived. Nil closes it.
    public func open(_ item: QuotedHighlight?) async {
        guard let item else {
            selectedBookmarkID = nil
            selectedHighlight = nil
            return
        }
        selectedHighlight = item
        let id = item.highlight.bookmarkId
        if selectedBookmarkID != id {
            let bookmark: Bookmark
            do throws(KarakeepError) {
                bookmark = try await client.bookmark(id: id)
            } catch {
                guard selectedHighlight?.id == item.id else { return }
                selectedHighlight = nil
                actionFailure = ActionFailure(action: .open, title: item.source, error: error)
                return
            }
            // Another may have been chosen, or its bookmark deleted.
            guard selectedHighlight?.id == item.id, !deleted.contains(id) else { return }
            selectedBookmarkID = id
            reading = bookmark
        }
        jumps += 1
        jump = HighlightJump(highlightID: item.id, bookmarkID: id, number: jumps)
    }

    /// The highlight to go to in this bookmark, once.
    public func takeJump(in bookmark: Bookmark.ID) -> Highlight.ID? {
        guard let jump, jump.bookmarkID == bookmark else { return nil }
        self.jump = nil
        return jump.highlightID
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
        if selection == .highlights, query.isEmpty { await allHighlights.load() }
        // An empty list needn't wait for the counts, lists and tags to show its rows.
        var isEarly = false
        if case .success(let page) = await pageResult, current == generation, !Task.isCancelled, listed.isEmpty, !page.items.isEmpty,
           query == listedQuery {
            list(page.items, nextCursor: page.nextCursor)
            isEarly = true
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
            favouriteCount = stats.numFavorites
            archivedCount = stats.numArchived
            highlightCount = stats.numHighlights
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
            // Without its counts and the sidebar it is no library; what went wrong is shown instead.
            if isEarly { list([], nextCursor: nil) }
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
        case .favourites: try await client.bookmarks(cursor: cursor, limit: 50, archived: nil, favourited: true)
        case .archive: try await client.bookmarks(cursor: cursor, limit: 50, archived: true, favourited: nil)
        case .highlights: Page(items: [], nextCursor: nil)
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
