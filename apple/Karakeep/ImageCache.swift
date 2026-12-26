import ImageIO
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
