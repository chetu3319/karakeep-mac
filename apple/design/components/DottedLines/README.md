# Dotted lines

Lines are dotted, and each kind of dot means one thing. Solid lines are left to the system (sidebar, toolbars, list separators it draws).

| Line | Token | Looks like | Means |
| --- | --- | --- | --- |
| Section rule | `dots-section` | 2px round `ink` dots, 6px apart | A new section starts here; a kicker follows |
| Sub rule | `dots-sub` | 1.5px `ink-muted` dots, 4px apart | A sub-section, or the line between bookmark rows |
| Leader | `dots-leader` | 1.5px `ink-muted` dots on the baseline | Read across to the number: date, count, page |
| Note underline | `dots-note` | 2px `ink-muted` dots under the text | This highlight has a note |
| Leader to a note | `dots-note` | The underline carried on, under the words, past the page to the note; `ink` when pointed at or open | This note belongs to that highlight |
| Pending | `dash-pending` | 1.5px `ink-muted` dashes around it | Still saving; turns solid when the server confirms |
| AI | `dots-ai` | 1px `violet` dotted border | Suggested by AI; yours once you confirm it |
| Drop target | `dash-drop` | 1.5px `signal` dashes on `signal-soft` | Let go here |

- In SwiftUI, round dots are `StrokeStyle(lineWidth: size, lineCap: .round, dash: [0, pitch])`; dashes are `dash: [length, gap]`.
- In PDFs, a pending highlight is a `PDFAnnotation` with a dashed `PDFBorder` and no fill, until saved.
- Don't: use dots as decoration with no meaning, mix two kinds on one edge, or dot a line the system draws.
