# Sharing the lines in Contents between devices

Chait, 2026-12-31: "look into custom fields so that we can sync the data". Karakeep has no custom fields (0.36.0, the newest, checked in its source and on Chait's server). The lines go into a small file attached to the bookmark instead.

## What changes for the reader

A paper is read by Gemini once, on whichever device opens Contents first. The other shows the same lines, in the time a small download takes. Nothing new to press or to set. The file shows in Karakeep's web app under the bookmark's Attachments, and nowhere else: search, tags and summaries don't read it. Someone a list is shared with could open it.

## The file

- `karakeep-contents.html`, type `text/html`, attached as `userUploaded`: Karakeep takes no JSON. A short readable page that lists the titles and lines, with the data in `<script type="application/json">`, `<` escaped.
- Data: format version, the SHA-256 of the PDF, the section titles, the lines. Nothing about the reader, the key or the server.
- It is data from outside when read: at most 1 MB, decoded strictly, shown as plain text, and never opened as a page by the app. Wrong format, another PDF or other titles: as if it weren't there.

## The order

1. Lines kept on this device: shown at once. If the bookmark has no such file, or one for another PDF or other titles, they are then saved to it, so that lines from before this are shared too.
2. Otherwise the bookmark's file, asked for afresh from the server and matched by PDF and titles. It is kept on the device as well.
3. Otherwise Gemini, as today; then kept on the device and saved to the bookmark.

- Saving: none there, upload and attach; one there for another PDF or titles, upload and replace. Before saving, look once more: if fitting lines have come meanwhile, those win and nothing is uploaded.
- "Not found" at a replace means another device was first: read again, once.
- Several such files: the first that fits, by id. None is deleted.
- A failure to read or save the file is not shown and stops nothing. Saving is tried again the next time Contents is opened. The check of the server takes 5 seconds at most before Gemini is asked.
- Without a Gemini key the lines of another device still show.
- Signing out deletes what is kept on the device, not the file.
- A PDF uploaded as the bookmark itself, and an arXiv paper saved as a link, both work this way.
- The app never takes this file for a PDF, a picture or anything else of the bookmark's.

The note under the key in Settings ends with: "The lines are saved with the bookmark in Karakeep, for your other devices."

## Approaches

- Chosen: the attached file.
- In the note, the tags or the summary: seen and edited by the reader, and the summary may be written over.
- iCloud: another account to depend on, and no use to other Karakeep apps.
- Custom fields of our own in Karakeep: a version of the server to maintain.

## Not in this part

Sharing explanations or citation cards, which aren't kept; sharing the Gemini key.
