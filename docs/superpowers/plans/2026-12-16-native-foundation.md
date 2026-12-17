# Native app Phase 0: Foundation — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A runnable native Mac app that signs in to a Karakeep server with an API key and shows the signed-in user, built on a shared Swift package other platforms will reuse.

**Architecture:** `apple/KarakeepKit` is a local Swift package (models, read-only API client, Keychain, session state, design tokens and small shared views). `apple/Karakeep.xcodeproj` is a thin macOS app target that depends on it and holds the two screens. Everything testable lives in the package and runs with `swift test`.

**Tech Stack:** Swift 6.4 (Swift 6 language mode, strict concurrency), SwiftUI, Observation, Foundation `URLSession`, Security framework. Xcode 27.2. No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-12-16-native-foundation-design.md` (read it first). Design guide: `apple/design/` (README.md, tokens.json, components/*/README.md).

## Global Constraints

- Platforms: macOS 27 for the app; the package declares `.macOS(.v27), .iOS(.v27)` and must build for iOS (no AppKit outside `#if os(macOS)`).
- No third-party dependencies, no package plugins, no XcodeGen/Tuist.
- Bundle id `com.chetu3319.karakeep`; Keychain service `com.chetu3319.karakeep`; test Keychain service `com.chetu3319.karakeep.tests`.
- App Sandbox on with `com.apple.security.network.client` only. No ATS exceptions.
- The API key never appears in UserDefaults, logs, `print`, error descriptions, fixtures, commits or screenshots. Agents never read `.env.local` and never type the real key into the app.
- No request other than GET may reach the real server. Tests never touch the network (stub with `URLProtocol`).
- Fixtures are hand-written in the shapes described in the spec and `BRIEF.md`; no data copied from the real server.
- Work stays on branch `native/phase-0-foundation`; commit per task; never `git push` or open a PR (owner signs off on those).
- Screens: system controls tinted with `signal`; our own drawing only for the paper surface, section headers, dotted rules and the account ticket (`apple/design/README.md` "Native first").

## Review Focus

1. **Server address pasted with junk** (spaces, trailing `/`, `/api/v1`, `/api/v1/`, uppercase scheme) → normalised to the bare https origin + path; `http://` refused. Test in Task 2.
2. **Network down at launch with saved credentials** → `.failed(.unreachable)`, key kept, Retry works; never deletes the key. Test in Task 3.
3. **Server returns null/missing optional fields** (user `name` null, bookmark `title` null, tag without counts, unknown content type, unknown highlight colour) → decodes, falls back. Test in Task 1.
4. **An error's text leaks the key** (e.g. a URL or header echoed in `localizedDescription`) → never. Test in Task 2.
5. **Signing in to a different server than the saved one** → the old server's Keychain item is deleted, new address saved. Test in Task 3.

---

## File map

```
apple/
  README.md                                   Task 6
  KarakeepKit/Package.swift                   Task 1
  KarakeepKit/Sources/KarakeepKit/
    Models/User.swift, Bookmark.swift, BookmarkContent.swift,
           BookmarkList.swift, Tag.swift, Highlight.swift, Page.swift      Task 1
    Models/JSON.swift            (shared JSONDecoder, ISO 8601 w/ fractional seconds)  Task 1
    API/ServerAddress.swift, KarakeepError.swift, KarakeepClient.swift,
        Envelopes.swift          (private server envelopes)                Task 2
    Auth/CredentialStore.swift, KeychainCredentialStore.swift,
         InMemoryCredentialStore.swift, Session.swift                      Task 3
    Theme/Palette.swift, Colors.swift, Typography.swift, Metrics.swift,
          Dots.swift, SectionHeader.swift, TicketShape.swift               Task 4
  KarakeepKit/Tests/KarakeepKitTests/
    Fixtures/*.json, ModelDecodingTests.swift                              Task 1
    StubURLProtocol.swift, ServerAddressTests.swift, ClientTests.swift     Task 2
    SessionTests.swift, KeychainIntegrationTests.swift                     Task 3
    ThemeTests.swift                                                       Task 4
  Karakeep.xcodeproj/project.pbxproj, xcshareddata/xcschemes/Karakeep.xcscheme   Task 5
  Karakeep/KarakeepApp.swift, RootView.swift, Karakeep.entitlements,
           Assets.xcassets (AppIcon placeholder, AccentColor = signal)     Task 5
  Karakeep/SignInView.swift, AccountTicketView.swift, ReconnectView.swift  Task 6
```

Tests use Swift Testing (`import Testing`, `@Test`, `#expect`). Run package tests from `apple/KarakeepKit`.

---

### Task 1: Package and models

**Files:** create `Package.swift`, everything under `Models/`, `Tests/.../Fixtures/*.json`, `ModelDecodingTests.swift`.

**Interfaces — Produces (all `public`, `Sendable`, `Equatable`, `Decodable`):**
- `struct User { id: String; name: String?; email: String?; image: String?; localUser: Bool? ; var displayName: String }` — `displayName` = name, else email, else "Karakeep user".
- `struct TagRef { id: String; name: String }`
- `struct AssetRef { id: String; assetType: String; fileName: String? }`
- `struct LinkContent { url: URL; title: String?; description: String?; imageAssetId: String?; favicon: URL?; author: String?; publisher: String? }`
- `struct TextContent { text: String }`
- `struct AssetContent { assetType: String; assetId: String; fileName: String? }`
- `enum BookmarkContent { case link(LinkContent), text(TextContent), asset(AssetContent), unknown(type: String) }` — decodes on the `type` key (`"link"`, `"text"`, `"asset"`, anything else → `.unknown`).
- `struct Bookmark: Identifiable { id: String; createdAt: Date; modifiedAt: Date?; title: String?; archived: Bool; favourited: Bool; note: String?; summary: String?; source: String?; tags: [TagRef]; content: BookmarkContent; assets: [AssetRef] }`
- `struct BookmarkList: Identifiable { id; name; description: String?; icon: String?; parentId: String?; type: String; query: String? }`
- `struct Tag: Identifiable { id; name; numBookmarks: Int? }`
- `enum HighlightColor: String { yellow, red, green, blue }` — unknown strings decode to `.yellow`.
- `struct Highlight: Identifiable { id; bookmarkId: String; startOffset: Int; endOffset: Int; color: HighlightColor; text: String?; note: String?; createdAt: Date? }`
- `struct Page<Item: Sendable>: Sendable { items: [Item]; nextCursor: String? }` (not Decodable; built by the client)
- `enum JSON { static let decoder: JSONDecoder }` — ISO 8601 with and without fractional seconds.

- [ ] **Step 1: Create `Package.swift`** — tools version 6.2+, name `KarakeepKit`, platforms macOS 27 / iOS 27, one library product, test target with `resources: [.copy("Fixtures")]`, Swift 6 language mode.
- [ ] **Step 2: Write fixtures** (hand-made, invented values): `user.json`, `user-null-name.json`, `bookmarks-page.json` (`{bookmarks:[link, text, asset, one with content.type "video"], nextCursor:"abc_2026-01-01T00:00:00.000Z"}`, one bookmark with `title: null`), `bookmark.json` (bare object incl. `embeddingStatus`), `lists.json`, `tags-page.json` (one tag missing `numBookmarks`), `highlights.json` (colours yellow, blue, and `"purple"`).
- [ ] **Step 3: Write failing tests** in `ModelDecodingTests.swift`:
  - `userDecodes` → name/email match; `userNullNameFallsBack` → `displayName == email`.
  - `bookmarkContentKinds` → the four bookmarks decode to `.link`, `.text`, `.asset`, `.unknown(type: "video")`.
  - `nullTitleIsNil`, `fractionalAndPlainDatesDecode` (one date `2026-03-01T10:00:00Z`, one `2026-03-01T10:00:00.123Z`).
  - `unknownHighlightColorIsYellow` → the `"purple"` highlight has `.yellow`.
  - `tagWithoutCountDecodes`.
- [ ] **Step 4: Run** `swift test --filter ModelDecodingTests` → fails to compile (types missing).
- [ ] **Step 5: Implement the models** per the interface list.
- [ ] **Step 6: Run** `swift test` → all pass; then, to prove the package builds for iOS, `xcodebuild -scheme KarakeepKit -destination 'generic/platform=iOS' build` → `BUILD SUCCEEDED`.
- [ ] **Step 7: Commit** `apple/KarakeepKit` — "KarakeepKit: package and models".

### Task 2: Server address, errors, API client

**Files:** create `API/*.swift`, `StubURLProtocol.swift`, `ServerAddressTests.swift`, `ClientTests.swift`.

**Interfaces — Consumes:** Task 1 models, `JSON.decoder`. **Produces:**
- `struct ServerAddress: Sendable, Hashable { let url: URL; var string: String; static func parse(_ input: String) throws(KarakeepError) -> ServerAddress }` — trims whitespace, lowercases scheme/host, strips trailing `/` and a trailing `/api/v1`; `http` → `.insecureAddress`; no host or not a URL → `.invalidAddress`.
- `enum KarakeepError: Error, Sendable, Equatable { case invalidAddress, insecureAddress, unreachable, unauthorized, notKarakeep, server(status: Int), decoding }` with `var message: String` returning the spec's copy exactly:
  - invalidAddress / insecureAddress: "Use the server's https:// address."
  - unreachable: "Can't reach that server. Check the address and that Tailscale is on."
  - unauthorized: "That API key wasn't accepted."
  - notKarakeep: "That address doesn't look like a Karakeep server."
  - server: "The server had a problem (error \(status))."
  - decoding: "The server replied in a way this app doesn't understand."
  - `CustomStringConvertible.description` = `message` (no URLs, no headers).
- `protocol KarakeepAPI: Sendable { func me() async throws(KarakeepError) -> User }`
- `struct KarakeepClient: KarakeepAPI { init(address: ServerAddress, apiKey: String, session: URLSession = .shared) }` with, all `async throws(KarakeepError)`:
  `me() -> User`, `bookmarks(cursor: String? = nil, limit: Int = 50, archived: Bool? = nil, favourited: Bool? = nil) -> Page<Bookmark>`, `bookmark(id: String) -> Bookmark`, `search(query: String, cursor: String? = nil, limit: Int = 50) -> Page<Bookmark>`, `lists() -> [BookmarkList]`, `bookmarks(inList: String, cursor:limit:) -> Page<Bookmark>`, `tags() -> [Tag]` (follows `nextCursor` until nil), `bookmarks(withTag: String, cursor:limit:) -> Page<Bookmark>`, `highlights(forBookmark: String) -> [Highlight]`; and non-throwing `assetRequest(id: String) -> URLRequest` for `/api/assets/{id}`.
- Paths/envelopes exactly as the spec's "API client" section. Headers `Authorization: Bearer <key>`, `Accept: application/json`; timeout 30 s; method GET only (the client has no other method).
- Error mapping: `URLError` → `.unreachable`; 401/403 → `.unauthorized`; 404 on `/users/me` or a non-JSON `Content-Type` → `.notKarakeep`; other non-2xx → `.server(status:)`; `DecodingError` → `.decoding`.

- [ ] **Step 1: Write `StubURLProtocol`** — a `URLProtocol` subclass whose static handler `(URLRequest) -> (HTTPURLResponse, Data)` or throws `URLError`, with a helper `URLSession.stubbed()` using an ephemeral configuration. Guard shared state with a lock (tests run in parallel; mark suites `.serialized`).
- [ ] **Step 2: Write failing tests** in `ServerAddressTests.swift`: `" https://Example.ts.net/ "` → `"https://example.ts.net"`; `"https://example.ts.net/api/v1/"` → `"https://example.ts.net"`; `"https://host/sub/path"` keeps `/sub/path`; `"http://host"` throws `.insecureAddress`; `"not a url"` and `""` throw `.invalidAddress`.
- [ ] **Step 3: Write failing tests** in `ClientTests.swift`:
  - `requestShape` — `me()` sends GET to `https://h/api/v1/users/me` with both headers.
  - `paging` — `bookmarks(cursor: "c1", limit: 10, archived: false)` query contains `cursor=c1`, `limit=10`, `archived=false`; result has the fixture's `nextCursor`.
  - `listAndTagPaths` — `bookmarks(inList: "L")` → `/api/v1/lists/L/bookmarks`; `bookmarks(withTag: "T")` → `/api/v1/tags/T/bookmarks`; `highlights(forBookmark: "B")` → `/api/v1/bookmarks/B/highlights`; `search(query: "a b")` → `/api/v1/bookmarks/search?q=a%20b`.
  - `tagsFollowCursor` — two stubbed pages → all tags returned, two requests made.
  - `assetRequestIsAuthorised` — URL `https://h/api/assets/X`, Bearer header set.
  - `errorMapping` (parameterised): 401→`.unauthorized`, 403→`.unauthorized`, 404 on me→`.notKarakeep`, 200 `text/html`→`.notKarakeep`, 500→`.server(status: 500)`, `URLError(.notConnectedToInternet)`→`.unreachable`, bad JSON→`.decoding`.
  - `errorsNeverContainKey` — for every case above, `String(describing: error)` and `error.message` do not contain the test key `"kk-test-secret"`.
- [ ] **Step 4: Run** `swift test --filter "ServerAddressTests|ClientTests"` → fails (types missing).
- [ ] **Step 5: Implement** `ServerAddress`, `KarakeepError`, private envelopes, `KarakeepClient`.
- [ ] **Step 6: Run** `swift test` → all pass.
- [ ] **Step 7: Commit** — "KarakeepKit: read-only API client".

### Task 3: Credentials and session

**Files:** create `Auth/*.swift`, `SessionTests.swift`, `KeychainIntegrationTests.swift`.

**Interfaces — Consumes:** `ServerAddress`, `KarakeepError`, `KarakeepAPI`, `User`. **Produces:**
- `protocol CredentialStore: Sendable { func key(for address: ServerAddress) throws -> String?; func save(key: String, for address: ServerAddress) throws; func deleteKey(for address: ServerAddress) throws }`
- `struct KeychainCredentialStore: CredentialStore { init(service: String = "com.chetu3319.karakeep") }` — generic password, account = `address.string`, `kSecAttrAccessibleAfterFirstUnlock`, `kSecUseDataProtectionKeychain: true`; save = delete-then-add (or update); missing item → `nil`.
- `final class InMemoryCredentialStore: CredentialStore` (public, for tests and previews; lock-protected).
- `@Observable @MainActor final class Session`:
  - `enum State: Equatable { case signedOut, signingIn, signedIn(User), failed(KarakeepError) }`; `private(set) var state: State`
  - `private(set) var savedAddress: String?` (from `UserDefaults` key `"serverAddress"`), `var hasSavedKey: Bool`
  - `init(store: any CredentialStore, defaults: UserDefaults = .standard, makeClient: @escaping @Sendable (ServerAddress, String) -> any KarakeepAPI = { KarakeepClient(address: $0, apiKey: $1) })`
  - `func restore() async` — no address or no key → `.signedOut`; else `me()`: success → `.signedIn`; `.unauthorized` → `.failed(.unauthorized)` and key deleted; `.unreachable` → `.failed(.unreachable)`, key kept; other error → `.failed(error)`, key kept.
  - `func signIn(address: String, apiKey: String) async` — parse (errors → `.failed`), state `.signingIn`, `me()`; only on success: delete the old address's key if it differs, save key, save address, `.signedIn(user)`. On failure nothing is saved.
  - `func retry() async` = `restore()`.
  - `func signOut()` — delete key, keep `savedAddress`, `.signedOut`.

- [ ] **Step 1: Write failing tests** in `SessionTests.swift` (stub `KarakeepAPI` returning a user or throwing; `InMemoryCredentialStore`; `UserDefaults(suiteName: UUID().uuidString)`):
  - `restoreWithoutCredentialsIsSignedOut`
  - `restoreSignsIn`
  - `restoreUnauthorizedDeletesKey` → `.failed(.unauthorized)`, `hasSavedKey == false`
  - `restoreOfflineKeepsKey` → `.failed(.unreachable)`, `hasSavedKey == true`; then stub succeeds, `retry()` → `.signedIn`
  - `signInSavesOnlyOnSuccess` — failing `me()` leaves store and defaults empty
  - `signInRejectsHttp` → `.failed(.insecureAddress)` and the client factory is never called
  - `signInToNewServerDeletesOldKey`
  - `signOutKeepsAddress`
  - `addressNeverHoldsKey` — after sign-in, no value in the defaults suite equals the key.
- [ ] **Step 2: Write** `KeychainIntegrationTests` (`.serialized`): save/load/overwrite/delete with service `com.chetu3319.karakeep.tests`; deletes its item in teardown. If the data-protection keychain is unavailable to an unsigned test runner (`errSecMissingEntitlement`, -34018), mark the test with `.disabled(if:)` on that condition and record it in the task report; the app-level manual check in Task 6 covers the real Keychain.
- [ ] **Step 3: Run** `swift test --filter "SessionTests|KeychainIntegrationTests"` → fails.
- [ ] **Step 4: Implement** the stores and `Session`.
- [ ] **Step 5: Run** `swift test` → all pass (or Keychain test skipped with the reason above).
- [ ] **Step 6: Commit** — "KarakeepKit: credentials and session".

### Task 4: Theme

**Files:** create `Theme/*.swift`, `ThemeTests.swift`.

**Interfaces — Produces:**
- `enum Palette { static let tokens: [String: (light: String, dark: String)] }` — every colour token from `apple/design/tokens.json` by its exact name, values copied verbatim (hex or `rgba(...)` strings).
- `extension Color { enum kk }` with one static per token, camel-cased (`paperRaised`, `signalSoft`, `markYellow`, …), built from `Palette` as a dynamic light/dark colour (`NSColor(name:dynamicProvider:)` on macOS, `UIColor(dynamicProvider:)` on iOS). A parser handles `#rrggbb` and `rgba(r, g, b, a)`.
- `extension Font { enum kk }`: `display` (.largeTitle bold), `title` (.title2 semibold), `headline`, `body`, `callout`, `caption`, `kicker` (.caption, monospaced, use with `.textCase(.uppercase)` and `.tracking(0.88)`), `numeral` (monospaced digits), `readingTitle` (.title serif), `reading` (.body serif). Mapping per `apple/design/README.md` "Type and sections".
- `enum Metrics { space1 = 4, space2 = 8, space3 = 12, space4 = 16, space6 = 24, space8 = 32, space12 = 48; radiusSm = 6, radiusMd = 10, radiusLg = 14 }` (CGFloat).
- `enum Dots { case section, sub, leader, note, pending, ai, drop; var style: StrokeStyle; var dotSize: CGFloat }` — values from tokens.json `dots` (e.g. section = 2 pt dots, 6 pt pitch → `StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0, 6])`); dashed ones (`pending` 4/3, `drop` 6/4) use butt caps.
- `struct DottedRule: View { init(_ dots: Dots = .sub, color: Color = .kk.inkMuted) }` — a horizontal line stroked with `dots.style`.
- `struct SectionHeader: View { init(number: Int, kicker: String, title: String?) }` — `DottedRule(.section, color: .kk.ink)`, then "01 · SIGN IN" in `Font.kk.kicker` (`ink-muted`), then the title in `Font.kk.display` or none. Match `apple/design/components/SectionHeader/README.md`.
- `struct TicketShape: InsettableShape { var stubWidth: CGFloat = 108; var notchRadius: CGFloat = 8; var cornerRadius: CGFloat = Metrics.radiusMd }` — rounded rect with half-round notches top and bottom at the stub's perforation line; plus `var perforation: Path` helper for the dotted line. Match `apple/design/components/Objects/README.md`.

- [ ] **Step 1: Write failing tests** in `ThemeTests.swift`:
  - `paletteMatchesTokensJSON` — load `apple/design/tokens.json` via `#filePath` (`../../../design/tokens.json` from the test file), and `#expect` every `color.tokens[].name` exists in `Palette.tokens` with identical light/dark strings, and no extra keys.
  - `colorParserHandlesHexAndRGBA` — `#c8460f` → (200, 70, 15, 1); `rgba(242, 194, 48, 0.35)` → alpha 0.35.
  - `dotsMatchTokensJSON` — each `Dots` case's dot size and pitch equal the tokens.json `dots` values.
  - `ticketNotchesAreInPath` — `TicketShape().path(in: 400×200)` does not contain the point at the perforation x, y = 2 (inside the top notch) and does contain the centre.
- [ ] **Step 2: Run** `swift test --filter ThemeTests` → fails.
- [ ] **Step 3: Implement** the Theme files, with a `#Preview` for `SectionHeader`, `DottedRule` (all seven styles) and `TicketShape` in light and dark.
- [ ] **Step 4: Run** `swift test` → pass; iOS build command from Task 1 Step 6 → `BUILD SUCCEEDED`.
- [ ] **Step 5: Commit** — "KarakeepKit: design tokens and shared shapes".

### Task 5: Xcode project and app shell

**Files:** create `apple/Karakeep.xcodeproj/project.pbxproj`, the shared scheme, `Karakeep/KarakeepApp.swift`, `Karakeep/RootView.swift`, `Karakeep/Karakeep.entitlements`, `Karakeep/Assets.xcassets`.

**Interfaces — Consumes:** `Session`, `KeychainCredentialStore`, `Color.kk`. **Produces:** `RootView` switching on `session.state` (Task 6 fills in the screens; here each case shows a placeholder `Text`).

- [ ] **Step 1: Read the team ID** with `security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject` and take the `OU=` value. If none, stop and report.
- [ ] **Step 2: Write `project.pbxproj`** by hand: `objectVersion = 77`, one macOS app target `Karakeep` whose sources are a `PBXFileSystemSynchronizedRootGroup` for `Karakeep/`, an `XCLocalSwiftPackageReference` to `KarakeepKit` with product dependency `KarakeepKit`. Build settings: `PRODUCT_BUNDLE_IDENTIFIER = com.chetu3319.karakeep`, `MACOSX_DEPLOYMENT_TARGET = 27.0`, `SWIFT_VERSION = 6.0`, `CODE_SIGN_STYLE = Automatic`, `DEVELOPMENT_TEAM = <OU>`, `CODE_SIGN_ENTITLEMENTS = Karakeep/Karakeep.entitlements`, `ENABLE_HARDENED_RUNTIME = YES`, `GENERATE_INFOPLIST_FILE = YES`, `INFOPLIST_KEY_CFBundleDisplayName = Karakeep`, `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon`. Shared scheme `Karakeep` with build + run.
- [ ] **Step 3: Entitlements** — `com.apple.security.app-sandbox` true, `com.apple.security.network.client` true, nothing else. Asset catalog: empty `AppIcon` set and `AccentColor` = signal (#c8460f light / #ff7a3d dark).
- [ ] **Step 4: App entry** — `@main struct KarakeepApp: App` with one `WindowGroup("Karakeep")` showing `RootView`, `.defaultSize(width: 960, height: 660)`; owns `@State var session = Session(store: KeychainCredentialStore())`, calls `await session.restore()` in `.task`, injects via `.environment(session)`. `RootView` background `Color.kk.paper` ignoring safe area.
- [ ] **Step 5: Verify** — `xcodebuild -project apple/Karakeep.xcodeproj -list` lists target and scheme; `xcodebuild -project apple/Karakeep.xcodeproj -scheme Karakeep -destination 'platform=macOS' build` → `BUILD SUCCEEDED`; `codesign -d --entitlements - <built app>` shows exactly the two entitlements. If automatic signing fails for lack of a provisioning profile, report the exact error; do not switch to another team or turn signing off.
- [ ] **Step 6: Commit** — "Mac app: Xcode project and shell".

### Task 6: Screens, README, done-when check

**Files:** create `Karakeep/SignInView.swift`, `Karakeep/AccountTicketView.swift`, `Karakeep/ReconnectView.swift`, `apple/README.md`; modify `RootView.swift`.

**Interfaces — Consumes:** `Session` (state, `savedAddress`, `signIn`, `retry`, `signOut`), `KarakeepError.message`, `SectionHeader`, `DottedRule`, `TicketShape`, `Color.kk`, `Font.kk`, `Metrics`.

`RootView` mapping: `.signedOut`, `.signingIn`, `.failed(e)` where `e != .unreachable` or no saved key → `SignInView` (shows `e.message`); `.failed(.unreachable)` with a saved key → `ReconnectView`; `.signedIn(user)` → `AccountTicketView(user:)`.

- [ ] **Step 1: `SignInView`** — layout and copy exactly as the spec's sign-in sketch: `SectionHeader(number: 1, kicker: "Sign in", title: "Karakeep")`, tagline "Read it, mark it, keep it." in `Font.kk.callout` / `inkMuted`; `Form`-free grid of mono labels `SERVER` / `API KEY` with a system `TextField` (prefilled from `savedAddress`, placeholder `https://karakeep.example.com`) and `SecureField`; a `Link("Where do I find this?")` to `<parsed address>/settings/api-keys` (shown only while the address field parses), with `.help("In the Karakeep web app: Settings → API keys")`; `Button("Sign in")` `.buttonStyle(.borderedProminent)`, `.keyboardShortcut(.defaultAction)`, disabled while either field is empty or `.signingIn` (shows `ProgressView` in place). Error line under the fields: `Image(systemName: "exclamationmark.triangle.fill")` in system red + `Text(error.message)` in `ink`. Content column max width 480, centred. Text fields keep the address on error.
- [ ] **Step 2: `AccountTicketView`** — kicker "ACCOUNT" with `person.crop.square` symbol above a ticket: `TicketShape` filled `paper`, stroked `hairline`, `key-lip` (2 pt solid offset in `keyEdge`, no blur); body: `user.displayName` in `Font.kk.readingTitle` at 20 pt, `email` in kicker style, then printed-form rows `SERVER` (address), `SIGNED IN` (today, `.dateTime.day().month(.abbreviated).year(.twoDigits)`), each separated by `DottedRule(.sub)`; stub filled `signalSoft` with "No." and the first four characters of `user.id` uppercased in `Font.kk.numeral`, foot "Karakeep". Below: system `Button("Sign out")`. Width ≈ 520. Match `apple/design/components/Objects/preview.html` (the link ticket).
- [ ] **Step 3: `ReconnectView`** — `SectionHeader(number: 1, kicker: "Offline", title: nil)`, `KarakeepError.unreachable.message`, buttons `Retry` (prominent, default action) and `Sign out`.
- [ ] **Step 4: SwiftUI previews** for each view in light and dark, using `InMemoryCredentialStore` and a stub `KarakeepAPI` (no network).
- [ ] **Step 5: Build** — `xcodebuild … -scheme Karakeep build` → `BUILD SUCCEEDED`; `swift test` in the package → pass.
- [ ] **Step 6: Launch smoke test (no sign-in)** — `open` the built app; confirm with `pgrep -x Karakeep` that it is running; quit it. Do not take screenshots (needs owner sign-off) and do not enter credentials.
- [ ] **Step 7: `apple/README.md`** — under 40 lines: what's here, open `Karakeep.xcodeproj` in Xcode and press Run, `swift test` in `KarakeepKit`, where the design guide lives, the key-handling rule.
- [ ] **Step 8: Commit** — "Mac app: sign-in and account screens".
- [ ] **Step 9: Hand to the owner** for the done-when check (owner does it, not an agent): sign in with their server and key → name shows; quit and relaunch → still signed in; Sign out → sign-in screen with the address kept; turn Tailscale off and relaunch → Offline screen with Retry.
