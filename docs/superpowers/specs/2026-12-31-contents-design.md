# Contents, in the PDF reader

Last of the three parts Chait approved on 2026-12-29. Explain and citation cards are merged.

## Why

A paper is read in the order that suits the question, not from page 1. The list shows what the paper holds, one line on what each section says, and takes the reader there. It replaces scrolling to find out.

## What it does

- **Where:** a Contents button in the toolbar while the PDF tab is open, on Mac and iPad; on the Mac also in the View menu. It opens a popover, not a sidebar, and closes when the reader jumps, clicks away or presses Escape.
- **Titles at once,** also offline and without a key: the sections and one level under them, indented, each with its page number. Deeper levels are left out.
- **One line under each title** on what that section says, from Gemini, filled in the first time the list is opened. While it is asked: "Reading the paper…" at the foot of the list. The AI kicker stands once, over the list, as every line is AI; titles are in the paper's own words.
- **Summaries are for sections,** and for the parts under a section only when it has any. References, acknowledgements and the like get a title and no line.
- **You are here:** the section at the top of the pane is marked, and the list opens scrolled to it.
- **A press on a row** goes to that heading, which flashes. Back to page N appears, as after Show in references.
- **Kept:** the lines are kept on the device, by the file's contents, so the second opening asks nothing. Remove key in Settings doesn't remove them; signing out does.
- Since then the lines are also shared between devices: `2026-12-31-shared-lines-design.md`.
- Nothing is asked before Contents is opened. Without a key: titles only, and at the foot "Add your Gemini key to see a line on each section." + Add key.

## Finding the sections

1. The file's own outline, if it has at least three entries that lead into the pages.
2. Otherwise headings in the text: lines numbered in one unbroken order ("1 Introduction", "2.1 Setup", "II. METHODS"), and known ones without a number (Abstract, References). At least three, or it doesn't count.
3. Otherwise there is no Contents button. A wrong list is worse than none.

## The lines

- One request for the whole paper: title, and each section's title and text. Not references, highlights, notes or anything else.
- At most 200,000 characters, some 50,000 tokens, or about 8 US cents at January 2027 prices. Of a longer file each section is cut in proportion, keeping its beginning and its last paragraph.
- At most 20 words each, saying what the section finds or does, not "This section describes…". As sure as the authors are.
- **Checked by the app:** a line whose number isn't in that section's text is left out. So is one for a section that wasn't asked about.

| Situation | At the foot of the list |
| --- | --- |
| No key | "Add your Gemini key to see a line on each section." + Add key |
| Key refused | "Gemini didn't accept your key." + Change key |
| Limit reached | "Gemini's limit is reached. Try again later." + Try again |
| Offline | "Can't reach Gemini. Check your connection." + Try again |
| Anything else | "Couldn't summarise the sections." + Try again |

The note under the key in Settings gains: "The first time you open Contents for a PDF, its text is sent too."

## Approaches

- Chosen: titles from the file, lines by AI in one request.
- One request for each section: starts sooner, but costs more and loses the whole.
- Letting AI find the sections: works on any file, but can invent them.

## Not in this part

Figures and tables in the list, a summary of the whole paper, web pages, searching the list.
