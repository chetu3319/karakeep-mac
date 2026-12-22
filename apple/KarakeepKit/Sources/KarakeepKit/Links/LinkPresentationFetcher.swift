import Foundation
import LinkPresentation

/// Apple's own page reader. It gives a title, a picture and a site icon; nothing else about a page is known.
public struct LinkPresentationFetcher: LinkDetailsFetching {
    /// Larger pictures are left out rather than kept on disk.
    private static let mediaLimit = 10 * 1024 * 1024

    public init() {}

    public func fetch(_ url: URL) async throws -> LinkDetails {
        let metadata = try await LinkMetadata(fetching: url, timeout: .seconds(15))
        return LinkDetails(title: metadata.title, picture: await Self.media(.image, of: metadata),
                           icon: await Self.media(.icon, of: metadata))
    }

    /// A picture that cannot be read is only missing; the rest still counts.
    private static func media(_ attachment: LinkMetadata.Attachment, of metadata: LinkMetadata) async -> Data? {
        guard let data = try? await metadata.media(attachment, as: Data.self), data.count <= mediaLimit else { return nil }
        return data
    }
}
