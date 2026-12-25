# Web tab: making highlights and notes

Date: 2026-12-24. Asked for by the owner: "Ability to highlight, assign inline note/comments ... start with webviews ... Keep the
color convention same as Karakeep." Builds on the Web tab and on the PDF tab's highlights and notes. 
Revised the same day after the owner tried it: the page shifting for a note was disliked, and an indicator in the text that opens an
overlay was asked for, even if it means adding an element to the page.

## Approaches
1. **The PDF tab's toolbar and saving, a dot in the page for each note, and the note over the page (chosen).** The dots scroll exactly
   with the words. They are in one element of ours beside the page's body: putting them between the words would move the words, and
   sites that redraw their own text could trip over them.
2. Note cards beside the page, as for PDFs. Built and tried first: the page had to be made narrower, which moved it about.
3. Cards put into the page itself. They would scroll exactly, but the site could read private notes, and could break them.

## What the reader sees
- **Selecting text** shows the toolbar: Karakeep's four colours, and Note. Also in the right-click menu, and as Highlight (⌃⌘H) and
  Add Note (⌃⌘N) in the Edit menu.
- **Notes** are a small dot, ringed in the highlight's colour, at the upper corner where it ends. Resting on the dot or the words shows
  the note over the page; a click opens it there to edit: colours, note, Delete, Save. It goes under the words, or above them where
  there is more room, and never on them. The page doesn't move or narrow, and scrolls as usual with a note open.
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
