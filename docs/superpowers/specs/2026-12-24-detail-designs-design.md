# Detail page: a better general page, and a design per type of link

Asked for by the owner on 2026-12-24: the picture on a general bookmark (example: https://www.pi.website/blog/pi1) is big
and badly cropped, the site's icon should be used, and types of link should each be able to have their own detail view,
such as a YouTube video that plays in place and a social post that shows its text or image.

"Configurable" is read as *designs in the code, one per type, easy to add to*. There is no settings screen.

## What the sources give (checked 2026-12-24)

| Link | LinkPresentation | Elsewhere, no key or sign-in |
| --- | --- | --- |
| Any page | title, picture, icon | the saved bookmark: description, author, publisher, date, favicon address |
| YouTube | channel name as title, thumbnail with a play button drawn on it, 16 px icon, no playable video | oEmbed: title, channel. Clean thumbnail at i.ytimg.com. Player: embedded page |
| Vimeo | title, thumbnail, icon | oEmbed: title, author. Player: embedded page |
| X | "name (@handle) / 325K likes", first photo, icon: the author's photo if the post has no picture, else X's logo | oEmbed: text, author, date |
| Bluesky | author, avatar | public API: text, author, avatar, date, pictures |
| Mastodon | author, avatar | the server's own API: text, author, avatar, date, pictures |
| Instagram, Threads | author, picture | nothing without a key: use what Karakeep saved |

## Approaches

1. **One column with a design chosen per bookmark** (chosen). `DetailDesign(bookmark)` is the one place that decides; the
   title, keys and numbered sections are shared, and a design supplies what stands between. A new type is a case, a rule and a view.
2. Each site's own embed for everything. Exact, but it runs their scripts and trackers on opening a bookmark, looks unlike the
   app, and Instagram's needs a key. Used only for video, and only after Play is pressed.
   X's own card has the author's photo and videos, but crops tall pictures (tried 2026-12-24).
3. `LPLinkView`. Apple's card, but small, not restylable, no post text and no playing video.

## The general page

- Header line: the site's icon in a small white tile (black icons must show in the dark theme too), the site's name, and under it
  kind and date. Until there is an icon the tile has the kind's symbol, so nothing moves when it arrives.
- Title, then author, then keys.
- The picture under them, whole: its own proportions, full width, at most 360 pt high; the frame of a tall one fits it closely.
- Description and facts on the card, without repeating the site's name.

## Video

Thumbnail with a play key. Nothing is loaded from YouTube's player before it is pressed; then the `youtube-nocookie.com` (or
`player.vimeo.com`) player replaces the thumbnail in the same frame and starts. Links in the player open in the browser. It stops
when another bookmark or tab is chosen. Shorts are upright.

## Social post

A card with the author's photo, name and handle, the text, pictures (up to 760 pt high, so a 4:5 one has the full width) and the date. Without a photo, the name's first letter. The site's name is in the header line. Where
the text can't be had, what Karakeep saved is shown instead.

## Network and privacy

Only for the bookmark that is chosen, after the existing 300 ms, never with the API key, cookies or account; answers are kept for
30 days. New: a link's saved favicon address is fetched too (the owner's "use the favicon somewhere").
