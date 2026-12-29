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

Apple's on-device model through the FoundationModels framework (`SystemLanguageModel.default`): no key, no cost, offline. Private Cloud Compute is not usable, as Apple allows it only for App Store apps. The model sits behind one protocol so that another can be added later.

It reads 4,000 to 8,000 tokens depending on the device, so it gets the selection, the text around it, and the title and abstract, cut to fit `contextSize`. An area with an equation is also given as a picture, on version 27 and later.

## When it can't

| Situation | Card |
| --- | --- |
| Device can't run Apple Intelligence | "This device can't run Apple Intelligence, which Explain needs." |
| Turned off (version 26) | "Turn on Apple Intelligence in Settings to use Explain." |
| Still downloading | "Apple Intelligence is still getting ready. Try again later." + Try again |
| Selection too long | "Select a shorter passage to explain." |
| Declined by Apple's safety check | "Apple Intelligence wouldn't explain this passage." |
| Anything else | "Couldn't explain this." + Try again |
| PDF with no text | Explain is not offered, as with highlighting |

## Approaches

- Chosen: the real PDF, with the card where notes open. Keeps layout and highlights.
- A clean web version of the paper: easier, but loses the layout and the PDF highlights.
- A cloud model (own Gemini key): better answers, but needs a key and sends text out. Kept as the fallback if quality is poor.

## Not in this part

Citations, contents, web pages, notes, asking a question of one's own, keeping answers after the app quits, languages other than English.
