# Add a link

Asked for by the owner on 2026-12-24: "an ability to add new link to save". Read as: from inside the Mac app, into the signed-in
Karakeep library. Not part of this: saving from other apps or browsers (a share extension), notes and files, tags while adding.

## What it is like

- **+** in the toolbar over the bookmark list, and **File ▸ Add Link…** (⌘N), open a small sheet.
- The sheet has the link and which list to put it in. The list starts as the one being looked at, or None. Smart lists are left
  out: Karakeep fills those itself.
- `example.com/page` is taken as `https://example.com/page`. Only http and https; Add is off until the text is a link.
- Return adds. The sheet stays, with a spinner, until the server confirms; then it closes and the new bookmark is chosen, at the
  top of the list. If the list on screen would not show it (a tag, another list), the app goes to the list it was put in, or All.
- The title, picture and tags appear by themselves once Karakeep has read the page.
- A link that is already saved is not saved twice: the bookmark there is chosen, and "Already in your library." shows for a few
  seconds over the list.
- A failure keeps the sheet open with what was typed and says what happened. If the link was saved but could not be put in the list,
  it says just that, and trying again does only what is left.

The clipboard is not read when the sheet opens: macOS asks the person about that each time. ⌘V in the field does it.

## Approaches

1. **A sheet with link and list** (chosen). System controls, has room for a slow server and an error.
2. A popover on the + button. Lighter, but it closes on a stray click, losing what was typed, and has nothing to point at when the
   toolbar is too narrow for the button.
3. A field always over the list. One click less, but always there for something done now and then.

## The server (upstream source, checked 2026-12-24)

- `POST /api/v1/bookmarks` with `{"type":"link","url":…}` gives the bookmark, 201 if new. If the link is there already it gives that one
  with 200 and `alreadyExists: true`; newer servers also unarchive it and move it to the top. Its title and note stay.
- `PUT /api/v1/lists/{list}/bookmarks/{bookmark}` gives 204 with no body or content type.
- A new link has `crawlStatus` and `taggingStatus` "pending". A link to a PDF turns into a PDF bookmark.

## Parts

KarakeepKit:

- `LinkAddress.url(from: String) -> URL?` (Web/): trims, adds `https://` unless it starts with `scheme://`, and gives nil unless `LinkPolicy.isWeb`,
  there is no white space inside, and the host has a dot, or is `localhost` or an IP address. Without a scheme, one with a user name
  (`mailto:a@b.com`, `a@b.com`) is nil too.
- `KarakeepAPI.addLink(_ url: URL) -> AddedBookmark` (`bookmark`, `alreadyExisted`) and `addBookmark(id:, toList:)`, with 501 defaults in
  the protocol extension like the others. The 204 must not be refused for having no JSON.
- `Bookmark.taggingStatus: String?`, leniently decoded. `isBeingRead` moves out of `Papers.swift`, internal.
- `Library.add(_ url: URL, to list: BookmarkList.ID?) async throws(AddFailure)`, where `AddFailure` is `.link(KarakeepError)` or
  `.list(KarakeepError)`, with a `message`. `.unauthorized` reads "This API key isn't allowed to add links."
  - Shows the bookmark: put at the top of `bookmarks` (its old copy removed) when the selection is `.all`, or the list it was put in;
    otherwise `selection` changes to that list or `.all`. Then `selectedBookmarkID` is set.
  - `added: Bookmark?` holds the newest one. `selectedBookmark` falls back on it, so the detail shows while the list loads, or if the
    server left an old bookmark far down. `replace` updates it too.
  - When the selection did not change, the library reloads without holding up the sheet, so totals are the server's and a load that
    was already running cannot bring back the list without it. (A changed selection is loaded by the view.)
  - On `.list` failure the bookmark is saved: it is shown as if no list had been chosen only if the selection is `.all`; the selection does
    not move under the open sheet. Trying again sends both requests again, which the server's own check makes safe.
- After adding, the bookmark is asked for again after 1, 2, 3, 5, 8, 13, 20, 30 and 40 s until neither status is pending, each answer put
  in place by `replace`. The delays are injectable for tests. Failures are passed over. It ends early if the `Library` is gone (hold it
  weakly between waits). When it ends, tags are fetched again if the bookmark has one the sidebar lacks, and `papers.look(up:)` runs if
  the bookmark is still chosen, as a paper's details could not be saved while Karakeep was reading the page.
- `Library.alreadySaved: Bookmark.ID?`, set when the link was there before, cleared by the next add, a change of selected bookmark or
  selection, or after 6 s.
- `Library.manualLists`: `(list, depth)` in the sidebar's order, without smart ones (`type != "manual"`).

App:

- `AddLinkSheet.swift`: system controls in the manner of `SignInView` (kickers as labels, `Metrics`), width 440, Cancel (Esc) and Add
  (Return, prominent, `signal`). Fields are off while adding; Cancel stays on and cancels the request.
- `LibraryView` owns whether the sheet is open. `+` is a `ToolbarItem` on the list column. `AddLinkCommands` replaces `.newItem`, by a
  `focusedSceneValue`, off when signed out.
- `BookmarkListView` shows "Already in your library." under the title in `.kk.caption`, `inkMuted`, announced to VoiceOver.
- `PreviewAPI` accepts links, and there are previews of the sheet, light, dark and with an error.
- `apple/README.md`: a short section, and links in the list of what the app writes.
- `DetailView` always has a toolbar item: with none there, macOS moves the list's + to the far side of the window.

## The sheet, second version (2026-12-24)

The owner found the first sheet "too simple" and asked for an upright one, with a big link box in the middle, the page's title and icon
at the top once a link is pasted, a nice list dropdown, and two buttons, Save and Cancel. This replaces the look described above.

- 380 pt wide and taller than wide, on `paper`. Top: the site's icon on the Details page's tile, the title in New York, the site as a kicker.
  This part has a fixed height, so nothing moves when the page answers. Before a link: "Add a link".
- Middle: a `paper-sunk` well, 136 pt high, with the link centred and wrapped. The system has no field like it, which is when the guide
  allows our own. `signal` ring while typing.
- The list is a system menu opened by a raised row: LIST in `green-ink` (green is for lists), then the list's emoji and name.
- Save and Cancel are system buttons of equal width; only Save has `signal`.
- Title and icon come from `LinkDetailsService` (arXiv's API for a paper), so the Details page has them at once after saving. A pasted link is
  looked up at once, a typed one after 0.9 s, so half-typed addresses are not contacted. They are not sent to Karakeep, which reads the page itself.
  Without an answer the site's name stands in, with "No title found", and saving works all the same.

## The sheet, third version (2026-12-24)

The owner: the app has its own style of button and a pill is not one of them; every choice must be rational and fit the app, "rather than being
a one off item". So the sheet is a Details page being made, and nothing in it is drawn only for it:

| Part | Is | Because |
| --- | --- | --- |
| Ground, margins, left edge | `paper-raised`, 32 pt | The Details page's |
| Icon, site, facts | `SourceHeading`, which the Details page's source line also uses | The same bookmark a moment later |
| Title | `readingTitle`, three lines kept free | The same title in the same place; nothing moves when it arrives |
| Link and list | The torn clipping | It is what a link is drawn as |
| Link field | The `paper-sunk` well a PDF note is written in, 120 pt high, radius 6, no ring of our own | The app has one kind of large field |
| List | A fact row whose value is a small key, opening the system menu | The guide: facts you can change open system controls; tags are small keys |
| Cancel, Save | `KeyButtonStyle`, Save in `signal` | The Details page's keys. Cancel is first at the owner's request, and so is the key that backs out everywhere else |

Dropped from the second version: pill buttons, centred text, the 10 pt radius on wells, the raised full-width row, the orange ring and the inner shadow.
Lookup and saving are unchanged.
