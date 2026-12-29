Karakeep for Mac, iPad and iPhone is a quiet reading tool with one loud colour. It is built from Apple's own design system first: system controls, materials, text styles and behaviours wherever Apple has them. Character lives in the content we draw ourselves: bookmarks drawn as tangible objects (a link is a ticket, a PDF a document), a warm paper ground for reading, sections made from type, a Braun-orange `signal` as the app's accent, a small set of bright colours used with purpose, and Dieter Rams' restraint.

## Native first

For every piece of interface, take the first of these that works:

1. **Apple's control, unchanged.** Window, sidebar, toolbar, search field, menus, context menus, sheets, alerts, Settings, segmented pickers, toggles, share sheet, PDFKit's viewer, WebKit's view.
2. **Apple's control, tinted.** The same control with our accent (`signal`), our SF Symbols and our labels. Standard button styles (`.bordered`, `.borderedProminent`) are this.
3. **Our own, built on Apple's parts.** Only where Apple has no equivalent: the bookmark objects, the reading surface, section headers, list tiles, tag dots, highlight colours, the Mac selection toolbar. These still use system fonts, SF Symbols, Dynamic Type and accessibility.

| Part | Use | Ours on top |
| --- | --- | --- |
| Window, columns | `NavigationSplitView` | `paper` behind the list and detail content |
| Sidebar | `List` with `.sidebar` style, system material and selection | Coloured tiles, tag dots, counts in `numeral` |
| Toolbar, title bar | System toolbar and its Liquid Glass | Nothing |
| Search | `.searchable` | Nothing |
| Buttons | System button styles, tinted `signal` | `Key` for every button in content we draw: the reading surface, notes, empty and error states, sign-in, and our own sheets |
| Choices | `Picker` (segmented, menu), `Toggle` | Nothing |
| Menus, popovers, sheets, alerts | System | Nothing, except that a sheet about a bookmark (Add a bookmark) is laid out as its Details page, from the same parts |
| PDFs | PDFKit `PDFView` and highlight annotations | `mark-*` colours |
| Selection actions | iPad and iPhone: the system edit menu with our actions added. Mac: our selection toolbar (macOS has no system one) | Highlight colours, Note, Explain, Ask… |
| Text | System text styles with Dynamic Type | New York for reading, SF Mono for kickers |
| Light, dark, contrast | Follow the system, including Increase Contrast and Reduce Transparency | Our tokens have light and dark values |

If a custom piece would fight a system behaviour (keyboard focus, VoiceOver, drag and drop, window resizing, Stage Manager), use the system piece instead.

## Principles

Rams' ten principles, as rules for this app.

1. **Innovative.** Use what the platform already does well: system controls and materials, PDFKit, WebKit, SF Symbols, system text. Build only what Apple doesn't provide (see Native first).
2. **Useful.** Every screen serves reading, marking or finding. Settings and admin stay in the Karakeep web app.
3. **Aesthetic.** Soft green `ground`, plain `paper`, crisp `ink`, one `signal`. Bright colours only on small things: tiles, dots, kickers.
4. **Understandable.** Controls look and behave the way people already know from every other Apple app. Our own pieces follow the same logic: raised means press it.
5. **Unobtrusive.** The bookmark's content is the loudest thing on screen. System chrome stays system; our own chrome uses `ink-muted` and `hairline`.
6. **Honest.** Show real state: sync progress, a failed save, a highlight that couldn't be placed. Never fake progress or hide an error.
7. **Long-lasting.** Follow Apple's current design language where Apple draws it (toolbars, sidebars and controls get the system's Liquid Glass), so the app ages with the platform. On the reading surface we draw, add no trends of our own: no gradients, no glass over content, no blurred shadows except on things that float.
8. **Thorough down to the last detail.** Numbers in `numeral` with tabular figures, true ellipses (…), aligned baselines, and every state designed (empty, loading, error, offline).
9. **Environmentally friendly.** Light on the machine: native views, cached thumbnails, no background polling while hidden.
10. **As little design as possible.** If a rule, a border or a colour can go, take it out.

## Voice

- Plain, short, sentence case. "Open original", not "Open Original" or "OPEN".
- Verb first on keys: "Add tag", "Ask…", "Read".
- Talk to the reader as "you"; the app never says "I" or "we".
- No exclamation marks, no emoji, no jokes in errors. Say what happened and what to do: "Couldn't reach your server. Check the address in Settings."
- Numbers are facts: "12 highlights", "24 pages", "Nov 18".

## Colour

- Ground: a soft gradient of `ground-1` (mint), `ground-2` (lime) and `ground-3` (teal) with a light film grain, one for the whole window. It is behind the bookmark list and shows round the page (`Ground` in the app). It belongs behind lists and round things, never behind long reading. With Increase Contrast it is plain `paper`.
- The page is a solid sheet on the ground: `paper-raised`, `radius-page` corners. It mirrors the sidebar: on the iPad both float with the same top and bottom edge, on the Mac both fill the window's edge. Everything you read is on it.
- One line of buttons across the window: the sidebar's, the list's (search and +) and the page's are centred on it. On a panel they lie bare; on the ground they are the system's glass. What scrolls on the iPad's page fades out before it reaches them.
- Under it, the first line of all three columns is level: the sidebar's first row, the list's title, the page's source.
- Frosted: the chosen row is a pane the ground shows through, out of focus and without its grain. On the iPad the sidebar's chosen row is the same pane, with `ink` words; the Mac's sidebar keeps the system's. In the dark the pane is lifted by light (`ink` at 12%) and has an `ink` edge at 45%, as paper there is as dark as the ground.
- `paper` for cards and Settings; `paper-raised` for the detail and reader content; `paper-sunk` for wells we draw ourselves. The sidebar and toolbar keep the system material.
- Text inside system controls uses the system's label colours. `ink` and `ink-muted` are for text on our paper surfaces.
- Text: `ink` for everything you read; `ink-muted` for metadata and placeholders. Both hold at least 4.5:1 on all three papers in both themes, and on the three ground colours.
- `signal` is the one deep green and the app's accent colour, so the system tints selection, prominent buttons and focus rings with it. Beyond that, use it for at most one prominent button per view and the period after a display title. Text on it is `on-signal`.
- The bright set (`blue`, `green`, `yellow`, `pink`, `violet`) fills tiles, tag dots and the cover. Glyphs on them use `on-tile`, except yellow, which uses `on-yellow`. As text, use the matching `*-ink` token, which holds 4.5:1 on paper.
- Each colour has a job, kept the same everywhere: `blue` summaries and info, `yellow` highlights and favourites, `green` lists, `pink` tags, `violet` AI.
- Highlights use only `mark-yellow`, `mark-red`, `mark-green`, `mark-blue`: Karakeep stores exactly these four.
- `red` fills only the key that deletes a bookmark for good.
- Dark theme is deep green graphite, not black. `signal` brightens and its text turns dark (`on-signal`).
- Focus rings are the system's, tinted by the accent (`signal`: 5.7:1 on `paper` light, 8.4:1 dark).

## Type and sections

- Three families, all Apple's own: SF Pro (`sans`) for the interface, New York (`serif`) for what you read, SF Mono (`mono`) for labels and numbers. In SwiftUI: `.default`, `.serif` and `.monospaced` font designs. Never ship a web font.
- What the reader adds to a bookmark (note, tags, and lists if there are any) always has its section on the Details page, with a small `Key` to change it. A bookmark that is a note is edited on its own card, so it has a note section only if it came with one. Other sections show only when there is something in them.
- A section is a dotted rule (`dots-section`), then a `kicker` ("01 · SUMMARY"), then a `title` or the content itself. This is the poster grid from Rams' ten principles: the type does the dividing.
- Number sections in reading order within a column. Colour the kicker by its job (see Colour).
- One `display` title per window, ending in a `signal` period: "Library.", "All.", "Research.".
- Each style maps to a system text style so Dynamic Type and the Mac's text size setting work: `display` → `.largeTitle`, `title` → `.title2`, `headline` → `.headline`, `body` → `.body`, `callout` → `.callout`, `caption` and `kicker` → `.caption`, `reading` → `.body` in New York, scaled up. The pixel sizes in this guide are the Mac reference; the system style wins where they differ.
- Bookmark titles in the detail and reader views use `reading-title`; the reader view's body uses `reading` at 17/27.

## Flat skeuomorphism

Applies only to pieces we draw ourselves (Native first, step 3). System controls keep the system's look.

- **Raised** (press it): `paper-raised`, `hairline` border, a solid 2px lip (`key-lip`). Tag keys, and `Key` buttons inside the reading surface and empty states.
- **Pressed** (it's on): no lip, moved down 2px.
- **Sunk** (type or choose here): `paper-sunk` with the inset `well` shadow, only for inputs we draw on the reading surface. Search and segmented choices are the system's.
- **Floating** (over the content): `float`, the only soft shadow. Only the Mac selection toolbar; menus and popovers are the system's.
- The motifs are Braun's: keys like the ET66 calculator, the dot grille of the T3 radio, a round dial. Use the dot grille (dots at `space-4` pitch) on empty states and the sign-in screen. Never put it behind text. The empty page has it as a round loudspeaker, over its words and a key.

## Objects

Your library is a collection of tangible things. Each bookmark is drawn as the object it is, in the detail column at full size.

- **Link → ticket.** A perforated stub on the right, with half-round notches, in the list's `*-soft` colour. The stub carries a serial number (the first four characters of the bookmark's id), the save date and the list.
- **PDF or file → document.** A folded top-right corner, with sheets stacked behind it when it has more than one page.
- **Note → index card.** A `pink` header rule and `card-rule` lines every 24pt, the text sitting on them.
- **Image → print.** A thick `paper-raised` border, wider at the bottom, with a mono caption.
- The facts on an object read like a printed form: mono uppercase labels (URL, SOURCE, SAVED, LIST), values beside them, `dots-sub` between rows. Values you can change open system controls.
- A kicker with the kind's SF Symbol sits above each object: LINK, PDF, NOTE, IMAGE.
- Objects are flat: `paper-raised` tinted by the ground and its grain, `hairline` edge, `key-lip`. No tilt or blur. Every detail on them is a real fact.

## Dotted lines

Every line we draw is dotted or dashed, and each kind means one thing. Lines the system draws (sidebar, toolbar, its list separators) stay as they are.

- `dots-section`: 2px round `ink` dots at a 6px pitch. Above every section.
- `dots-sub`: 1.5px `ink-muted` dots at a 4px pitch. Sub-sections and the line between bookmark rows.
- `dots-leader`: dots from a label across to its number (Saved …… Nov 17, a quote …… p. 12).
- `dots-note`: a dotted underline under a highlight that has a note.
- `dash-pending`: a dashed outline around a highlight or bookmark that is still saving. It turns solid when the server confirms, so the screen never claims a save that hasn't happened.
- `dots-ai`: a dotted `violet` border around anything AI suggested (tags, a summary) until you confirm it.
- `dash-drop`: a dashed `signal` border on `signal-soft` while something is dragged over a drop target.
- Round dots start and end exactly on the edges of what is above them: the pitch gives a little.
- The dots echo the Braun speaker grille. Never use them as pure decoration.

## Space, radius and layout

- Every row in the bookmark list says under its title where it is from (its site) or what it is (NOTE, IMAGE, PDF, or a file's type).
- With the largest text (the accessibility sizes) counts go under their names, rows drop their pictures, and marks grow with the words.
- Spacing steps: `space-1` 4, `space-2` 8, `space-3` 12, `space-4` 16, `space-6` 24, `space-8` 32, `space-12` 48. Use nothing in between.
- Radius: `radius-sm` 6 for keys, wells, tiles and thumbnails; `radius-md` 10 for rows and the toolbar; `radius-lg` 14 for sheets and panels; `radius-page` 20 for the page on the ground; `radius-pill` only for dots and swatches.
- Mac window: a system `NavigationSplitView`. Sidebar about 220pt in the system material, always open unless a page is expanded, list about 320pt on the ground, detail fills the rest as the page on it. The system draws the column dividers, toolbar and traffic lights. Rows in the bookmark list are divided by `dots-sub` instead of the system separator.
- Detail and reader text never runs wider than 680pt.
- A bookmark with a picture (a link's own, an image, or a PDF's first page) shows it in the list as a square at the end of its row, as tall as the row's words, with `radius-sm` corners and a `hairline` edge. `paper-sunk` holds its place while it loads. Without a picture the words have the whole row; nothing is drawn in its stead.
- Highlights have the last section on a bookmark's Details page, in `yellow-ink`: the quote in `reading` beside its bar, then its note in `callout` with a small `Key` to change it.
- A highlight in the list of all of them is its quote in `reading`, beside a 4pt bar of its `mark-*` colour, then its note, then where it is from and when.

## Motion

- System controls, sheets, popovers and navigation use the system's own animations.
- Our keys move 2px down when pressed, in 80ms.
- A new highlight fades its colour in over 150ms; going to a highlight or a citation puts it a little above the middle at once, and shows it a shade darker for a moment.
- With Reduce Motion on, nothing moves: keys change lip only, highlights appear at once.

## Iconography

- SF Symbols only, at the weight of the text beside them. No custom icon set.
- Lists show their symbol in a 20pt tile of the list's colour (`on-tile` glyph). Tags show a 6pt dot.
- The previews in this guide use simple drawn stand-ins for SF Symbols, which can't be shown in a web page.
- The app icon is a bookmark with a hole where a note's dot would be: `paper` on `signal`, and `signal` on `paper-raised` in dark mode. It is one flat shape, so that it reads at 16px and in the system's tinted and clear styles. It is `Karakeep/AppIcon.icon`; open it in Icon Composer to change it.
- There is no other logo. Set the name in plain `sans` bold.

## Building it in SwiftUI

- Each colour token becomes a colour set in the asset catalogue with the same name and a light and dark value.
- Each type style becomes a `Font` extension (`.kkHeadline`, `.kkKicker`…), with kickers uppercased in code and tracked 0.08em.
- Start every screen from system views: `NavigationSplitView`, `List`, `.searchable`, `.toolbar`, `Picker`, `Menu`, `.sheet`, `.contextMenu`, `ShareLink`. Restyle only through tint, fonts and backgrounds.
- Our own pieces (section header, tile, tag, `Key` style, Mac selection toolbar) are each one reusable view or style, shared by Mac, iPad and iPhone.
- On iPad and iPhone, add Highlight, Note, Explain and Ask… to the system edit menu (`UIEditMenuInteraction`) rather than drawing a toolbar.
- PDF highlights are `PDFAnnotation`s of subtype highlight, coloured with the `mark-*` tokens. Web highlights use the same values in the injected stylesheet.
- Set the app's accent colour to `signal`, so system controls and focus rings follow it.
