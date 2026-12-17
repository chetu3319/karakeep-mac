import Foundation
import Observation

/// What the library window shows: the first page of bookmarks plus the account totals.
@Observable @MainActor
public final class Library {
    public enum Phase: Equatable {
        case idle, loading, loaded, failed(KarakeepError)
    }

    public var selection: SidebarItem = .all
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

    private let client: any KarakeepAPI

    public init(client: any KarakeepAPI) {
        self.client = client
    }

    /// Loads stats and the first page together. Either failing fails the whole load, keeping earlier data.
    public func load() async {
        let previous = phase
        phase = .loading
        let client = client
        async let stats = Result { () async throws(KarakeepError) -> UserStats in try await client.stats() }
        async let page = Result { () async throws(KarakeepError) -> Page<Bookmark> in
            try await client.bookmarks(cursor: nil, limit: 50, archived: false, favourited: nil)
        }
        let (statsResult, pageResult) = await (stats, page)
        // A cancelled call surfaces as .unreachable; leave state as it was rather than report a failure.
        if Task.isCancelled { phase = previous; return }
        switch (statsResult, pageResult) {
        case (.success(let stats), .success(let page)):
            bookmarks = page.items
            total = max(0, stats.numBookmarks - stats.numArchived)
            nextCursor = page.nextCursor
            phase = .loaded
        case (.failure(let error), _), (_, .failure(let error)):
            phase = .failed(error)
        }
    }
}
