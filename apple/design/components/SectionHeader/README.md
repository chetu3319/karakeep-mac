# Section header

Divides a column into sections with type alone: a dotted rule (`dots-section`), a `kicker` label, then a `title`. No boxes, no background fills.

- Provide: the section number (two digits), one word for the kicker, a short title.
- Number sections in reading order (`01`, `02`…) inside one column; restart per column.
- Colour the kicker with one `*-ink` token per section kind and keep it the same everywhere: `blue-ink` summary and info, `yellow-ink` highlights, `green-ink` lists and organising, `pink-ink` tags, `violet-ink` AI.
- Use `display` once per window for the column title, ending in a `signal` period.
- Use the fine dotted rule (`dots-sub`, class `sub`) for sub-sections inside a section.
- Don't: put a section inside a card, underline titles, or use more than one display title per window.
