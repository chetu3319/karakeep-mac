import Foundation
import ImageIO

/// The app's fetcher: the page reader for every link, and beside it the site's own public answer for videos and posts.
/// It never sees the API key, and its session keeps no cookies or passwords.
public struct SiteFetcher: LinkDetailsFetching {
    private static let replyLimit = 1024 * 1024
    private static let pictureLimit = 10 * 1024 * 1024
    private static let pictureCount = 4

    private struct VideoAnswer: Decodable {
        let title: String?
        // Spelled as oEmbed spells it.
        let author_name: String?
    }

    private let session: URLSession
    private let page: any LinkDetailsFetching

    public init(session: URLSession = {
                    let configuration = URLSessionConfiguration.ephemeral
                    configuration.httpCookieStorage = nil
                    configuration.httpShouldSetCookies = false
                    configuration.urlCredentialStorage = nil
                    return URLSession(configuration: configuration)
                }(),
                page: any LinkDetailsFetching = LinkPresentationFetcher()) {
        self.session = session
        self.page = page
    }

    public func fetch(_ url: URL) async throws -> LinkDetails {
        if let video = VideoLink(url) { return try await fetch(url, video: video) }
        if let post = PostLink(url) { return try await fetch(url, post: post) }
        return try await page.fetch(url)
    }

    public func icon(at url: URL) async throws -> Data {
        guard ["http", "https", "data"].contains(url.scheme?.lowercased()) else { throw URLError(.unsupportedURL) }
        let data = try await data(at: url, limit: Self.replyLimit)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetType(source) != nil,
              CGImageSourceGetCount(source) > 0 else { throw URLError(.cannotDecodeContentData) }
        return data
    }

    // MARK: Videos

    /// The page reader gives YouTube's channel name as the title, so oEmbed's words win.
    private func fetch(_ url: URL, video: VideoLink) async throws -> LinkDetails {
        let endpoint = video.site == .youTube ? "https://www.youtube.com/oembed" : "https://vimeo.com/api/oembed.json"
        let request = URL(string: endpoint)!.appending(queryItems: [
            URLQueryItem(name: "format", value: "json"), URLQueryItem(name: "url", value: video.pageURL.absoluteString),
        ])
        async let still = still(of: video)
        let (page, answer) = try await both(url) {
            try JSONDecoder().decode(VideoAnswer.self, from: await data(at: request, limit: Self.replyLimit))
        }
        var details = page ?? LinkDetails()
        details.title = Bookmark.clean(answer?.title) ?? details.title
        details.author = Bookmark.clean(answer?.author_name)
        details.picture = await still ?? details.picture
        details.isPartial = page == nil || answer == nil
        return details
    }

    /// YouTube's own picture of a video. The one on its page has a play button drawn on it.
    private func still(of video: VideoLink) async -> Data? {
        guard video.site == .youTube else { return nil }
        // Not every video has the large one.
        for name in ["maxresdefault", "hqdefault"] {
            let url = URL(string: "https://i.ytimg.com/vi/\(video.id)/\(name).jpg")!
            if let data = try? await data(at: url, limit: Self.pictureLimit) { return data }
        }
        return nil
    }

    // MARK: Posts

    private func fetch(_ url: URL, post: PostLink) async throws -> LinkDetails {
        guard let request = PostAnswer.request(for: post) else {
            var details = try await page.fetch(url)
            // Instagram's icon is its logo, not the author's face.
            details.post = PostDetails(author: Self.author(inTitle: details.title), handle: post.handle, avatar: post.site == .threads ? details.icon : nil,
                                       pictures: details.picture.map { [$0] } ?? [])
            return details
        }
        let (page, answer) = try await both(url) {
            try PostAnswer(await data(at: request, limit: Self.replyLimit), from: post)
        }
        var details = page ?? LinkDetails()
        details.isPartial = page == nil || answer == nil
        guard let answer else { return details }
        var found = PostDetails(author: answer.author, handle: answer.handle, text: answer.text, date: answer.date)
        if post.site == .x {
            // X's quotation has no pictures, but its page gives the post's first. Only a page without one has the author's photo
            // for its icon; the others have X's logo.
            found.avatar = page?.picture == nil ? page?.icon : nil
            found.pictures = page?.picture.map { [$0] } ?? []
        } else {
            async let avatar = pictures(answer.avatar.map { [$0] } ?? [])
            async let pictures = pictures(answer.pictures)
            found.avatar = await avatar.first
            found.pictures = await pictures
            try Task.checkCancellation()
        }
        details.post = found
        // The page's own title for a post is its count of likes.
        if found.text != nil { details.title = nil }
        return details
    }

    /// Whoever a page titled "Some One on Instagram" or "Some One (@someone) on Threads" is by.
    private static func author(inTitle title: String?) -> String? {
        let name = title?.wholeMatch(of: /(.+?)(?: \(@[^)]*\))? on (?:Instagram|Threads)/)?.1
        return Bookmark.clean(name.map(String.init))
    }

    // MARK: Network

    /// The page and the site's answer at once. Either may fail and leave the other.
    private func both<Answer: Sendable>(_ url: URL, _ lookUp: @escaping @Sendable () async throws -> Answer)
        async throws -> (LinkDetails?, Answer?) {
        async let pageResult = Self.result { try await page.fetch(url) }
        async let answerResult = Self.result(lookUp)
        let (read, answer) = await (pageResult, answerResult)
        try Task.checkCancellation()
        if case .failure(let error) = read, case .failure = answer { throw error }
        return (try? read.get(), try? answer.get())
    }

    private static func result<T: Sendable>(_ work: @Sendable () async throws -> T) async -> Result<T, any Error> {
        do {
            return .success(try await work())
        } catch {
            return .failure(error)
        }
    }

    /// The first few that are on https and can be had, in their order.
    private func pictures(_ urls: [URL]) async -> [Data] {
        await withTaskGroup(of: (Int, Data?).self) { group in
            for (index, url) in urls.filter({ $0.scheme?.lowercased() == "https" }).prefix(Self.pictureCount).enumerated() {
                group.addTask { (index, try? await data(at: url, limit: Self.pictureLimit)) }
            }
            var found: [Int: Data] = [:]
            for await (index, data) in group { found[index] = data }
            return found.sorted { $0.key < $1.key }.map(\.value)
        }
    }

    /// Nothing but a 200 within the limit; an address that carries its own bytes has no status.
    private func data(at url: URL, limit: Int) async throws -> Data {
        let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 10),
                                                      delegate: SizeLimit(limit))
        guard url.scheme?.lowercased() == "data" || (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        guard !data.isEmpty, data.count <= limit else { throw URLError(.cannotDecodeContentData) }
        return data
    }
}
