# Highlight

Karakeep stores four highlight colours: yellow, red, green, blue. They map to `mark-yellow`, `mark-red`, `mark-green`, `mark-blue`. Yellow is the default.

- Text on a mark stays `ink` in both themes; in dark the marks are translucent so the page shows through.
- On a web page or in a PDF, a highlight with a note has a small ink dot, ringed in its colour, at its upper end corner. Pointing shows the note over the page; a click opens it to edit. The page never moves or narrows for a note.
- With Notes Beside the Page on, a PDF's noted highlights get a dotted underline (`dots-note`) instead. Each note shows beside the text, joined by the same dots, or behind a marker where there is no room.
- A highlight that is still saving has no fill and a dashed outline (`dash-pending`); it fills in once the server confirms. If saving fails, it says so. A web page can only have the dashes above and below the words.
- In PDFs, use PDFKit's own highlight annotations, coloured with the light tokens. On a dark page those would not show, so the dark tokens are laid over the words. On web pages, the injected script paints the same colours.
- Reading text is `reading` (New York, 17/27) in the reader view; PDFs and live pages keep their own type.
- Don't: add colours beyond the four. The server rejects them.
