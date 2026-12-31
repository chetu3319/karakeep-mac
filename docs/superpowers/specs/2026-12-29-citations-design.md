# Citation cards, in the PDF reader

Second of the three parts Chait approved on 2026-12-29 (Explain is merged; Contents follows after Chait has tried this).

## Why

A reader who meets [12] has to jump to the references, look the paper up elsewhere and find the way back. The card says what the cited paper is and why it is cited here, without leaving the sentence.

## What it does

- **Where:** a click or tap on a citation link that is in the PDF opens the card by it, on Mac and iPad. Other links (sections, figures, equations, websites) do what they do today. A PDF without citation links is unchanged.
- **At once, also offline:** the reference as printed in the paper.
- **A moment later:** title, authors ("First Author and 5 others" past three), year and a short summary.
- **The summary is never written by Gemini.** It is Semantic Scholar's one-sentence summary, or else the first two sentences of the abstract, and the card says which: "Summary from Semantic Scholar" (a link to the paper's page there, which their terms ask for) or "From the abstract". If there is neither: "No summary found."
- **Why it's cited here:** one line by Gemini from the sentences around the citation, under the `violet-ink` AI kicker. Only with a saved key; without one the line is left out and nothing is said about it. If it fails, the line is left out.
- **Keys:** Save to library, Open paper, Show in references. If the paper is in the library already, the first is Open in library.
- **Saving keeps the reader where they are.** The open paper stays open and in place; the key becomes Open in library.
- **Show in references** does what a click on the link does today, and there is a way back: a Back to page N key at the foot of the pane, until it is pressed or another place is jumped to.
- **Closing:** as Explain. One card at a time: opening either closes the other.
- The card has the plain dotted edge of a note, not the AI one, as most of it is not AI. Only the AI line is violet.
- Nothing is asked of anyone before a citation is clicked.

## Finding the paper

1. An arXiv number in the reference: arXiv, through `ArxivService`, and Semantic Scholar for its summary.
2. A DOI in the reference: Semantic Scholar.
3. Otherwise Semantic Scholar's title match on the reference. **A match counts only if its title is in the printed reference** (compared as `PDFText` folds), its first author's family name is printed there before the title (accents folded), and, where both have one, the year is at most one apart (preprints). Showing the wrong paper is worse than showing none.

If nothing counts: the printed reference, "Couldn't find this paper online.", and Show in references. Offline or over the limit: the same with "Can't look this paper up right now." and Try again.

Semantic Scholar is used without a key. That access is shared by everyone, so it can be refused at busy times: two retries, after one and three seconds, then the message. For a reference with an arXiv number, whichever of arXiv and Semantic Scholar answers first fills the card, as arXiv can take ten seconds. Answers are kept in memory until the app quits.

## What leaves the app

- To arXiv and Semantic Scholar: the number, DOI or title of the cited paper. Not which paper is being read.
- To Gemini: the title of the paper being read, the sentences around the citation, and the printed reference.
- To Karakeep: whether an address is saved, and the address when Save to library is pressed.

## Approaches

- Chosen: the links in the file. All 102 in DeepSeek-R1 led to the right one of its 39 references.
- Reading "[12]" from the text: covers more files, but guesses. Later, if it is missed.
- Letting the model find the reference: can invent papers.

## Not in this part

Citations without links, a list of all references, who cites this paper, links on web pages.
