# Karakeep for Mac (native)

A native SwiftUI client for a self-hosted Karakeep server. Phase 0 is the
foundation: sign in with a server address and API key, and see who you are.

- `KarakeepKit/` is a Swift package shared by every platform: models, a
  read-only API client, Keychain storage, session state, design tokens and
  small shared views.
- `Karakeep.xcodeproj` is a thin macOS app (`Karakeep/`) that holds the
  sign-in, account and offline screens.
- `design/` is the design guide: `README.md`, `tokens.json` and
  `components/*/README.md`.

## Run the app

Open `Karakeep.xcodeproj` in Xcode 27 and press Run (scheme `Karakeep`,
target macOS 27). No setup or third-party packages.

## Run the tests

    cd KarakeepKit
    swift test

Tests never touch the network or the real Keychain service.

`LiveSiteTests` loads real pages (redirects, downloads, sign-ins, a crash) from a
small site on this Mac, and is skipped unless that is running:

    python3 scripts/web-tab-site.py 59997 &
    TEST_RUNNER_WEB_TAB_SITE_PORT=59997 xcodebuild test -project Karakeep.xcodeproj \
      -scheme Karakeep -destination 'platform=macOS' -only-testing:KarakeepTests/LiveSiteTests

## The Web tab

A web link has two tabs, Details and Web. Web loads the live page in a `WKWebView`
(`BrowserPage.swift`) and marks the bookmark's highlights on it (`PageMarks.js`, run in
its own content world; the page is never changed). The site is first loaded when Web is
chosen, and the page is kept behind Details until another bookmark is chosen. `Karakeep-Info.plist` lets web content, and nothing else, use plain http.

## API key handling

The API key is stored only in the Keychain (service `com.chetu3319.karakeep`).
It never goes in UserDefaults, logs, `print`, error text, fixtures, commits
or screenshots. The app only sends GET requests to Karakeep. For a chosen link with
no saved title, picture or site icon it also reads that page with Apple's
LinkPresentation, which never gets the key. Do not paste a real key into
tests or previews; previews use an in-memory store and a stub client.
