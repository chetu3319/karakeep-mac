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

/// A picture shown whole, at its own proportions, as wide as the column allows. One too tall or too small for that stands in
/// the middle of `paper-sunk`, which also holds the place until there is a picture.
struct PictureFrame: View {
    let image: CGImage?
    var maxHeight: CGFloat = 360

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusSm)
        // Most sites make their preview pictures 1200 x 630, so a page seldom moves when one arrives.
        WholePicture(size: image.map { CGSize(width: $0.width, height: $0.height) } ?? CGSize(width: 1200, height: 630),
                     maxHeight: maxHeight) {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
            } else {
                Color.clear
            }
        }
        .background(Color.kk.paperSunk)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.kk.hairline, lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

/// Takes the full width, and the height that a picture of `size` pixels then needs. The picture is never cropped, nor drawn
/// larger than a point to a pixel.
struct WholePicture: Layout {
    let size: CGSize
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: size).width
        return CGSize(width: width, height: fitted(in: width).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let fitted = ProposedViewSize(fitted(in: bounds.width))
        for subview in subviews { subview.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: fitted) }
    }

    func fitted(in width: CGFloat) -> CGSize {
        guard size.width > 0, size.height > 0 else { return .zero }
        let scale = max(0, min(width / size.width, maxHeight / size.height, 1))
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}

/// A saved picture from the Karakeep server, in a frame.
struct AssetImage: View {
    let id: String
    let library: Library
    let images: ImageCache
    var maxHeight: CGFloat = 360
    /// Called when there is no picture to show, so the caller can drop the space.
    let onFailure: () -> Void

    var body: some View {
        AssetPicture(id: id, library: library, images: images, onFailure: onFailure) {
            PictureFrame(image: $0, maxHeight: maxHeight)
        }
    }
}

/// Loads a saved picture for `content` to draw, which gets nil until there is one.
struct AssetPicture<Content: View>: View {
    let id: String
    let library: Library
    let images: ImageCache
    let onFailure: () -> Void
    @ViewBuilder let content: (CGImage?) -> Content

    /// The picture last loaded, and which asset it belongs to.
    @State private var loaded: (id: String, image: CGImage)?

    var body: some View {
        let image = loaded?.id == id ? loaded?.image : images[id]
        ZStack {
            // Something to hang the task on when `content` draws nothing yet.
            Color.clear.frame(width: 0, height: 0)
            content(image)
        }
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
