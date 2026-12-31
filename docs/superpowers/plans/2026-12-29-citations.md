# Citation Cards Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans, natively in one session. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Click a citation in a PDF and see what that paper is, why it is cited here, and save it, on Mac and iPad.

**Architecture:** `KarakeepKit/Citations/` holds what needs no screen: splitting the reference list, reading a reference, looking the paper up, and judging a match. `PDFReader` owns one `CitationLookup` beside its `Explainer`. The card reuses `ExplainPlace` and the placing, marking and closing that Explain uses; share the code rather than copy it.

**Tech Stack:** Swift, SwiftUI, PDFKit, URLSession. No third-party packages.

**Spec:** `docs/superpowers/specs/2026-12-29-citations-design.md`

## Global Constraints

- Those of `2026-12-29-explain.md` hold here too: platforms, design guide, no pill buttons, copy exactly as in the spec, no network and no key in tests, no key in code or logs.
- Requests to arXiv and Semantic Scholar name nobody: no email, name or server address in them or in their User-Agent.
- Check Semantic Scholar's addresses and field names in its own documentation or with a real reply before writing against them.

## Review Focus

- A title match on a different paper with a similar title: not shown. (Task 2)
- A reference that runs over a column or page: whole, and without the next one. (Task 1)
- "[3, 5]" and "(Smith et al., 2020; Lee, 2021)": each link opens its own reference; a link in two parts over a line break is one. (Task 1)
- Another citation clicked, or the card closed, while the first is looked up: the late answer never appears. (Task 3)
- Saving: the paper being read stays open where it was, in every sidebar selection and during a search. (Task 3)

---

### Task 1: From a link to its reference

**Files:** `KarakeepKit/Citations/ReferenceList.swift`, `Karakeep/PDFCitations.swift`, tests.

**Interfaces — produces:** `struct Citation: Sendable, Equatable { let spans: [PageSpan]; let reference: String; let destination: Destination }` with `Destination(page: Int, x: Double, y: Double)`; `PDFCitations.citation(for: PDFAnnotation, in: PDFDocument, text: PDFText) -> Citation?`

- [x] What is a citation: the link's destination name begins with "cite." (read with `CGPDFDocument`, as PDFKit doesn't tell it), or, where it has no name, it leads into the list under the last "References" or "Bibliography" heading. Anything else is not one, and its click is left to PDFKit.
- [x] The reference runs from its destination to the next reference's, in reading order; the last one ends at the next heading, or after 1,000 characters.
- [x] Failing tests on small PDFs made in the test: numbered and author-year; two columns; over a page break; an uncited reference between two cited ones; a section link; a website link; a link in two parts.
- [x] Try it on the PDFs of five published papers of different kinds and count: links, references right, references wrong. Record it in `2026-12-29-citations-samples.md`. None may be cut into the next reference on at least four of the five; otherwise stop and report.

### Task 2: Looking the paper up (KarakeepKit)

**Files:** `KarakeepKit/Citations/{Reference,CitedPaper,CitedPapers}.swift`, tests with `StubURLProtocol`.

**Interfaces — produces:** `struct Reference { let text: String; let arxiv: ArxivID?; let doi: String?; let year: Int? }`; `struct CitedPaper: Sendable, Equatable { title, authors: [String], year: Int?, summary: Summary?, address: URL, semanticScholar: URL? }` with `enum Summary { case semanticScholar(String), abstract(String) }`; `protocol CitedPaperFinding { func paper(for: Reference) async throws(LookupError) -> CitedPaper? }`, `enum LookupError { case unavailable }`

- [x] Failing tests: arXiv numbers old and new, with and without "arXiv:"; a DOI with a full stop after it; the order in the spec; a wrong title match gives nil; a year two apart gives nil; a 429 is tried once more after a second (with an injected pause), then `unavailable`; no summary but an abstract; neither; the second time asks nothing.
- [x] `address` is arXiv's abstract page, else the DOI's, else Semantic Scholar's page. It is what Open paper opens and Save to library saves.
- [x] Implement, then look up 20 references of the five papers for real and record right, wrong and not found. None may be wrong; otherwise stop and report.

### Task 3: The card's state, and saving

**Files:** `Karakeep/CitationLookup.swift`, `Library.swift`, `KarakeepClient.swift`, tests.

- [x] `CitationLookup`: open, close, retry, save, and a turn number for late answers, as `Explainer` has.
- [x] Whether it is in the library: ask Karakeep for the address (look in its API for a check of one; for arXiv try the abstract and PDF addresses). If that fails, offer Save to library.
- [x] `Library.addQuietly(_ url: URL) async throws(AddFailure) -> Bookmark`: saves and shows it in the list where it belongs, but changes neither the selection, the search nor the open bookmark. `add` does change them, so it won't do. Failing tests first, for All, a list, a tag and a search.
- [x] Failed save: "Couldn't save this paper." and Try again, in the card.

### Task 4: Why it's cited

**Files:** `KarakeepKit/Explain/` (one more request on the Gemini model), `apple/scripts/explain-try.swift`, tests.

- [x] Ask for one plain sentence of at most 25 words on what the cited paper is used for here: only what the sentences say, as sure as they are, and an empty answer if they don't say. Send what the spec lists.
- [x] Try it on 15 citations of published papers, 10 of them chosen after the instructions are final, with the `karakeep-gemini-test` key. At least 9 of those 10 true, none made up. Record them in the samples file with the cost. If it doesn't pass, leave the line out, build the rest, and say so.

### Task 5: The card, on Mac and iPad

- [x] Mac: click on a citation. iPad: tap, with a finger's reach. Both: the link's words marked while it is open; the card placed as Explain's is; keyboard and VoiceOver reach the card and its keys.
- [x] A drag that begins on a citation selects, as today. A tap on a citation inside a highlight opens the citation.
- [x] Show in references, and Back to page N.
- [x] The sample library's PDF gets three citations with stand-in answers (one saved already, one not found), so that it can be tried without a network. They say that they are samples.
- [x] `apple/design/components/` and `apple/README.md` as for Explain.

### Task 6: Finish

- [x] Shared and Mac tests once, then re-run only failures. Look at Mac and iPad simulator, light and dark, and commit pictures to `docs/superpowers/plans/citation-screens/`.
- [x] A Mac build with the real app id in `apple/build/citations`. Build the iPad app.
- [x] Review the whole branch, tick off this plan, commit and push.
