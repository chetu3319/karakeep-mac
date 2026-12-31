# Shared Lines Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans, natively in one session. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Contents' lines, once written on one device, show on the others.

**Architecture:** `SectionLineStore` gets one more place to look and save, behind `protocol SharedLines`. The Karakeep one uses the bookmark's assets through `KarakeepAPI`. `ContentsList` doesn't change its phases.

**Tech Stack, constraints:** as `2026-12-31-contents.md`.

**Spec:** `docs/superpowers/specs/2026-12-31-shared-lines-design.md`

## Review Focus

- Titles or lines with `</script>`, `&`, quotes and letters outside ASCII: the same after a round trip.
- A server that never answers: Gemini is asked after 5 seconds, and nothing is asked twice.
- The PDF closed, or signed out, while saving: saved for the right bookmark, or not at all after a sign-out.
- Two devices at once: no error shown, no endless replacing.
- A bookmark that isn't the reader's (a shared list), or a key that may not write: lines still show, and nothing is reported.

---

### Task 1: The file

- [ ] `KarakeepKit/Contents/SharedLinesFile.swift`: `data(for:)` and `init?(_ data: Data)`, with failing tests first for the round trip, too large, another format, damaged.

### Task 2: Karakeep

- [ ] What `KarakeepAPI` lacks: upload of a named file with its type, attach as `userUploaded`, replace. Reuse the PDF's upload. Tests with `StubURLProtocol`.
- [ ] `protocol SharedLines: Sendable { func lines(of: Bookmark.ID, key: String, titles: [String]) async -> [Int: String]?; func save(_: [Int: String], of: Bookmark.ID, key: String, titles: [String]) async }` and the Karakeep one. Tests for every rule under "The order".

### Task 3: The store

- [ ] The order of the spec in `SectionLineStore`, with a stand-in that is slow, fails, or has another PDF's lines. The sample library and the hosted tests share nothing.
- [ ] The note in Settings; `apple/README.md`.

### Task 4: Finish

- [ ] Shared and Mac tests once, then re-run only failures. Two stores on one stand-in server show the same lines, and the model is asked once.
- [ ] A Mac build with the real app id in `apple/build/contents-shared`. Build the iPad app. Review, tick off, commit and push.
