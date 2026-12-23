# Phase 2: Web tab — design and plan (short)

Date: 2026-12-21 · Approved by the owner in chat · Branch: `phase-2/web-tab` off `phase-1/detail-view`
Changed 2026-12-23 after the owner tried it: no bar above the page, and the page is part of the pane.
Follows the detail view design. Look: `apple/design/README.md`, component HighlightMarks. Read-only towards Karakeep:
no creating, editing or deleting highlights, and no click-to-jump list.

## What the owner sees
- **Details | Web**: the system segmented control in the window's toolbar, over the detail pane and in
  the same place for both, only for http/https links. Notes, PDFs
  and files look as before. Details is the existing column, unchanged. The last choice is kept (`detail.tab`), also
  while a bookmark without tabs is shown.
- **Web**: only the page, edge to edge in the pane and under the toolbar like the Details column, with the system's scroll
  edge. No bar, address or count. The pane's own background shows until the page first paints. A thin line of real
  progress lies over the page's top edge while it loads.
- **Back, forward, reload**: swipe, the page's own context menu, or View > Back (⌘[), Forward (⌘]) and Reload Page (⌘R),
  which are enabled only while Web shows.
- **Site contact** starts when Web is first chosen for a bookmark. Behind Details the page is kept, hidden and with its
  media paused, so coming back is instant and in the same place. Choosing another bookmark closes it. Sound never starts
  by itself.
- **Links** open in the tab, `target=_blank` too. Pages cannot open windows without a click. Anything but http/https is
  not loaded. Sign-ins persist (the default website data store).
- **Failures** cover the page with what happened, "Try again", and "Back to page" if one is still there underneath. A file that
  can't be shown offers "Open in browser", as there is no other way to it from there. A crash of the web process and a file that can't be shown are failures; a cancelled load is not.
- **Marks**: the four `mark-*` tokens. Light text gets the token's dark value (translucent, so the page shows through),
  dark text the light value, decided by the page's own text colour, not the app's theme. With a note: the dotted
  `dots-note` underline in `ink-muted`; clicking shows the note as plain text in a system popover. A link inside a
  mark still works as a link.
- **Highlights the server didn't send**, or that aren't on the page, are simply not marked. Reloading asks again. On any
  other page there are no marks.

## Choices
- **`WKWebView` in an `NSViewRepresentable`, not SwiftUI's `WebView`/`WebPage`.** `WebPage` (macOS 27.3 SDK) has no
  setting to stop pages opening windows without a click, reports failures only before a page starts to show, and doesn't
  say which load an event belongs to, which redirects and "Try again" need.
- **CSS Custom Highlight API**, so the page's DOM is never changed. Checked in WebKit: backgrounds, dotted underlines and
  a constructed stylesheet work, also under a strict Content-Security-Policy. It has no hit-testing here, so a click is
  compared with the marked ranges' rectangles.
- **Placement** as in the Electron app: match the quote in the page's visible text with whitespace, quotes, dashes,
  ligatures and case evened out; then ignoring whitespace altogether (blocks join without a space); then by a long
  quote's opening, marking only what agrees. Repeats are settled by the saved offset, corrected by how far the
  unrepeated highlights (or the article's start) sit from theirs, since the live page has text the reader copy lacks.
- **Late text**: a debounced `MutationObserver` for 30 s, extended by scrolling or clicking, with at most 200 passes. The
  wait grows with the cost of a pass. Marking doesn't change the DOM, so it can't set itself off.
- **The bookmark's page** is the saved URL, wherever its redirects land, and what the page itself renames it to with
  `replaceState`. Script redirects count until the reader first clicks or types. Addresses compare without fragment
  (unless it is a `#/` or `#!` route), `www.`, http vs https, or a trailing slash. Elsewhere marks are cleared; back on
  the page they return.

## Security
The script runs in its own `WKContentWorld`, main frame only; its message handler exists only there. Highlights go in as
arguments (id, text, offsets, colour, whether there is a note). Notes themselves stay in the app, as do the API key and
server address. Messages carry the token of the request they answer, and are checked for type and range.
`NSAllowsArbitraryLoadsInWebContent` is added so plain http bookmarks open; the app's own requests stay under strict App
Transport Security. No new entitlement.

## Plan
1. **KarakeepKit** `Web/`: `Bookmark.webURL`, `PageAddress` (same page?), `LinkPolicy`,
   `WebFailure` (from `NSError`); `highlights(forBookmark:)` in `KarakeepAPI` and `Library`. The endpoint returns every
   highlight at once: no paging. Tests for each.
2. **App** `PageMarks.js` and `PageMarks.swift` (arguments, message parsing). Tests in a real `WKWebView` on local HTML:
   repeats, across elements, curly quotes and whitespace, missing, late, replaced, notes, own marks, dark text and light.
3. **App** `WebPage.swift` (`WKWebView` owner and delegate), `WebTab.swift`, `DetailTab.swift`; one small change in
   `DetailView`. Tests: tabs per kind, choice kept, no load on Details, failures, links, redirects, in-page navigation,
   stale results, page closed when left.
4. ATS exception, all tests, Debug build, screenshots of stub data, review.

Tests never touch the network: pages are `loadSimulatedRequest` HTML and failures use a closed local port. Real
redirects, downloads, cookies and a killed web process are tested against a local site when it is running
(`LiveSiteTests`, `apple/README.md`).
