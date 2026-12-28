import Foundation
import Observation

/// Every highlight in the library, newest first, as far as they have been asked for. `Library` tells it of changes.
@Observable @MainActor
public final class AllHighlights {
    public private(set) var items: [QuotedHighlight] = []
    public private(set) var phase = Library.Phase.idle
    public private(set) var more = Library.More.idle
    public private(set) var nextCursor: String?
    public var hasMore: Bool { nextCursor != nil }

    private let client: any KarakeepAPI
    /// Bumped by every load; one writes only while its own is current.
    @ObservationIgnored private var generation = 0
    /// Goes up with every change made here, so a page asked for before one is not believed.
    @ObservationIgnored private var changes = 0

    init(client: any KarakeepAPI) { self.client = client }

    /// Brings the newest, and leaves those further down as they are.
    public func load() async {
        if Task.isCancelled { return }
        generation += 1
        let current = generation
        let before = phase == .loading ? .idle : phase
        phase = .loading
        more = .idle
        while true {
            let asked = changes
            do throws(KarakeepError) {
                let page = try await client.highlights(cursor: nil, limit: 50)
                guard current == generation else { return }
                if asked != changes { continue }
                if page.nextCursor != nil, let last = page.items.last?.id,
                   let index = items.firstIndex(where: { $0.id == last }), index < items.count - 1 {
                    let first = Set(page.items.map(\.id))
                    items = page.items + items[(index + 1)...].filter { !first.contains($0.id) }
                } else {
                    items = page.items
                    nextCursor = page.nextCursor
                }
                phase = .loaded
            } catch {
                guard current == generation else { return }
                // A cancelled call looks like a server out of reach.
                phase = Task.isCancelled ? before : .failed(error)
            }
            return
        }
    }

    /// Puts the next page below. Does nothing at the end, or while something is being loaded.
    public func loadMore() async {
        guard phase != .loading, more != .loading else { return }
        let current = generation
        while let cursor = nextCursor {
            more = .loading
            let page: Page<QuotedHighlight>
            let asked = changes
            do throws(KarakeepError) {
                page = try await client.highlights(cursor: cursor, limit: 50)
            } catch {
                if current == generation { more = .failed(error) }
                return
            }
            guard current == generation else { return }
            if asked != changes { continue }
            let known = Set(items.map(\.id))
            let new = page.items.filter { !known.contains($0.id) }
            items += new
            nextCursor = page.nextCursor == cursor ? nil : page.nextCursor
            if !new.isEmpty { break }
        }
        more = .idle
    }

    // MARK: Changes made here

    func made(_ highlight: Highlight, on bookmark: Bookmark?) {
        changes += 1
        // Before the first load there is no list to put it in.
        guard phase != .idle, !items.contains(where: { $0.id == highlight.id }) else { return }
        items.insert(QuotedHighlight(highlight: highlight, bookmarkTitle: bookmark?.displayTitle, bookmarkURL: bookmark?.webURL), at: 0)
    }

    func changed(_ highlight: Highlight) {
        changes += 1
        guard let index = items.firstIndex(where: { $0.id == highlight.id }) else { return }
        items[index].highlight = highlight
    }

    func removed(_ id: Highlight.ID) {
        changes += 1
        items.removeAll { $0.id == id }
    }

    func removed(allOf bookmark: Bookmark.ID) {
        changes += 1
        items.removeAll { $0.highlight.bookmarkId == bookmark }
    }
}

/// A highlight to be shown at its place in the page or file.
public struct HighlightJump: Sendable, Equatable {
    public let highlightID: Highlight.ID
    public let bookmarkID: Bookmark.ID
    /// Tells one from the next to the same highlight.
    public let number: Int
}
