import CryptoKit
import Foundation

/// Asks one web page for its details. The app's own is `SiteFetcher`; tests use a stub.
public protocol LinkDetailsFetching: Sendable {
    func fetch(_ url: URL) async throws -> LinkDetails
    /// The bytes of a site's icon at a known address.
    func icon(at url: URL) async throws -> Data
}

extension LinkDetailsFetching {
    /// A fetcher that only reads pages has no way to get one.
    public func icon(at url: URL) async throws -> Data { throw URLError(.unsupportedURL) }
}

/// Finds what Karakeep did not save for a link. It never sees the API key and never writes to the server.
public protocol LinkDetailsProviding: Sendable {
    /// The missing parts of `bookmark`, or nil when nothing is missing, found or allowed.
    func details(for bookmark: Bookmark) async -> LinkDetails?
}

/// Fetches details once per address and keeps them on disk, failures included.
public actor LinkDetailsService: LinkDetailsProviding {
    /// One cache file. `details` is nil for a fetch that failed.
    private struct Entry: Codable {
        /// Entries of another version lack parts that are looked for now.
        var version: Int?
        var savedAt: Date
        var details: LinkDetails?
    }

    /// One thing to fetch and keep: a page, or a site's saved icon, which many bookmarks share.
    private enum Wanted: Sendable {
        case page(URL), icon(URL)

        var key: String {
            switch self {
            case .page(let url): url.absoluteString
            case .icon(let url): "icon \(url.absoluteString)"
            }
        }
    }

    private struct TimedOut: Error {}

    private static let version = 2

    private static let detailsLifetime: TimeInterval = 30 * 24 * 3600
    private static let failureLifetime: TimeInterval = 3600

    private let fetcher: any LinkDetailsFetching
    private let directory: URL
    private let timeout: Duration
    private let delay: Duration
    private let now: @Sendable () -> Date

    /// - Parameter delay: How long a bookmark must stay chosen before its site is contacted.
    public init(fetcher: any LinkDetailsFetching = SiteFetcher(),
                directory: URL = .cachesDirectory.appending(path: "LinkDetails", directoryHint: .isDirectory),
                timeout: Duration = .seconds(15), delay: Duration = .milliseconds(300),
                now: @escaping @Sendable () -> Date = { .now }) {
        self.fetcher = fetcher
        self.directory = directory
        self.timeout = timeout
        self.delay = delay
        self.now = now
    }

    public func details(for bookmark: Bookmark) async -> LinkDetails? {
        guard let url = bookmark.addressToFill, case .link(let link) = bookmark.content else { return nil }
        let page = Wanted.page(url), icon = link.favicon.map(Wanted.icon)
        let needsPage = bookmark.needsPage
        // A saved icon that could not be had leaves the page's.
        let iconFailed = icon.flatMap { entry(for: $0) }.map { $0.details == nil } ?? false
        let first = [needsPage || iconFailed ? page : nil, icon].compactMap { $0 }
        if first.contains(where: { entry(for: $0) == nil }) {
            guard (try? await Task.sleep(for: delay)) != nil else { return nil }
        }
        async let pageAnswer = answer(needsPage ? page : nil)
        async let iconAnswer = answer(icon)
        var found = await pageAnswer
        let saved = await iconAnswer?.icon
        if !needsPage, saved == nil, !Task.isCancelled { found = await answer(page) }
        guard !Task.isCancelled else { return nil }
        var details = found ?? LinkDetails()
        details.icon = saved ?? details.icon
        return details.filling(bookmark)
    }

    /// The kept answer, or a new one which is then kept. Nil for a failure.
    private func answer(_ wanted: Wanted?) async -> LinkDetails? {
        guard let wanted else { return nil }
        if let entry = entry(for: wanted) { return entry.details }
        do {
            let details = try await fetch(wanted)
            save(Entry(version: Self.version, savedAt: now(), details: details), for: wanted)
            return details
        } catch {
            // Leaving a bookmark says nothing about its site.
            if !Task.isCancelled { save(Entry(version: Self.version, savedAt: now(), details: nil), for: wanted) }
            return nil
        }
    }

    /// Stops waiting at the time limit or on cancellation, even if the fetcher is slow to notice either.
    private func fetch(_ wanted: Wanted) async throws -> LinkDetails {
        let (answers, continuation) = AsyncThrowingStream<LinkDetails, any Error>.makeStream()
        let work = Task { [fetcher] in
            do {
                switch wanted {
                case .page(let url): continuation.yield(try await fetcher.fetch(url))
                case .icon(let url): continuation.yield(LinkDetails(icon: try await fetcher.icon(at: url)))
                }
            } catch {
                continuation.finish(throwing: error)
            }
        }
        let limit = Task { [timeout] in
            try await Task.sleep(for: timeout)
            continuation.finish(throwing: TimedOut())
        }
        defer {
            work.cancel()
            limit.cancel()
        }
        for try await details in answers { return details }
        throw CancellationError()
    }

    // MARK: Disk

    private func entry(for wanted: Wanted) -> Entry? {
        guard let data = try? Data(contentsOf: file(for: wanted)),
              let entry = try? PropertyListDecoder().decode(Entry.self, from: data), entry.version == Self.version
        else { return nil }
        let isWhole = entry.details.map { !$0.isPartial } ?? false
        let lifetime = isWhole ? Self.detailsLifetime : Self.failureLifetime
        return now().timeIntervalSince(entry.savedAt) < lifetime ? entry : nil
    }

    private func save(_ entry: Entry, for wanted: Wanted) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(entry) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file(for: wanted), options: .atomic)
    }

    /// Named by hash, so the folder does not list the addresses.
    private func file(for wanted: Wanted) -> URL {
        let name = SHA256.hash(data: Data(wanted.key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: name, directoryHint: .notDirectory)
    }
}
