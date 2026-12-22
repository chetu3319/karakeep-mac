# Phase 1, part 2: Sidebar — design and plan (short)

Date: 2026-12-21 · Direction agreed by the owner in chat · Branch: `phase-1/sidebar` off `main-apple`
Follows `2026-12-17-library-three-columns-design.md`. Look: `apple/design/README.md`, `components/SidebarItem`.
The owner reviews after this part; no detail view, paging, thumbnails, search or editing here.

## What the owner sees
- **All bookmarks** alone at the top: `tray.full` in a 20 pt `signal` tile (glyph `on-signal`, `radiusSm`), total on
  the right in `numeral`. Under it one `DottedRule(.sub)`, not selectable.
- **01 · Lists** (kicker, `green-ink`): the owner's lists as a tree with system disclosure triangles, sorted by name
  at every level. Each row: the list's own Karakeep emoji in a 20 pt frame, then its name. A list with no icon, or an
  icon that is not an emoji, shows SF Symbol `list.bullet`. No count (the server gives none).
- **02 · Tags** (kicker, `pink-ink`): most used first, ties by name. Row: 6 pt dot centred in the same 20 pt frame,
  name, count in `numeral`. The dot is one of blue, green, yellow, pink, violet, and a tag always gets the same one.
- Both sections fold; parents start open. Folded sections and lists are remembered between launches.
- Empty account: a section with nothing in it is not shown.
- **Choosing a row** shows its bookmarks in the list column. The title becomes the list or tag name. Count beside it:
  All = total; tag = its count; list = number loaded, only once everything is loaded (`!hasMore`), else nothing.
  The old rows leave at once (spinner), and the selected bookmark is cleared.
- Nothing there: "No bookmarks here yet." in `body`/`ink-muted`, centred.

## Approach
System `List(selection:)` with `.sidebar` style, `Section(isExpanded:)` and `DisclosureGroup`. System selection,
material, keyboard. A custom-drawn sidebar was rejected (Native first).

## KarakeepKit
- `KarakeepAPI` gains `lists()`, `tags()`, `bookmarks(inList:cursor:limit:)`, `bookmarks(withTag:cursor:limit:)`
  (the client already has them; signatures as in `KarakeepClient`).
- `SidebarItem`: `.all`, `.list(BookmarkList.ID)`, `.tag(Tag.ID)`. Drop its `title`/`systemImage` if unused.
- `ListNode: Identifiable, Equatable, Sendable { list; children: [ListNode] }`,
  `static func tree(_ lists: [BookmarkList]) -> [ListNode]`: `localizedStandardCompare` on name, then id. A missing
  parent puts the list at the top level. A parent cycle must neither hang nor lose a list: each appears exactly once.
- `BookmarkList.emoji: String?`: trimmed icon if it is a single emoji character, else nil.
- `TagColor: CaseIterable { blue, green, yellow, pink, violet }` with `color`, and
  `static func forTag(id: String) -> TagColor`: FNV-1a 64 over UTF-8, mod 5 (not `Hasher`, which changes per launch).
- `Library`: `private(set) lists: [ListNode]`, `private(set) tags: [Tag]`, `title: String`, `count: Int?`.
  - Changing `selection` to a different item clears `bookmarks`, `nextCursor`, `selectedBookmarkID`; phase `.idle`.
  - `load()` fetches stats, lists, tags and the first page (50) for the current selection together; any failure fails
    the load with earlier data kept. Lists and tags already loaded are not fetched again; stats are.
  - Only the newest `load()` may write state. An older one, cancelled or not, changes nothing when it returns.
    The newest one, cancelled, restores the phase it started from.
  - `.all` keeps `archived: false`.

## App
- `SidebarView` as above; `SignedInLibrary` uses `.task(id: library.selection) { await library.load() }`.
- `BookmarkListView` uses `library.title` and `library.count`, title limited to 2 lines, long names truncate.
- Fold state: `@AppStorage` (`sidebar.listsOpen`, `sidebar.tagsOpen`, `sidebar.foldedLists` = ids joined by newline).
- `PreviewSupport`: invented nested lists and tags; each list and tag returns a page.

## Tests (Swift Testing)
Tree: nesting, sorting, orphan, self-parent, two-list cycle. Emoji: "🌐", "🗄️", "book", "", nil. Tag colour: a pinned
value for one id, and all five reachable. Library: tags sorted; selecting a list requests that list's first 50, and a tag
that tag's; switching clears rows and selected bookmark at once; a slow earlier load finishing after a newer one changes
nothing; cancelled older load does not disturb the newer one; lists failure fails the load and Retry recovers; lists and
tags fetched once across selections; title and count for all, list (with and without more) and tag.
Hosted: selecting a list in `SignedInLibrary` loads that list.

## Constraints
GET only. Tests never touch the network. Never read `.env.local`. No API key in any output. No screenshots of the
screen. No third-party packages. The package still builds for iOS.
