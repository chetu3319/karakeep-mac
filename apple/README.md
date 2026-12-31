# Karakeep for Mac and iPad (native)

A native SwiftUI client for a self-hosted Karakeep server: sign in with a server address and your
email and password (or an API key), then browse, add, read, highlight and delete bookmarks. One app target builds for both
(see On iPad below).

- `KarakeepKit/` is a Swift package shared by every platform: models, an
  API client, Keychain storage, session state, placing of quotes in a PDF's
  text, design tokens and small shared views.
- `Karakeep.xcodeproj` is the app (`Karakeep/`), for macOS 27 and, on iPad only,
  iPadOS 26. What differs between them is behind `#if os(macOS)`. The tests are hosted by the Mac app.
- `design/` is the design guide: `README.md`, `tokens.json` and
  `components/*/README.md`.

## Run the app

Open `Karakeep.xcodeproj` in Xcode 27 and press Run (scheme `Karakeep`,
target macOS 27). No setup or third-party packages.

To run it on iPad, choose an iPad simulator, or your own iPad, as the destination in Xcode and press
Run. To check that it compiles without a simulator:

    xcodebuild build -project Karakeep.xcodeproj -scheme Karakeep -destination 'generic/platform=iOS Simulator'

A debug build started with `-sampleLibrary` (Edit Scheme ▸ Run ▸ Arguments) shows the invented
preview bookmarks, signed in to a stand-in: no server, Keychain or saved address is used, no link
details or arXiv are asked for, and the Web tab shows a page of the app's own. Pressing Play on a
video still contacts its site, as does opening a link in the browser. Explain gives a sample answer, and says so;
with `-sampleNoKey YES` as well it asks for a key first, and any will do.

## Reading in the whole window

The arrows beside Details/Web put the sidebar and the list away, so that the page or PDF has the whole
window, and bring them back. On the Mac nothing else closes them. The same is in the View menu, as Expand Page (⌃⌘E). On the Mac the
split view has to be asked directly, which is `PaneFolder.swift`.

## On iPad

The same library, Details, link and note creation, swipe to delete and keyboard shortcuts as on the Mac. Keys are
larger. Pull the list down to refresh it, and the person button in the sidebar opens the account.
Select text on a web page or in a PDF, and the system's own menu starts with the four colours and Note,
and in a PDF Explain (`HighlightEditMenu`). A tap on a dot, or on highlighted words, opens the note over the page
(`TouchNotes.swift`); a tap elsewhere saves and closes it. The keyboard comes up by itself only for an
empty note. The page stays where it is, unless the keyboard would cover the words. PDFs are shown in
`TouchPDFView.swift`, with dark pages in dark mode as on the Mac.

The button with three dots, beside Details/Web, has what the Mac keeps in the right-click menu: Back,
Forward and Reload for a web page, and Notes Beside the Page and Original Page Colors for a PDF. The cards
beside a page are laid out by the same `NoteGeometry` as the Mac's, in `TouchNoteColumns.swift`; a card
opens for editing where it is, and where there is no room there are markers.

Different on purpose: the Mac shows a note when the pointer rests on its dot, and iPad when it is tapped.

The app is for Mac and iPad only, and new work is for both.

## Run the tests

    cd KarakeepKit
    swift test

Tests never touch the network or the app's own Keychain item (`SharedKeyTests` uses another name, and made-up keys).

`LiveSiteTests` loads real pages (redirects, downloads, sign-ins, a crash) from a
small site on this Mac, and is skipped unless that is running:

    python3 scripts/web-tab-site.py 59997 &
    TEST_RUNNER_WEB_TAB_SITE_PORT=59997 xcodebuild test -project Karakeep.xcodeproj \
      -scheme Karakeep -destination 'platform=macOS' -only-testing:KarakeepTests/LiveSiteTests

The iPad's PDF view has a check of its own, which runs it on this Mac's PDFKit, as that can be newer than any simulator's. Run it
after changing its gestures, and after an update of macOS:

    scripts/touch-pdf-check.sh

## Adding a bookmark

Use **+** over the bookmark list or File ▸ Add Bookmark… (⌘N). Write or paste in the same editor
(`AddBookmarkSheet.swift`). The heading shows what `BookmarkDraft` will save as you type.

- Text alone saves as a note. Without a title, the first line appears in the bookmark list.
- A single web address saves as a link. `example.com/page` defaults to HTTPS. Words before or
  after the address become the link's note in Details. Saving the same link again appends
  new text to its existing note.
- Two or more addresses save as one note with all the original text and links.

The title is optional. The current manual list is selected by default. Return starts a new
line and ⌘Return saves. If a link's details or a list request fails after creation, **Retry**
uses the saved bookmark's ID.

For one link the app fills the title field and looks up the icon after a paste or a pause in typing.
Your own title takes precedence. A link on its own appears in large type. Adding words or a
second link switches the editor to body text.
Karakeep reads the page after saving, so the app asks for the bookmark again for about two
minutes, until its title, picture and tags have arrived.

## Editing a note

**Edit** over a note on its Details page turns its card into the same title and ruled paper as the sheet
(`NoteCardEditor`, `BookmarkFields`). ⌘Return saves and Escape gives up the change. Going to another bookmark saves too, as
with a bookmark's own note, unless all the words were taken out: a note cannot be empty. The change shows at once
(`Library.setText`); if Karakeep refuses it, the old note is back and the editor is open with what was written.
Karakeep keeps a separate note for every bookmark, which for a note would be a note on a note, so that section shows only
when there is something in it.

## Highlights on the Details page

Under the lists, each highlight has its quote and its note, with a key to add or change the note (`BookmarkHighlights`).
If the page or PDF is open behind Details they share its `HighlightKeeper`, so a change on one is on the other;
otherwise `ReaderShelf` keeps one for the page. Colours are changed, and highlights made and deleted, where the words are.

## Saving from other apps

Share ▸ Karakeep in Safari, or in any app that shares a web link, shows a form for that one link and saves it without opening
the app. It is an app extension (`KarakeepShare/`), a program of its own that the system starts, so it has only what it is
given: `LinkForm.swift` and the few files it uses are in both targets (the project's exception list names them), and
`LinkSaver` in the package saves. It tells a running app that something was saved (`SavedElsewhere`), which then brings
its list up to date without moving it.

On the Mac it may first have to be switched on, in System Settings ▸ General ▸ Login Items & Extensions ▸ Sharing.

It reads the key and the server's address from the app's Keychain item (`KeychainCredentialStore`), so there is no app
group. On the Mac the item names the app and its extension as the programs that may read it. A shared keychain group would
need a provisioning profile, which on a free developer account runs out after seven days, and the app would then not open.
On iPad an app always has a profile, so there it is a keychain group (`Karakeep-iOS.entitlements`). A key saved by an
earlier version is shared the next time the app opens.

To build a second copy beside the real one, give it another id: `xcodebuild … KARAKEEP_ID=com.example.copy`.

## Deleting a bookmark

Swiping a row to the left with two fingers shows a Delete key (`RowSwipe.swift`: Apple's swipe action is always a pill, and
moves the dotted lines with the row). It deletes the bookmark from Karakeep for good, with its
highlights and files (`Library.delete`). It is not only taken out of the list or tag being looked at. A long swipe does
not delete by itself. The row goes at once and comes back, with an alert, if the server refuses.

## The Details page

`DetailDesign.swift` decides how a bookmark is laid out: general, paper, video or social post. To
give another type of link its own look, add a case, say which bookmarks it is for, and draw it in
`DetailColumn.content`. Pictures are always shown whole.

`LinkDetailsService` looks up what Karakeep has not saved, for the chosen bookmark only, and keeps
answers for 30 days (failures and half answers for an hour). `SiteFetcher` reads the page with
Apple's LinkPresentation (title, picture, icon). LinkPresentation has no post text, so X's oEmbed,
Bluesky's public API and a Mastodon server's own API are asked for that, and YouTube's and Vimeo's
oEmbed for a video's title and author. Instagram and Threads have none that is open. No site gets
the API key, a cookie or a sign-in. A video's player is loaded only when Play is pressed.

Pictures of real pages, and a silent check that the players play (both contact the sites):

    TEST_RUNNER_DETAIL_SHOTS=1 xcodebuild test -project Karakeep.xcodeproj -scheme Karakeep \
      -destination 'platform=macOS' -only-testing:KarakeepTests/DetailDesignTests \
      -resultBundlePath shots.xcresult

## The Web tab

A web link has two tabs, Details and Web. Web loads the live page in a `WKWebView`
(`BrowserPage.swift`) and marks the bookmark's highlights on it (`PageMarks.js`, run in
its own content world; the page's text is never changed). The site is first loaded when Web is
chosen, and the page is kept behind Details until another bookmark is chosen. `Karakeep-Info.plist` lets web content, and nothing else, use plain http.

Selecting text on the bookmark's own page shows the same four colours and Note as in a PDF, with
the same menus and keys. A highlight with a note has a dot at the end of it, in one element the
script adds beside the page's body, so nothing in the page moves. Pointing at the dot or the words
shows the note over the page, a click opens it to edit (`AnnotatedWebView.swift`). The note itself
is drawn by the app: the script reports where the marks are and never gets a note's text. `HighlightKeeper` does the saving for both tabs.

Pictures of it, as for the PDF tab below: `TEST_RUNNER_WEB_SHOTS=1` and `WebNoteSnapshotTests`.

## The PDF tab

An uploaded PDF has two tabs, Details and PDF. The file is fetched when PDF is chosen
(at most 200 MB) and shown in a `PDFView` (`MarkedPDFView.swift`). Selecting text shows
four colours and Note; the right-click menu has the same, and the Edit menu has
Highlight (⌃⌘H) and Add Note (⌃⌘N).

A note is a dot at the end of its highlight, as on a web page, and opens over the page the same
way (`NoteOverlay.swift`, shared by both). The page is not moved or resized for it.

View ▸ Notes Beside the Page (⌃⌘B, also in the right-click menu) shows every note at once: each
beside the page, on the side nearer its highlight, joined to it by dots
(`PDFNotes.swift`; the arithmetic is in `NoteGeometry.swift`). Clicking the card or the
highlight edits it there. The page is fitted to leave room for the cards, unless you have
zoomed yourself. Where there is no room, a marker at the page's edge opens the note over
the page. With notes on both sides, cards need a pane of about 1100 points; with notes on
one side, about 560.

In dark mode the pages are dark too, by PDFKit's own dark mode, which Preview uses: print is light, hues
and photos stay as they are, and the page is the pane's colour. It isn't in PDFKit's public headers
(`DarkPages` in `PDFMarks.swift` asks for it first, and without it pages stay white), so it would have
to go for the App Store. View ▸ Original Page Colors keeps pages as they are in the file.

Highlights are Karakeep's own. It keeps no page or position, so `PDFText` finds each one
again from its offsets, quote and surrounding text; one that isn't found is listed under
the pages, never guessed. Marks are annotations on the copy on screen: the file is not
changed or uploaded. `HighlightKeeper` owns the saving, so leaving the bookmark doesn't cancel
it, and a failed save keeps what was typed until you try again or discard it (or quit).

Pictures of the tab, for looking at (add `TEST_RUNNER_PDF_WINDOW=1` to have each window
wait and print its number, for `screencapture -o -l<number>`: the pictures composed by the
tests can't show how PDFKit draws on screen):

    TEST_RUNNER_PDF_SHOTS=1 xcodebuild test -project Karakeep.xcodeproj -scheme Karakeep \
      -destination 'platform=macOS' -only-testing:KarakeepTests/PDFSnapshotTests \
      -resultBundlePath shots.xcresult
    xcrun xcresulttool export attachments --path shots.xcresult --output-path shots

## Explain

Select words in a PDF and choose Explain (in the toolbar, the right-click menu, Edit ▸ Explain, ⌃⌘X, or the system's
menu on iPad). A card by the words says what they mean in this paper, with a link to the sentence it rests on
(`ExplainCard.swift`; `Explainer.swift` holds what is open). Simpler and Example answer another way, and Save as note keeps the
answer on a yellow highlight. Nothing else is kept, and nothing is asked before Explain is chosen.

Google's Gemini writes the answers, with your own key: get one at https://aistudio.google.com/apikey and enter it in
Settings on the Mac, or under the person button on iPad. It is checked once and kept in that device's Keychain (service
`com.chetu3319.karakeep.gemini`), apart from Karakeep's, and sent only to Google, in a header (`GeminiExplainModel`).
Each explanation sends the selected words, the text around them, the title and the abstract, and for a formula a
picture of it. Nothing of your notes, highlights or library is sent. On Google's free tier what is sent may be used to improve its products.

The model says which sentence it used by its number, and `PDFText` finds it, so a source is always words of the paper.
The instructions are in `ExplainPrompt.swift`. To use another model, write another `ExplainModel` and give it to
`Explaining` in `GeminiKey.swift`.

Pictures of the card, as for the PDF tab above, with `PDFSnapshotTests/explained(appearance:)`. The tests ask nothing of
Gemini, except `LiveExplainTests`, which is skipped unless `GEMINI_LIVE_KEY` is set and sends one published sentence.

## Citations

A click or tap on a citation that is a link in the PDF opens a card by it (`CitationCard.swift`; `CitationLookup.swift` holds what
is open): the printed reference at once, then the paper's title, authors, year and summary, and keys to save it, open it or go to
the references and back. Other links do what they always did, and nothing is asked of anyone before a citation is pressed.

`PDFCitations` tells which links are citations, by the names that LaTeX and publishers give them or by their leading into the
list of references, and `ReferenceList` cuts that list into references. `CitedPapers` looks one up: at arXiv and Semantic Scholar by its arXiv
number or DOI, else by its title at Semantic Scholar. A paper found by title counts only if its whole title is printed in the reference,
its first author before it, and a year at most one apart, as a wrong paper is worse than none. Semantic Scholar is used without a key,
which everyone shares, so it is sometimes refused; the card then has Try again.

arXiv and Semantic Scholar are sent the number, DOI or title of the cited paper, and not what is being read. With a Gemini key the card
also says what the paper is cited for: Gemini gets the title of the paper being read, the sentences around the citation and the
printed reference (`CitationPrompt.swift`). How all of this did on real papers is in
`../docs/superpowers/plans/2026-12-29-citations-samples.md`, and `scripts/cite-try.swift` tries the Gemini part again.

Pictures of the card, as for the PDF tab above, with `PDFSnapshotTests/cited(appearance:)`. The tests contact no one.

## Contents

The Contents button in the toolbar of an open PDF (View ▸ Contents, ⌃⌘C on the Mac) lists its sections with their pages, and goes
there (`ContentsPopover.swift`; `ContentsList.swift` holds what is open). `PDFOutlineReader` takes them from the file's own outline, or
else from headings in the text (`Headings`). If neither gives a list there is no button, as a wrong list is worse than none.

The first time the list is opened, Gemini writes a line on each section, with the key described under Explain. It gets the title and the
text of the sections in one request, at most 200,000 characters, and not the references, your notes or your highlights
(`SectionLines`). A line with a number that isn't in its section is left out. The lines are kept in the app's caches by the file's
contents (`SectionLineStore`), so the next opening asks nothing, and are removed on signing out. Without a key the titles still work.

They are also saved with the bookmark in Karakeep, so that a paper is read once for all your devices (`SharedLines.swift`). Karakeep has
no fields of one's own and takes no JSON, so it is a small page, `karakeep-contents.html`, among the bookmark's attachments
(`SharedLinesFile`): the titles and lines to read, and the same as data, with the PDF's SHA-256. The order is this device's lines, the
bookmark's, which are waited for at most 5 seconds, and then Gemini's. A file for another PDF or other titles is replaced. Failures are
not shown, and saving is tried again when Contents is next opened. Anyone who can open the bookmark, as in a shared list, can open the
file; for a bookmark that is someone else's the app reads it and saves nothing.

How it did on real papers, with times and costs, is in `../docs/superpowers/plans/2026-12-31-contents-samples.md`.

## arXiv papers

A paper has the tabs Details and PDF however it was saved: its abstract page, HTML page, PDF
link or an uploaded file. Links are recognised by address (`ArxivID`), uploads by the stamp
arXiv prints on the first page. `ArxivService` asks arXiv's public API for the details (one
request at a time, three seconds apart, answers kept for 30 days) and fetches the PDF when the
PDF tab is first chosen. It is never given the API key.

`Papers` then saves in Karakeep what it lacks, so other devices have it: the title, abstract,
authors and date when the bookmark is chosen, and the PDF as an attachment when it is opened.
On a PDF bookmark the abstract goes in the summary, as Karakeep has no description there. Only
blanks are filled, and a title that is a file name or the paper's number; each is done once, so
a field cleared later stays clear. An attached PDF that isn't the paper is left alone.

`LivePaperTests` saves real papers to a stand-in server, and is skipped unless that is running
(any self-signed certificate for localhost will do, and any PDF from arXiv of paper 1706.03762):

    python3 scripts/paper-server.py 59443 cert.pem key.pem 1706.03762.pdf &
    cd KarakeepKit && PAPER_SERVER_PORT=59443 swift test --filter LivePaperTests

## API key handling

This is about Karakeep's key; the Gemini key is under Explain.

Signing in with an email and password sends them once, to the server's `apiKeys.exchange` (as Karakeep's
own mobile app does), which makes an API key called "Karakeep for Mac" or "Karakeep for iPad" with a few
random letters. The password is not kept, and redirects are not followed with it. Signing out ends that key
on the server too, if it can be reached; a key the person typed in is left alone.

The API key is stored only in the Keychain (service `com.chetu3319.karakeep`), where the app and its Share button can read it.
It never goes in UserDefaults, logs, `print`, error text, fixtures, commits
or screenshots. The only things the app writes to Karakeep are new bookmarks, bookmarks' titles, text, notes, tags and lists,
whether one is a favourite or archived, highlights (make, change, delete), arXiv papers' details and PDFs, the lines on a paper's sections (a file attached to its bookmark), the deleting of a bookmark, and the making and ending of its own key; everything else is a GET. For a chosen link it also
asks the site for its icon and what Karakeep has not saved (see The Details page), which never
gets the key. Do not paste a real key into
tests or previews; previews use an in-memory store and a stub client.
