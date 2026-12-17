# Library, part 1: Three columns — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Signed in, the Mac app opens a three-column library window showing the first 50 real bookmarks, with the account moved into Settings.

**Architecture:** `KarakeepKit` gains a stats call and an `@Observable` `Library` model that loads the first page; the app target gains a `NavigationSplitView` with sidebar, list and placeholder detail, plus a `Settings` scene for the account card.

**Tech Stack:** Swift 6.4, SwiftUI, Observation, Swift Testing. No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-12-17-library-three-columns-design.md` (parent: `2026-12-16-native-foundation-design.md`; look: `apple/design/`).

## Global Constraints

- Branch `phase-1/three-columns` (off `main-apple`); commit per task; never push.
- macOS 27; package still builds for iOS (`xcodebuild -scheme KarakeepKit -destination 'generic/platform=iOS' build` from `apple/KarakeepKit`).
- GET-only client; tests never touch the network; never read `.env.local`; no screenshots.
- The API key never appears in logs, errors, descriptions or defaults.
- Native first: system `NavigationSplitView`, system sidebar material and selection; our own drawing only for the list surface, row dividers (`Dots.sub`) and type.
- Column widths: sidebar 220, list 320 (ideal), detail fills; list on `Color.kk.paper`, detail on `Color.kk.paperRaised`.
- Copy exactly: "All bookmarks", "Select a bookmark", "More bookmarks load in a later step.", "Retry".

## Review Focus

1. **Bookmark with no title** (link with only a URL, text note, PDF asset) → row shows the crawled title, else URL, else first text line, else file name; never an empty row. Test in Task 1.
2. **Stats call fails but bookmarks load** (or the reverse) → whole load fails with that error and Retry works; no half-loaded screen. Test in Task 1.
3. **Signing out from Settings** → main window returns to the sign-in screen and the Library is dropped (no stale bookmarks after signing in as someone else). Test in Task 1 (Session clears client).
4. **Library load cancelled** (window closed or sign-out mid-load) → state untouched, no `.failed(.unreachable)`. Test in Task 1.
5. **Domain of odd URLs** (`www.` prefix, port, IP, no host) → `www.` stripped, port dropped, falls back to nil without crashing. Test in Task 1.

---

### Task 1: Library model and stats (KarakeepKit)

**Files:** create `Sources/KarakeepKit/Models/UserStats.swift`, `Sources/KarakeepKit/Library/Library.swift`, `Sources/KarakeepKit/Library/SidebarItem.swift`, `Tests/KarakeepKitTests/LibraryTests.swift`, `Tests/KarakeepKitTests/Fixtures/stats.json`; modify `API/KarakeepClient.swift`, `API/KarakeepError.swift` only if needed, the `KarakeepAPI` protocol, `Models/Bookmark.swift` (helpers), `Auth/Session.swift`, existing test stubs that conform to `KarakeepAPI`.

**Interfaces — Produces:**
- `struct UserStats: Decodable, Sendable, Equatable { numBookmarks, numFavorites, numArchived, numTags, numLists, numHighlights: Int }` (ignore other keys).
- `KarakeepAPI` gains `func stats() async throws(KarakeepError) -> UserStats` and `func bookmarks(cursor: String?, limit: Int, archived: Bool?, favourited: Bool?) async throws(KarakeepError) -> Page<Bookmark>`; `KarakeepClient.stats()` = GET `/api/v1/users/me/stats`.
- `extension Bookmark { var displayTitle: String; var domain: String? }` — `displayTitle`: trimmed non-empty `title`, else link `content.title`, else link URL absolute string, else first non-empty line of text content (max 120 chars), else asset `fileName`, else "Untitled". `domain`: link URL host, lowercased, leading `www.` removed, no port; nil for non-links or no host.
- `enum SidebarItem: Hashable, Sendable { case all }` with `var title: String` ("All bookmarks") and `var systemImage: String` ("tray.full").
- `@Observable @MainActor final class Library { init(client: any KarakeepAPI); var selection: SidebarItem; private(set) var bookmarks: [Bookmark]; private(set) var total: Int?; private(set) var nextCursor: String?; var selectedBookmarkID: Bookmark.ID?; private(set) var phase: Phase; enum Phase: Equatable { case idle, loading, loaded, failed(KarakeepError) }; var hasMore: Bool { nextCursor != nil }; var selectedBookmark: Bookmark?; func load() async }` — `load()` sets `.loading`, runs `stats()` and `bookmarks(cursor: nil, limit: 50, archived: false, favourited: nil)` concurrently (`async let`), and only if both succeed sets bookmarks/total/nextCursor and `.loaded`; any error → `.failed(error)` with previous data kept; if `Task.isCancelled` after awaiting → return without changing state.
- `Session` gains `private(set) var client: (any KarakeepAPI)?`, set on successful `restore`/`signIn`, nil on `signOut` and on any failure.

- [ ] **Step 1:** Add `stats.json` fixture (invented values incl. extra keys like `topDomains`) and write failing tests in `LibraryTests.swift`: `statsDecodes`; `loadSuccess` (stub returns 3 bookmarks, cursor "c", total 120 → `.loaded`, count 3, `total == 120`, `hasMore`); `loadRequestsFirstPageOf50Unarchived` (stub records `limit == 50`, `archived == false`, `cursor == nil`); `statsFailureFailsLoad` and `pageFailureFailsLoad` (→ `.failed(.server(status: 500))`, then a succeeding `load()` → `.loaded`); `cancelledLoadChangesNothing`; `displayTitleFallbacks` (each case from the interface, incl. whitespace-only title); `domainCases` (`https://www.Example.com:8443/x` → `example.com`, `http://192.168.1.2/` → `192.168.1.2`, text bookmark → nil); in `SessionTests`: `signOutClearsClient`, `signInSetsClient`.
- [ ] **Step 2:** Run `swift test --filter "LibraryTests|SessionTests"` in `apple/KarakeepKit` → fails to compile.
- [ ] **Step 3:** Implement per the interfaces; update existing `KarakeepAPI` stubs in tests to the new requirements.
- [ ] **Step 4:** `swift test` → all pass; iOS build command → BUILD SUCCEEDED.
- [ ] **Step 5:** Commit "KarakeepKit: library model and stats".

### Task 2: Library window and Settings (app target)

**Files:** create in `apple/Karakeep/`: `LibraryView.swift`, `SidebarView.swift`, `BookmarkListView.swift`, `BookmarkRow.swift`, `DetailPlaceholderView.swift`, `SettingsView.swift`; modify `RootView.swift`, `KarakeepApp.swift`, `PreviewSupport.swift` (stub implements the new protocol calls with a few invented bookmarks).

**Interfaces — Consumes:** Task 1's `Library`, `SidebarItem`, `Bookmark.displayTitle/domain`, `Session.client`; Foundation's `AccountCardView(user:)`, `Color.kk`, `Font.kk`, `Metrics`, `DottedRule(.sub)`, `KarakeepError.message`.

- [ ] **Step 1: `RootView`** — `.signedIn` → `LibraryView`, built with `@State var library: Library?` created from `session.client` (recreate when the client identity changes; nil when signed out). `.task(id:)` on the library calls `load()` once.
- [ ] **Step 2: `LibraryView`** — `NavigationSplitView` with `SidebarView` (`.navigationSplitViewColumnWidth(220)`), `BookmarkListView` (`min: 280, ideal: 320, max: 420`), detail `DetailPlaceholderView`. Window title "Karakeep".
- [ ] **Step 3: `SidebarView`** — system `List(selection:)` bound to `library.selection`, one row `Label(SidebarItem.all.title, systemImage: SidebarItem.all.systemImage)`, `.listStyle(.sidebar)`.
- [ ] **Step 4: `BookmarkListView`** — on `Color.kk.paper`. Header: `Text("All bookmarks")` in `Font.kk.display` + total in `Font.kk.numeral`/`inkMuted` (hidden while nil). Body by `library.phase`: `.loading` with no bookmarks → centred `ProgressView`; `.failed(e)` with no bookmarks → `e.message` + `Button("Retry")` calling `load()`; otherwise a `List(selection: $library.selectedBookmarkID)` (`.listStyle(.plain)`, `.scrollContentBackground(.hidden)`, system separators hidden) of `BookmarkRow`s, each followed by `DottedRule(.sub)` except the last, then the caption "More bookmarks load in a later step." in `Font.kk.caption`/`inkMuted` when `library.hasMore`.
- [ ] **Step 5: `BookmarkRow`** — `displayTitle` in `Font.kk.headline`/`ink`, 2-line limit; under it `domain` in kicker style (mono caps, `tracking(0.88)`, `inkMuted`), omitted when nil. Vertical padding `Metrics.space2`.
- [ ] **Step 6: `DetailPlaceholderView`** — on `Color.kk.paperRaised`; `library.selectedBookmark` → its `displayTitle` in `.system(size: 28, weight: .semibold, design: .serif)` (reading-title), leading, top-aligned, max width 680, padding `Metrics.space8`; nil → "Select a bookmark" in `Font.kk.body`/`inkMuted`, centred.
- [ ] **Step 7: `SettingsView` + scene** — add `Settings { SettingsView() }` to `KarakeepApp` with the same `.environment(session)`; `SettingsView` shows `AccountCardView(user:)` when signed in (it already has Sign out), else "Not signed in." Frame ≈ 600×420.
- [ ] **Step 8: Previews** light/dark for `LibraryView` (stub with 3 bookmarks), `BookmarkRow` (link, note, PDF), list error state.
- [ ] **Step 9: Verify** — `xcodebuild -project apple/Karakeep.xcodeproj -scheme Karakeep -destination 'platform=macOS' build` → BUILD SUCCEEDED, no new warnings; `… test` → TEST SUCCEEDED; `swift test` → pass. Launch smoke: `open` the built app, `pgrep -x Karakeep`, quit. No screenshots, no sign-in.
- [ ] **Step 10:** Commit "Library window: three columns, Settings holds the account".
