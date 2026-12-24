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
