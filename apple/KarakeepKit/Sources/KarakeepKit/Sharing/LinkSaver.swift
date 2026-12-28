import Foundation
import Observation

/// Saves links for the Share button, which has no library.
@Observable @MainActor
public final class LinkSaver {
    /// The lists a link can be put in, in the sidebar's order. Empty until they have been loaded.
    public private(set) var lists: [(list: BookmarkList, depth: Int)] = []

    private let client: any KarakeepAPI
    private let saved: () -> Void

    /// - Parameter saved: Told of every link that was saved, even if it could not be put in its list.
    public init(client: any KarakeepAPI, saved: @escaping () -> Void = SavedElsewhere.post) {
        self.client = client
        self.saved = saved
    }

    /// A link can be saved without them, so a failure is not reported: saving says what is wrong.
    public func loadLists() async {
        guard let all = try? await client.lists() else { return }
        lists = ListNode.flat(ListNode.tree(all)).filter(\.list.takesBookmarks)
    }

    public func add(_ url: URL, to list: BookmarkList.ID?) async throws(AddFailure) {
        let result: AddedBookmark
        do throws(KarakeepError) { result = try await client.addLink(url) } catch { throw .link(error) }
        defer { saved() }
        guard let list else { return }
        do throws(KarakeepError) { try await client.addBookmark(id: result.bookmark.id, toList: list) } catch { throw .list(result, error) }
    }
}
