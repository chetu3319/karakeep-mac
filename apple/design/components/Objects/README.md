# Objects

Every bookmark is shown as a tangible object, chosen by what it is. The detail column shows the full object; list rows show its miniature as the thumbnail.

| Bookmark | Object | What makes it that object |
| --- | --- | --- |
| Link | Ticket | Perforated stub on the right (`dots-sub` running down, half-round notches top and bottom), stub in the list's `*-soft` colour with a serial number |
| PDF or file | Document | Folded top-right corner; sheets behind it when it has more than one page |
| Note (text bookmark) | Index card | A `pink` header rule and `card-rule` lines every 24pt; the text sits on the lines |
| Image | Print | A thick `paper-raised` border, wider at the bottom, with a mono caption |

- Every object: `paper` fill on the `paper-raised` detail column, `hairline` border, `key-lip`, `radius-md`. No tilt, no texture, no blurred shadow.
- The facts on an object are a printed form: mono uppercase labels (URL, SOURCE, SAVED, LIST) on the left, values on the right, `dots-sub` between rows. Values you can change open system controls (the List field is a system menu).
- A ticket's serial number is the first four characters of the bookmark's id, uppercased: real, stable, and the same on every device.
- Title in `reading-title` style at 20pt (New York); source in `kicker` style.
- Above each object, a kicker names its kind with its SF Symbol: LINK, PDF, NOTE, IMAGE.
- In SwiftUI each object is a custom `Shape` (ticket with notches, folded-corner sheet) filled and stroked with tokens.
- Don't: invent objects for kinds Karakeep doesn't have, or add decoration that carries no fact.
