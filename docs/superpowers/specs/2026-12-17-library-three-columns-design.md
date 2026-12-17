# Phase 1, part 1: Three columns — design (short)

Date: 2026-12-17 · Status: approved by the owner in chat · Branch: `phase-1/three-columns` off `main-apple`
Parent spec: `2026-12-16-native-foundation-design.md` · Design guide: `apple/design/` (README "Space, radius and layout", components/LibraryWindow, BookmarkRow)

## Intent
Signed in, the app opens the library window instead of the account card. This part builds only the
three-column shell with real data so the owner can review the layout before the sidebar (part 2) and
detail view (part 3). The owner reviews after this part; nothing from later parts is built.

## What the owner sees
- **Window:** system `NavigationSplitView`, three columns: sidebar ≈220 pt (system material and
  selection), bookmark list ≈320 pt on `paper`, detail fills the rest on `paper-raised`.
- **Sidebar:** one item, "All bookmarks" (SF Symbol `tray.full`), selected. Nothing else yet.
- **List column:** `display` title "All bookmarks" with the total count in `numeral` style beside it
  (from `GET /api/v1/users/me/stats` → `numBookmarks`). Then the first 50 bookmarks, newest first.
  Row: title (or the URL when there is no title; for text bookmarks the first line of text; for assets
  the file name) in `headline`, and below it the domain in `kicker` style. Rows divided by `dots-sub`
  rules (not the system separator). Under the last row, when `nextCursor` exists, a `caption` line
  "More bookmarks load in a later step." (temporary; replaced by paging in part 4).
- **Loading:** a quiet `ProgressView` in the list column. **Error:** the error's `message` and a
  Retry button in the list column.
- **Detail:** selected bookmark's title in `reading-title` style, as a placeholder. Nothing selected →
  "Select a bookmark" in `ink-muted`, centred.
- **Settings (⌘,):** a `Settings` scene showing the existing `AccountCardView` and Sign out.
  Signing out closes back to the sign-in screen in the main window.

## How it is built
- `KarakeepKit`: add `UserStats` model (`numBookmarks, numFavorites, numArchived, numTags, numLists,
  numHighlights`, all Int) and `KarakeepClient.stats()` (GET `/api/v1/users/me/stats`). Extend
  `KarakeepAPI` with the calls the library needs (`stats()`, `bookmarks(cursor:limit:archived:favourited:)`)
  so it can be stubbed. Add `@Observable @MainActor final class Library` holding
  `selection: SidebarItem` (enum, only `.all` for now), `bookmarks: [Bookmark]`, `total: Int?`,
  `nextCursor: String?`, `selectedBookmarkID: Bookmark.ID?`, `phase: .idle/.loading/.loaded/.failed(KarakeepError)`,
  and `load() async` (stats + first page of 50 in parallel; cancellation leaves state untouched).
  `Bookmark` gets `displayTitle` and `domain` helpers.
- `Session` exposes the signed-in client (`private(set) var client: (any KarakeepAPI)?`) so the app
  can build a `Library` for it.
- App target: `LibraryView` (split view), `SidebarView`, `BookmarkListView` + `BookmarkRow`,
  `DetailPlaceholderView`, `SettingsView`. `RootView` shows `LibraryView` when signed in.
- Tests (package): stats decoding, `Library.load` success / failure / cancellation, `displayTitle`
  and `domain` for each content kind, the `nextCursor` flag.

## Approaches
One sensible way: the system split view the guide already specifies. A hand-built HStack of columns
was rejected (loses system resizing, sidebar collapse, toolbar and window behaviour).

## Left to the builder
File split inside the app target; exact sidebar row view; how Settings and the main window share the
`Session`.
