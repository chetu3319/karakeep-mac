import ImageIO
import KarakeepKit
import SwiftUI

/// Decoded pictures by asset id, kept while the library window lives.
@MainActor
final class ImageCache {
    private let cache: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 24
        return cache
    }()

    subscript(id: String) -> CGImage? {
        get { cache.object(forKey: id as NSString) }
        set {
            if let newValue { cache.setObject(newValue, forKey: id as NSString) }
        }
    }

    /// The picture, at most 1400 px on its longer side, decoded off the main actor.
    @concurrent nonisolated static func decode(_ data: Data) async -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 1400,
        ] as [CFString: Any] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}

/// The picture at the top of the detail column: full width, cropped to fill, `paper-sunk` until there is one.
struct PictureFrame: View {
    let image: CGImage?

    private static let height: CGFloat = 260

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusMd)
        Color.kk.paperSunk
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            // As an overlay, the filled image cannot widen the column.
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color.kk.hairline, lineWidth: 1) }
            .accessibilityHidden(true)
    }
}

/// A saved picture from the Karakeep server.
struct AssetImage: View {
    let id: String
    let library: Library
    let images: ImageCache
    /// Called when there is no picture to show, so the caller can drop the space.
    let onFailure: () -> Void

    /// The picture last loaded, and which asset it belongs to.
    @State private var loaded: (id: String, image: CGImage)?

    var body: some View {
        let image = loaded?.id == id ? loaded?.image : images[id]
        PictureFrame(image: image)
            .task(id: id) { await load() }
    }

    private func load() async {
        if let image = images[id] {
            loaded = (id, image)
            return
        }
        let data = try? await library.assetData(id: id)
        var image: CGImage?
        if let data { image = await ImageCache.decode(data) }
        // Another bookmark has taken over; a cancelled fetch is not a failed one.
        if Task.isCancelled { return }
        guard let image else { return onFailure() }
        images[id] = image
        loaded = (id, image)
    }
}
