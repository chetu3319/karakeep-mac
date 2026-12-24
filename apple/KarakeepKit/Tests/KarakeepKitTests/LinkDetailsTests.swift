import Foundation
import Testing
@testable import KarakeepKit

/// Answers from closures and notes what it was asked for.
private final class StubFetcher: LinkDetailsFetching, @unchecked Sendable {
    private let lock = NSLock()
    private var _asked: [URL] = []
    private var answer: @Sendable () async throws -> LinkDetails
    private var _askedIcons: [URL] = []
    private var iconAnswer: (@Sendable () async throws -> Data)?
    var asked: [URL] { lock.withLock { _asked } }
    var askedIcons: [URL] { lock.withLock { _askedIcons } }

    init(_ answer: @escaping @Sendable () async throws -> LinkDetails) { self.answer = answer }
    func setAnswer(_ new: @escaping @Sendable () async throws -> LinkDetails) { lock.withLock { answer = new } }

    func fetch(_ url: URL) async throws -> LinkDetails {
        let answer = lock.withLock { _asked.append(url); return self.answer }
        return try await answer()
    }

    func setIcon(_ new: (@Sendable () async throws -> Data)?) { lock.withLock { iconAnswer = new } }

    /// Fails until told otherwise, as a fetcher without icons does.
    func icon(at url: URL) async throws -> Data {
        let answer = lock.withLock { _askedIcons.append(url); return iconAnswer }
        guard let answer else { throw Refused() }
        return try await answer()
    }
}

private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var _now = Date(timeIntervalSince1970: 1_000_000)
    var now: Date { lock.withLock { _now } }
    func advance(_ seconds: TimeInterval) { lock.withLock { _now += seconds } }
}

private struct Refused: Error {}

private let found = LinkDetails(title: "Found title", picture: Data("picture".utf8), icon: Data("icon".utf8))

private let favicon = "https://example.test/i.png"
private let saved = Data("saved icon".utf8)

private func link(_ address: String = "https://example.test/a", title: String? = nil, crawled: String? = nil,
                  picture: String? = nil, icon: String? = nil, author: String? = nil) -> Bookmark {
    Bookmark(id: "b", createdAt: Date(timeIntervalSince1970: 0), title: title, content: .link(LinkContent(
        url: URL(string: address)!, title: crawled, imageAssetId: picture, favicon: icon.flatMap(URL.init(string:)),
        author: author)))
}

@Suite struct LinkDetailsTests {
    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "karakeep-link-details-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let clock = Clock()

    private func service(_ fetcher: StubFetcher, timeout: Duration = .seconds(5), delay: Duration = .zero) -> LinkDetailsService {
        LinkDetailsService(fetcher: fetcher, directory: directory, timeout: timeout, delay: delay, now: { [clock] in clock.now })
    }

    private func removeDirectory() { try? FileManager.default.removeItem(at: directory) }

    // MARK: Precedence

    @Test func savedValuesWin() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { found }
        let service = service(fetcher)
        #expect(await service.details(for: link()) == found)
        #expect(await service.details(for: link(title: "Mine")) == LinkDetails(picture: found.picture, icon: found.icon))
        #expect(await service.details(for: link(crawled: "Crawled")) == LinkDetails(picture: found.picture, icon: found.icon))
        #expect(await service.details(for: link(picture: "a1")) == LinkDetails(title: found.title, icon: found.icon))
        #expect(await service.details(for: link(icon: "https://example.test/i.png")) == found)
    }

    @Test func displayTitleTakesTheFoundOneOnlyWhenNoneIsSaved() {
        #expect(link().displayTitle(filledFrom: found) == "Found title")
        #expect(link().displayTitle(filledFrom: LinkDetails(title: "  ")) == "https://example.test/a")
        #expect(link().displayTitle(filledFrom: nil) == "https://example.test/a")
        #expect(link(title: "Mine").displayTitle(filledFrom: found) == "Mine")
        #expect(link(title: " ", crawled: "Crawled").displayTitle(filledFrom: found) == "Crawled")
    }

    // MARK: What is fetched

    @Test func aLinkWithNothingMissingAsksOnlyForItsIcon() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { found }
        fetcher.setIcon { saved }
        let full = link(title: "T", picture: "a1", icon: favicon)
        #expect(await service(fetcher).details(for: full) == LinkDetails(icon: saved))
        #expect(fetcher.asked.isEmpty && fetcher.askedIcons.map(\.absoluteString) == [favicon])
    }

    // MARK: Icons

    @Test func theSavedIconWinsOverThePages() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { found }
        fetcher.setIcon { saved }
        #expect(await service(fetcher).details(for: link(icon: favicon))?.icon == saved)
    }

    @Test func oneSitesIconIsFetchedOnce() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { found }
        fetcher.setIcon { saved }
        let service = service(fetcher)
        for address in ["https://example.test/a", "https://example.test/b"] {
            #expect(await service.details(for: link(address, title: "T", picture: "a1", icon: favicon))?.icon == saved)
        }
        #expect(fetcher.askedIcons.count == 1)
    }

    @Test func aBrokenSavedIconLeavesThePagesAndIsNotTriedForAnHour() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { found }
        let full = link(title: "T", picture: "a1", icon: favicon)
        for _ in 0..<2 { #expect(await service(fetcher).details(for: full) == LinkDetails(icon: found.icon)) }
        #expect(fetcher.asked.count == 1 && fetcher.askedIcons.count == 1)
        clock.advance(3601)
        fetcher.setIcon { saved }
        #expect(await service(fetcher).details(for: full) == LinkDetails(icon: saved))
    }

    @Test func aFailedPageStillGivesTheIcon() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { throw Refused() }
        fetcher.setIcon { saved }
        #expect(await service(fetcher).details(for: link(icon: favicon)) == LinkDetails(icon: saved))
    }

    @Test func aSlowIconIsNotWaitedForPastTheLimit() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { found }
        fetcher.setIcon { await deaf(); return saved }
        let start = ContinuousClock.now
        #expect(await service(fetcher, timeout: .milliseconds(50)).details(for: link(icon: favicon)) == found)
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    // MARK: Videos, posts and authors

    @Test(arguments: ["https://youtu.be/abcDEF_-123", "https://x.com/a/status/1"])
    func theirPagesAreAskedEvenWithNothingUnsaved(address: String) async {
        defer { removeDirectory() }
        let post = PostDetails(text: "Words")
        let fetcher = StubFetcher { LinkDetails(author: "Them", post: post) }
        fetcher.setIcon { saved }
        let details = await service(fetcher).details(for: link(address, title: "T", picture: "a1", icon: favicon))
        #expect(details == LinkDetails(icon: saved, author: "Them", post: post))
        #expect(fetcher.asked.count == 1)
    }

    @Test func aSavedAuthorWins() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { LinkDetails(author: "Found") }
        fetcher.setIcon { saved }
        let video = link("https://youtu.be/abcDEF_-123", title: "T", picture: "a1", icon: favicon, author: "Saved")
        #expect(await service(fetcher).details(for: video) == LinkDetails(icon: saved))
        #expect(fetcher.asked.isEmpty)
    }

    /// Entries from before icons and posts lack them, so they are not believed.
    @Test func entriesOfAnotherVersionAreFetchedAgain() async throws {
        defer { removeDirectory() }
        _ = await service(StubFetcher { found }).details(for: link())
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        for version in [nil, 1] as [Int?] {
            var old: [String: Any] = ["savedAt": clock.now, "details": ["title": "Old"]]
            old["version"] = version
            for file in files {
                try PropertyListSerialization.data(fromPropertyList: old, format: .binary, options: 0).write(to: file)
            }
            let fetcher = StubFetcher { found }
            #expect(await service(fetcher).details(for: link()) == found)
            #expect(fetcher.asked.count == 1)
        }
    }

    @Test(arguments: ["file:///etc/hosts", "ftp://example.test/a", "javascript:alert(1)", "mailto:a@example.test", "/a", "https:///a"])
    func otherAddressesAreNotFetched(address: String) async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { found }
        #expect(await service(fetcher).details(for: link(address)) == nil)
        #expect(fetcher.asked.isEmpty)
    }

    @Test(arguments: ["http://example.test/a", "HTTPS://example.test/a"]) func webAddressesAreFetched(address: String) async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { found }
        #expect(await service(fetcher).details(for: link(address)) == found)
    }

    @Test func otherKindsAreNotFetched() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { found }
        let service = service(fetcher)
        for content: BookmarkContent in [.text(TextContent(text: "https://example.test")),
                                         .asset(AssetContent(assetType: "pdf", assetId: "a")), .unknown(type: "x")] {
            #expect(await service.details(for: Bookmark(id: "b", createdAt: .now, content: content)) == nil)
        }
        #expect(fetcher.asked.isEmpty)
    }

    // MARK: Cache

    @Test func foundDetailsAreKeptOnDisk() async {
        defer { removeDirectory() }
        #expect(await service(StubFetcher { found }).details(for: link()) == found)
        // A second launch, offline.
        let later = StubFetcher { throw Refused() }
        #expect(await service(later).details(for: link()) == found)
        #expect(later.asked.isEmpty)
    }

    @Test func oldDetailsAreFetchedAgain() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { found }
        let service = service(fetcher)
        _ = await service.details(for: link())
        clock.advance(31 * 24 * 3600)
        fetcher.setAnswer { LinkDetails(title: "New") }
        #expect(await service.details(for: link())?.title == "New")
        #expect(fetcher.asked.count == 2)
    }

    /// A site's lookup that was down for a minute must not cost a post its words for a month.
    @Test func partOfAnAnswerIsAskedForAgainInAnHour() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher {
            var part = LinkDetails(title: "Part")
            part.isPartial = true
            return part
        }
        let service = service(fetcher)
        #expect(await service.details(for: link()) == LinkDetails(title: "Part"))
        _ = await service.details(for: link())
        #expect(fetcher.asked.count == 1)
        clock.advance(3601)
        fetcher.setAnswer { found }
        #expect(await service.details(for: link()) == found)
    }

    @Test func aDamagedCacheFileIsReplaced() async throws {
        defer { removeDirectory() }
        _ = await service(StubFetcher { found }).details(for: link())
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            try Data("junk".utf8).write(to: file)
        }
        let fetcher = StubFetcher { found }
        #expect(await service(fetcher).details(for: link()) == found)
        #expect(fetcher.asked.count == 1)
    }

    @Test func cacheFileNamesDoNotShowTheAddress() async throws {
        defer { removeDirectory() }
        _ = await service(StubFetcher { found }).details(for: link("https://example.test/secret"))
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(names.count == 1)
        #expect(!names.contains { $0.contains("example") || $0.contains("secret") })
    }

    // MARK: Failure, timeout, cancellation

    @Test func aFailureIsNotTriedAgainForAnHour() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { throw Refused() }
        #expect(await service(fetcher).details(for: link()) == nil)
        #expect(await service(fetcher).details(for: link()) == nil)
        #expect(fetcher.asked.count == 1)
        clock.advance(3601)
        fetcher.setAnswer { found }
        #expect(await service(fetcher).details(for: link()) == found)
    }

    /// The system's fetch has been seen to ignore its own time limit, so ours must not wait for it.
    @Test func aFetchThatNeverAnswersTimesOut() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { await deaf(); return found }
        let start = ContinuousClock.now
        #expect(await service(fetcher, timeout: .milliseconds(50)).details(for: link()) == nil)
        #expect(ContinuousClock.now - start < .seconds(2))
        #expect(await service(fetcher).details(for: link()) == nil)
        #expect(fetcher.asked.count == 1)
    }

    @Test func cancellingReturnsAtOnceAndIsNotAFailure() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { await deaf(); return found }
        let service = service(fetcher, timeout: .seconds(60))
        let task = Task { await service.details(for: link()) }
        while fetcher.asked.isEmpty { await Task.yield() }
        let start = ContinuousClock.now
        task.cancel()
        #expect(await task.value == nil)
        #expect(ContinuousClock.now - start < .seconds(2))
        fetcher.setAnswer { found }
        #expect(await service.details(for: link()) == found)
    }

    /// Moving quickly down the list must not call on every site passed.
    @Test func leavingBeforeTheDelayFetchesNothing() async {
        defer { removeDirectory() }
        let fetcher = StubFetcher { found }
        let service = service(fetcher, delay: .seconds(30))
        let task = Task { await service.details(for: link()) }
        try? await Task.sleep(for: .milliseconds(20))
        task.cancel()
        #expect(await task.value == nil)
        #expect(fetcher.asked.isEmpty)
    }
}

/// Three seconds that no cancellation shortens.
private func deaf() async {
    await withCheckedContinuation { c in
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { c.resume() }
    }
}
