import Foundation
import LinkPresentation
import UniformTypeIdentifiers

/// Apple's own page reader. It gives a title, a picture and a site icon; nothing else about a page is known.
public struct LinkPresentationFetcher: LinkDetailsFetching {
    /// Larger pictures are left out rather than kept on disk.
    private static let mediaLimit = 10 * 1024 * 1024

    public init() {}

    public func fetch(_ url: URL) async throws -> LinkDetails {
        #if os(iOS)
        guard #available(iOS 26.4, *) else { return try await Self.fetchBefore26_4(url) }
        #endif
        let metadata = try await LinkMetadata(fetching: url, timeout: .seconds(15))
        return LinkDetails(title: metadata.title, picture: await Self.media(.image, of: metadata),
                           icon: await Self.media(.icon, of: metadata))
    }

    /// A picture that cannot be read is only missing; the rest still counts.
    #if os(iOS)
    @available(iOS 26.4, *)
    #endif
    private static func media(_ attachment: LinkMetadata.Attachment, of metadata: LinkMetadata) async -> Data? {
        guard let data = try? await metadata.media(attachment, as: Data.self), data.count <= mediaLimit else { return nil }
        return data
    }

    #if os(iOS)
    /// The same from the reader iPadOS had before 26.4.
    private static func fetchBefore26_4(_ url: URL) async throws -> LinkDetails {
        let provider = LPMetadataProvider()
        provider.timeout = 15
        let metadata = try await provider.startFetchingMetadata(for: url)
        let picture = await data(of: metadata.imageProvider)
        let icon = await data(of: metadata.iconProvider)
        return LinkDetails(title: metadata.title, picture: picture, icon: icon)
    }

    private static func data(of item: NSItemProvider?) async -> Data? {
        guard let item else { return nil }
        let data: Data? = await withCheckedContinuation { done in
            _ = item.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in done.resume(returning: data) }
        }
        guard let data, data.count <= mediaLimit else { return nil }
        return data
    }
    #endif
}
