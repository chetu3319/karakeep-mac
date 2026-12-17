# Sidebar item

The sidebar is a system `List` with the sidebar style: system material, system selection (tinted by the accent, `signal`), system disclosure, drag and drop and keyboard navigation. What we add is inside each row.

- A list row: its SF Symbol in a coloured 20pt tile (the list's own colour) and its count in `numeral`.
- A tag row: a 6pt coloured dot and the count.
- Sections are the system's sidebar sections, titled in our `kicker` style: `01 · Library` (all, favourites, highlights, archive), `02 · Lists`, `03 · Tags`.
- Lists nest with the system's disclosure triangles.
- `signal` tile is reserved for All bookmarks.
- Provide: name, icon, colour, count, children.
- Don't: draw your own selection, background or hover state.
