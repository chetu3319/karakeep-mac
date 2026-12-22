# Phase 1, part 3: Detail view — design and plan (short)

Date: 2026-12-21 · Direction agreed by the owner in chat · Branch: `phase-1/detail-view` off `main-apple`
Follows the three-columns and sidebar designs. Look: `apple/design/README.md`, components Objects, Key, TagChip,
SectionHeader. The owner reviews after this part. Read-only: no editing, no PDF or web reading, no list thumbnails.

Owner's rule since the guide was written: **no stub, notch or serial number on links** ("doesn't earn its place").
Links are clippings or ruled cards, not tickets. Where the guide's Objects page disagrees, this file wins.

## What the owner sees
One scrolling column on `paper-raised`, content at most 680 pt wide, leading, `space8` padding, `space6` between blocks.
Choosing another bookmark starts at the top. In order, leaving out whatever a bookmark does not have:

1. **Picture**: the link's saved image (`imageAssetId`), full column width, height at most 260 pt, cropped to fill,
   `radiusMd`, 1 pt `hairline`. While loading, the same space in `paper-sunk`. If it fails, no picture and no gap.
   Never load `imageUrl` or a favicon. Only "Filling gaps" below contacts any server but Karakeep.
2. **Kind and source**: SF Symbol + kind in `kicker`/`ink-muted`, then " · " and the domain if any.
   ARTICLE `newspaper`, LINK `link`, PDF `doc.richtext`, IMAGE `photo`, FILE `doc`, NOTE `note.text`.
3. **Title**: `displayTitle`, `readingTitle` font, `ink`, selectable, wraps in full. For a text bookmark with no title of
   its own, leave this out (the card below already shows the text).
4. **Keys** (links only, http/https only for opening): "Open original" (`signal` key, `safari`), "Copy link" (plain key,
   `doc.on.doc`; reads "Copied" for 1.5 s). Text bookmarks get "Copy text" alone. PDFs and files get none yet.
5. **The object**, `paper` fill, `hairline` edge, flat 2 pt `key-edge` lip, no tilt, blur or texture:
   - **Article → newspaper clipping.** Top and bottom edges torn (a fixed, gentle zigzag, the same every time; straight
     sides). Masthead: publisher, else domain, serif bold uppercase, centred, 1 line; a double `ink` rule below it.
     Then the published date (kicker, leading) and "By <author>" (serif italic), the description in `reading`, then the
     fact rows.
   - **Other link → ruled card.** As `AccountCardView`: `pink` 2 pt header rule, 24 pt lines in `card-rule`. Header is the
     publisher, else domain, serif semibold 20 pt. The description sits on the lines, then the fact rows.
   - **Text → ruled card** with the whole text on the lines, selectable; `pink` rule above it, no header; SAVED row last.
   - **PDF or file → document**: folded top-right corner; fact rows FILE, SAVED.
   - Fact rows: mono uppercase label (84 pt), value in `body`. URL (1 line, middle truncation, full URL as help text),
     AUTHOR (ruled card only), SAVED (date, "17 Nov 2026" in the system locale). Clipping rows are divided by
     `DottedRule(.sub)`; ruled-card rows sit on the ruled lines.
6. **Sections**, `SectionHeader` (dotted section rule + kicker), numbered 01, 02… over those present:
   - **Summary** (`blue-ink`): `summary` in `reading`.
   - **Note** (`ink-muted`): the bookmark's `note` in `reading`, line breaks kept.
   - **Tags** (`pink-ink`): small keys (dot + name) that wrap onto new lines, dots as in the sidebar. Clicking one shows
     that tag in the sidebar and list; a tag the sidebar does not know is shown but does nothing.
   Text in all three is selectable.

Nothing selected: "Select a bookmark", as today.

## Filling gaps (added at the owner's request)
When Karakeep saved no title, no picture or no site icon for the chosen link, Apple's LinkPresentation looks at the page.
- A saved value always wins, and nothing is written back. LinkPresentation knows only title, picture and icon: author,
  publisher, description and date still come from Karakeep alone.
- Only the chosen link, only http/https, after 300 ms on it. Leaving stops the wait; the limit is 15 s. The site gets no
  API key.
- Kept in the app's caches folder: what was found for 30 days, a failure for an hour.
- All parts appear together, so the column moves at most once. No space is held for a picture, as most pages without a
  saved one have none. Pictures under 320 px wide are left out. If nothing is found, the view stays as it was.
- The icon sits at the trailing end of the card's header line, 20 pt. A favicon Karakeep saved is not drawn.
- `LinkMetadata` (macOS 27) reports its timeout and cancellation only once the site answers, so `LinkDetailsService` has
  its own.

## KarakeepKit
- `LinkContent.datePublished: Date?`; malformed or missing → nil, never a failed page.
- `Bookmark.kind: Kind` (`article, link, pdf, image, file, note`) with `label`, `systemImage`. Article = a link that has a
  non-blank author or a published date. Unknown content → `.file`.
- `KarakeepAPI.assetData(id:) async throws(KarakeepError) -> Data`: GET via the existing `assetRequest`, 2xx only, same
  error mapping, but no JSON content-type check; an HTML reply is `.notKarakeep`. Refuse replies over 30 MB.
- `KeyButtonStyle(prominent: Bool = false)`: `radiusSm`, `hairline`, 2 pt lip (prominent: `signal` fill, `on-signal`
  text, lip from the guide's `key-lip-signal`). Pressed: no lip, 2 pt down over 80 ms; no movement under Reduce Motion.
- `SectionHeader` gains `color: Color = .kk.inkMuted`.
- Torn-edge and folded-corner shapes in `Theme/`. Share the ruled-card background with `AccountCardView` instead of copying.
- `Library`: `func assetData(id:)` passthrough, and `func showTag(id:)` (selects it only if it is in `tags`).

## App
`DetailView` replaces `DetailPlaceholderView`; split views by object. `AssetImage`: loads by asset id in a `.task(id:)`,
decodes off the main actor with ImageIO downsampled to 1400 px, small in-memory `NSCache`; a stale result never shows for
another bookmark. Preview data: one bookmark of each kind, one with everything, one with a very long title and note.

## Tests
Package: `datePublished` valid, malformed, missing; `kind` for each case incl. blank author; `assetData` success, 401, 404,
HTML reply, and that the request is a GET with the bearer header; `showTag` known and unknown; torn edge stays in bounds
and is the same each time. Hosted: `DetailView` for every preview bookmark lays out at 400 and 900 pt with content no wider
than the column; choosing a bookmark with a picture asks for that asset once.

## Constraints
GET only. Tests never touch the network. Never read `.env.local`; no API key in any output. No screen capture. No
third-party packages. Swift 6 strict concurrency. The package still builds for iOS. Text sizes follow the system.
