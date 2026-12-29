# Explain, in the PDF reader

Approved by Chait on 2026-12-29. First of three parts (Explain, then citation cards, then Contents); this covers Explain only.

## Why

Reading a paper is hard because of single sentences, paragraphs and equations. The reader points at one and gets a short answer on the spot. The paper stays what is read: no chat, no sidebar, nothing to type, and the page never moves.

## What it does

- **Where:** Explain in the toolbar over selected PDF text on the Mac (after Note, under a `violet-ink` AI kicker, as the design guide has it), in the right-click menu and the Edit menu; in the selection menu on iPad after Note. PDFs only.
- **The card** opens under the selection, or over it where there is more room, as a note does, with the `dots-ai` edge. The explained words stay marked while it is open.
- **Content:** two or three sentences in plain English. Under a `dots-sub` line, the place in the paper it rests on: "Page 4: “…”", which jumps there. If the quote isn't found in the paper: "Background, not from this paper", with no jump.
- **Keys:** Simpler, Example, Save as note. Pressing a chosen Simpler or Example goes back to the first answer.
- **Save as note** makes a yellow highlight of the selection with the shown explanation as its note, by the same path as any other note (or, on words already highlighted, sets the note only if it has none; otherwise adds the explanation after a blank line).
- **Closing:** Escape, a click elsewhere, a new selection, or another bookmark. Closing cancels what is being written.
- **Hedges stay:** where the authors suspect or suggest, the explanation says so.
- Nothing is asked of the model before the reader presses Explain.

## The model

Gemini, called directly from the app with the reader's own key. Chait chose it on 2026-12-29, after Apple's on-device model gave true and helpful answers to 5 of 8 unseen passages (`../plans/2026-12-29-explain-samples.md`); at least 6 were needed. Gemini takes the same test before the card is built.

- The key is entered once on each device (Settings on the Mac, the account card on iPad), kept in the Keychain apart from the Karakeep key, and sent only to `generativelanguage.googleapis.com`, in the `x-goog-api-key` header, never in an address or a log.
- It gets the selection, up to 6,000 characters each side, and the title and abstract. An area with an equation is also given as a picture. Never notes, highlights, the server's address or the Karakeep key.
- Karakeep's own API can't do this: it only summarises whole bookmarks. A service beside the server could hold one key for all devices later. The model sits behind one protocol for that.

## When it can't

| Situation | Card |
| --- | --- |
| No key yet | "Add your Gemini key to use Explain." + Add key |
| Key refused | "Gemini didn't accept your key." + Change key |
| Limit reached | "Gemini's limit is reached. Try again later." + Try again |
| Offline | "Can't reach Gemini. Check your connection." + Try again |
| Selection too long | "Select a shorter passage to explain." |
| Declined | "Gemini wouldn't explain this passage." |
| Anything else | "Couldn't explain this." + Try again |
| PDF with no text | Explain is not offered, as with highlighting |

## Approaches

- Chosen: the real PDF, with the card where notes open. Keeps layout and highlights.
- A clean web version of the paper: easier, but loses the layout and the PDF highlights.
- Apple's on-device model: free, private and offline, but not accurate enough in the test.

## Not in this part

Citations, contents, web pages, notes, asking a question of one's own, keeping answers after the app quits, languages other than English.
