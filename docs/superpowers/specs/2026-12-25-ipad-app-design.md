# The iPad app, part 1: the library

Date: 2026-12-25
Status: started at the owner's word ("Start working on iPad app now"); the choices below are Claude's and open to change.

## Why

The native app was always meant for Mac, then iPad, then iPhone. The Mac app now does the whole round: browse, add, read,
highlight, delete. The iPad is where long reading happens, so it should be the same app, not a smaller one.

## Order of parts

Each part is a build to try before the next one starts.

1. **The library.** Sign in, the three columns, Details, add a link, delete, account. Web pages and PDFs open to read.
2. **Highlights and notes on web pages**, from the system's edit menu, with notes opened by a tap.
3. **Highlights and notes in PDFs**, the same way, with dark pages if the iPad has a sound means for it.

iPhone was to come after these; on 2026-12-25 it was dropped, and the app is for Mac and iPad only. Saved highlights are drawn on web pages in part 1; in PDFs they come with part 3.

## Approaches

- **One app target for Mac and iPad (chosen).** One set of screens, each Mac-only piece given an iPad counterpart. A change to
  Details or the add sheet reaches both. Cost: some `#if os(macOS)`.
- A second app target beside the Mac's. Cleaner separation, but every new file has to be put in both, and they drift.
- The Mac app through Catalyst, turned round. Would throw away the AppKit reading views that work today.

## Decisions

- **iPad only for now** (device family 2), same bundle id and version.
- **iPadOS 26 or later**, not 27: it runs on more iPads, and this Mac's simulators stop at 26.4. The Mac stays at 27.
- **Columns** are the system's `NavigationSplitView`: all three in landscape where they fit, the sidebar sliding over otherwise.
- **Keys are a finger's size.** `KeyButtonStyle` keeps its look and gets more padding on iPad, so a key is about 44 pt high and a
  small one at least 32.
- **Swipe to delete** is ours, as on the Mac: a finger, or two on a trackpad, slides the row to the same red key, the dotted
  lines stay still, and a long swipe deletes nothing. Apple's own is a pill and moves the lines.
- **Pull down to refresh** the list: the system's way on iPad, where there is no ⌘R habit.
- **Account** is a person button in the sidebar's toolbar opening the same account card in a sheet, as iPad has no Settings window.
- **The keyboard** works as on the Mac: ⌘N, ⌘R, ⌘[ and ⌘] through the same menu commands.
- **Web** shows the live page with the bookmark's highlights marked, by the same script as the Mac. Selecting text offers only what
  the system offers until part 2.
- **PDF** is PDFKit's own viewer, pages as in the file.
- **Sample library.** A debug build started with `-sampleLibrary` shows the invented preview bookmarks and contacts nothing, so
  screens can be checked without anyone's server or key.

## Not in part 1

Making highlights or notes, several windows, iPhone, an app icon (there is none yet on the Mac either), TestFlight.

## Failure would be

The Mac app changing in look or behaviour, or an iPad app that feels like a Mac window under glass: tiny targets, hover-only
actions, controls with no reason to be there.
