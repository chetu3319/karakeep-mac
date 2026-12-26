# Bookmark row

One bookmark in the list: thumbnail, source and date, title, a one-line description, tags.

- Thumbnail 44px, `radius-sm`, shaped as a miniature of the bookmark's object (see Objects): a link's has a ticket notch, a PDF's a folded corner. It shows the image asset; with none, the list's colour.
- Source in `caption` (domain, or `PDF · N pages`), date in `numeral`, title in `headline`, description in `callout`, one line each, cut with an ellipsis.
- Selected row lifts: `paper-raised`, `hairline` border, `key-lip`. No signal colour on selection.
- For PDFs and saved files, replace the description with highlight and note counts.
- Swiped to the left, the row's content slides aside for one square 40pt red `Key` with only the `trash` symbol, its edge on the dotted line's end. The dotted lines never move. A long swipe stops at the key; deleting takes a press.
- Provide: the bookmark; the list loads more as you scroll.
- Don't: show more than three tags; put actions on the row (they go in the context menu and the detail column), except Delete, behind a swipe.
