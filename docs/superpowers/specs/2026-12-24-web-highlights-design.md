# Web tab: making highlights and notes

Date: 2026-12-24. Asked for by the owner: "Ability to highlight, assign inline note/comments ... start with webviews ... Keep the
color convention same as Karakeep." Builds on the Web tab and on the PDF tab's highlights and notes. Not yet tried by the owner.

## Approaches
1. **The PDF tab's toolbar, note cards and saving, over the live page (chosen).** One way to highlight everywhere, and the page's
   DOM stays untouched. The page is drawn in another process, so cards follow a scroll a frame or so late.
2. Cards put into the page itself. They would scroll exactly, but the site could read private notes, and could break them.
3. A popover on each noted mark, as the Web tab had. Simple, but notes stay hidden, which the owner turned down for PDFs.

## What the reader sees
- **Selecting text** shows the toolbar: Karakeep's four colours, and Note. Also in the right-click menu, and as Highlight (⌃⌘H) and
  Add Note (⌃⌘N) in the Edit menu.
- **Notes** are cards beside the page on the side nearer their words, joined by dots. Clicking a mark or card edits it in place:
  colours, note, Delete, Save. The page is made narrower for the cards, in its own background colour, but not under 520 points: then a
  marker at the edge opens the note over the page. The page holds its place when it makes room, and doesn't move while a note is open.
- **Saving**: dashes and no colour until the server has it. A failure offers Try again and Discard, and outlives the tab.
- **Only on the bookmark's own page.** Pages reached by a link offer nothing, as the highlight would belong to another address.
- Links and buttons in a mark still work as such.

## Rules
- The saved quote is the text as the page has it, with 32 characters either side. Offsets count from the start of the article, as near as
  the live page can come to Karakeep's reader copy; Karakeep 0.35 and later finds the quote by its text and surroundings.
- Repeats are told apart by their surroundings, then by the place they were made (while that page is open), then by offset.
- Notes never go into the page's process; the script learns only whether there is one. What it sends back is checked.
- `HighlightKeeper` holds the marks and saving for both tabs; `PDFReader` and `WebReader` add what is particular to each.

## Not now
A list of highlights that aren't on the page any more, text inside frames and web components, Explain and Ask.
