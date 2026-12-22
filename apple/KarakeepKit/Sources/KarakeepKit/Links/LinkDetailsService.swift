import CryptoKit
import Foundation

/// Asks one web page for its details. The app's own is `LinkPresentationFetcher`; tests use a stub.
public protocol LinkDetailsFetching: Sendable {
    func fetch(_ url: URL) async throws -> LinkDetails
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
        var savedAt: Date
        var details: LinkDetails?
    }

    private struct TimedOut: Error {}

    private static let detailsLifetime: TimeInterval = 30 * 24 * 3600
    private static let failureLifetime: TimeInterval = 3600

    private let fetcher: any LinkDetailsFetching
    private let directory: URL
    private let timeout: Duration
    private let delay: Duration
    private let now: @Sendable () -> Date

    /// - Parameter delay: How long a bookmark must stay chosen before its site is contacted.
    public init(fetcher: any LinkDetailsFetching = LinkPresentationFetcher(),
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
        guard let url = bookmark.addressToFill else { return nil }
        if let entry = entry(for: url) { return entry.details?.filling(bookmark) }
        do {
            try await Task.sleep(for: delay)
            let details = try await fetch(url)
            save(Entry(savedAt: now(), details: details), for: url)
            return details.filling(bookmark)
        } catch {
            // Leaving a bookmark says nothing about its site.
            if !Task.isCancelled { save(Entry(savedAt: now(), details: nil), for: url) }
            return nil
        }
    }

    /// Stops waiting at the time limit or on cancellation, even if the fetcher is slow to notice either.
    private func fetch(_ url: URL) async throws -> LinkDetails {
        let (answers, continuation) = AsyncThrowingStream<LinkDetails, any Error>.makeStream()
        let work = Task { [fetcher] in
            do {
                continuation.yield(try await fetcher.fetch(url))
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

    private func entry(for url: URL) -> Entry? {
        guard let data = try? Data(contentsOf: file(for: url)),
              let entry = try? PropertyListDecoder().decode(Entry.self, from: data) else { return nil }
        let lifetime = entry.details == nil ? Self.failureLifetime : Self.detailsLifetime
        return now().timeIntervalSince(entry.savedAt) < lifetime ? entry : nil
    }

    private func save(_ entry: Entry, for url: URL) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(entry) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file(for: url), options: .atomic)
    }

    /// Named by hash, so the folder does not list the addresses.
    private func file(for url: URL) -> URL {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: name, directoryHint: .notDirectory)
    }
}
