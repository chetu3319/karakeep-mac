# PDF tab: highlights and notes

Date: 2026-12-23. Approved in conversation ("Go ahead and build it into the app"). Builds on the Web tab.
Look: `apple/design/README.md`, components SelectionToolbar and HighlightMarks.

**Why:** mark a passage in a saved PDF and write a note on it, kept in Karakeep like any other highlight.

## Approaches
1. **Karakeep's own highlights, placed by quote (chosen).** Quote, note and colour sync; other clients list them. The API has
   no page or coordinates, so the position is found again from the text.
2. Annotations written into the PDF file. Exact, but Karakeep never lists them and the original is changed.
3. A private store beside Karakeep. Exact, but doesn't sync.

## What the reader sees
- **Details | PDF** for uploaded PDFs, in the same control as Details | Web. One remembered choice covers both ("read it" or
  "details"). The file is first fetched when PDF is chosen, and kept until another bookmark is chosen.
- **PDF**: a `PDFView`, continuous, fit to width, filling the pane under the window toolbar. Pages stay white in dark mode, so
  marks always use the light `mark-*` values there. Loading, failed (Try again), locked and unreadable states.
- **Selecting text** shows the toolbar by the selection: four swatches (one click highlights) and Note (highlights in yellow and
  opens the note). Explain and Ask come with the AI phase. The right-click menu has the same actions, and the menu bar has
  Highlight (⌃⌘H) and Add Note (⌃⌘N).
- **Clicking a mark** opens a popover: its colours (chosen one ringed), the note as an editable field, Delete.
- **Notes**: Save or ⌘↩ saves; closing by clicking away also saves what was typed; Escape discards the change. An emptied note is
  removed. A noted mark has the dotted underline.
- **Saving**: a new mark is a dashed outline until the server confirms, then fills in. A failure says so and offers Try again and
  Discard. Typed text is never lost to a failed save.
- **Not placed**: "1 highlight couldn't be placed" at the bottom opens a list of those quotes and notes. A PDF with no text says
  it can't be highlighted.

## Rules
- `startOffset`/`endOffset` are UTF-16 positions in all pages' text laid end to end (the Electron app's convention; its PDFium
  numbers can differ, so offsets are only a hint). `prefix` and `suffix` are 32 characters each; servers before 0.35 ignore them.
- Placing: the stored offsets if the text there is the quote (and context agrees when stored); otherwise every occurrence of the
  quote, compared loosely (whitespace, case, ligatures, curly quotes, line-end hyphens), best context first, then nearest to the
  old offset. Quotes may cross pages. Not found means not placed, never a guess.
- Page text is read off the main actor from a second `PDFDocument`; only the text comes back.
- Writes belong to the reader model, not to a view's task: leaving the bookmark doesn't cancel one.
- A create whose reply was lost may have worked. Try again first re-reads the bookmark's highlights and adopts a match.
- PATCH sends only what changed. The PDF file is never changed or uploaded.
- Links in a PDF open only for http, https and mailto.
- PDFs over 200 MB are refused with a message.

## Not now
Saved PDF copies of web links, scanned PDFs (OCR), area highlights, search inside the PDF, Explain and Ask, iPad and iPhone.

## Change, 2026-12-24: notes in the margin
Asked for after trying the first build: "move the notes to the side with a line connecting either to the right or left based on
what's nearer. Something to indicate that there is a note associated." This replaces the note popover.

- **Every noted highlight shows its note beside the page**, always, as a small card with a dotted line to the highlight.
- **Side**: the one nearer the highlight, comparing the gaps from its box to the two page edges. A tie, or nearly one, goes right.
- **Line**: carries on from the mark's dotted underline, just below the text, out past the page edge, then to the card. Same
  dots as `dots-note`. It never runs through words. A mark over several lines is joined at the line nearest that side.
- **Room**: the default fit leaves space for cards on the sides that have notes, and none where there are none. Zooming by hand is
  respected. The page doesn't move while a note is open or typed in.
- **Narrow pane, or zoomed in**: where a side has no room for a card, a small note marker sits at the page's edge on the same
  line, and opens the card over the page.
- **Stacking**: cards sit level with their highlight, in reading order, and move down rather than overlap; the line bends to
  follow. Long notes show four lines and an ellipsis, and in full when chosen.
- **Editing in place**: clicking a card or its highlight turns the card into the editor (colours, note, Delete, Save). A highlight
  without a note gets an empty card the same way, gone again if nothing is typed. Saving, Escape, clicking away and failed saves
  work as before.
- Pointing at a card or its highlight strengthens the line, so it is clear which belongs to which.
- **How much room**: beside cards the page keeps 70% of plain fit-to-width or a scale of 0.85, whichever asks less. If both sides
  don't fit, the side with more notes keeps its cards and the other has markers.

## Change, 2026-12-24: dots, and notes in the margin as a choice
After trying dots on web pages the owner said they work "beautifully" and asked how PDFs could follow. Awaiting a try-out.

- **By default** a noted highlight has the web page's dot at its upper end corner. Resting on the dot or the words shows the note over
  the page, a click opens it to edit. No dotted lines, and the page is fitted to the full width whether or not there are notes.
- **Notes Beside the Page** (View menu, ⌃⌘B, right-click menu; remembered) brings the margin cards above, with room made for them.
  Kept because they show every note at once, which suits rereading; the page then moves only when asked to.
- Dots are half as tall as their line, from 7 to 12 points, so they fit between the close-set lines of papers.
- Only drawn on screen: nothing is added to the file.

## Change, 2026-12-24: dark pages in dark mode
Asked for: "Can we have dynamic background to PDF based on the color theme?" The first build put a colour filter over the pages. The
owner found it: "The whole paper look blurry ... In preview, I can use darkmode." Core Animation runs such a filter at half the
screen's resolution. Awaiting a try-out of this second one.

- **PDFKit's own dark mode**, as in Preview: sharp, hues kept, photos left alone. The page is `paper-raised`, the detail pane's colour.
  It is not in the public headers, so the app checks for it and otherwise leaves pages as they are; a test says if a system drops it.
- In light mode pages are as in the file, which is what Preview does. A tint would need the filter.
- **Marks** on a dark page are the theme's translucent ones, drawn by us: PDFKit multiplies its own onto the page, which there shows
  nothing.
- It changes with the system's theme at once. **Original Page Colors** (View menu and right-click menu; remembered, off by default)
  keeps white pages in dark mode.
