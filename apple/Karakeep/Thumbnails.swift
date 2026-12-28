import ImageIO
import KarakeepKit
import SwiftUI
import UniformTypeIdentifiers

extension EnvironmentValues {
    /// Where the list's small pictures are kept between launches. Nil in tests and previews, so they leave nothing behind.
    @Entry var thumbnailFolder: URL?
}

/// The list's small pictures. The server only has them at full size, so each is fetched once, and a small copy is kept.
@MainActor
final class Thumbnails {
    /// Enough for the largest one drawn, at two or three pixels to a point.
    nonisolated static let side = 192

    private let kept: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 300
        return cache
    }()
    /// Assets the server has no picture for. Not asked for again while the window lives.
    private var missing: Set<String> = []

    subscript(thumbnail: Bookmark.Thumbnail) -> CGImage? { kept.object(forKey: thumbnail.assetID as NSString) }

    func isMissing(_ thumbnail: Bookmark.Thumbnail) -> Bool { missing.contains(thumbnail.assetID) }

    /// Nil when there is no picture, when the server can't be reached, or when the row has gone before it came.
    func load(_ thumbnail: Bookmark.Thumbnail, from library: Library, folder: URL?) async -> CGImage? {
        if let image = self[thumbnail] { return image }
        let file = folder.map { Self.file(for: thumbnail.assetID, in: $0) }
        var image: CGImage?
        if let file { image = await Self.read(file) }
        if image == nil {
            // A row scrolled past quickly asks for nothing.
            try? await Task.sleep(for: .milliseconds(80))
            if Task.isCancelled { return nil }
            do {
                let data = try await library.assetData(id: thumbnail.assetID)
                image = await Self.make(data, isPage: thumbnail.isPage)
                if image == nil { missing.insert(thumbnail.assetID) }
            } catch {
                if case .server = error { missing.insert(thumbnail.assetID) }
            }
            // Signing out empties the folder, and nothing may be put there after.
            if let file, let image, !Task.isCancelled { await Self.write(image, to: file) }
        }
        if let image { kept.setObject(image, forKey: thumbnail.assetID as NSString) }
        return image
    }

    // MARK: Small copies

    /// A square of `side` pixels, or smaller if the picture is. From the middle, or from the top of a page.
    @concurrent nonisolated static func make(_ data: Data, isPage: Bool) async -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        // The shorter side is what fills the square. A very long picture is not worth the memory.
        let longer = min(side * max(width, height) / min(width, height), side * 8)
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longer,
        ] as [CFString: Any] as CFDictionary
        guard let whole = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        let edge = min(whole.width, whole.height)
        let square = CGRect(x: (whole.width - edge) / 2, y: isPage ? 0 : (whole.height - edge) / 2, width: edge, height: edge)
        guard let cropped = whole.cropping(to: square) else { return nil }
        // A crop alone would hold on to the whole picture.
        guard let context = CGContext(data: nil, width: edge, height: edge, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: edge, height: edge))
        return context.makeImage()
    }

    // MARK: Between launches

    /// The id comes from the server, so it is never used as a path.
    nonisolated static func file(for id: String, in folder: URL) -> URL {
        let name = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "_"
        return folder.appending(path: name + ".heic", directoryHint: .notDirectory)
    }

    @concurrent nonisolated private static func read(_ file: URL) async -> CGImage? {
        guard let data = try? Data(contentsOf: file), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    @concurrent nonisolated private static func write(_ image: CGImage, to file: URL) async {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? (data as Data).write(to: file, options: .atomic)
    }

    nonisolated static func empty(_ folder: URL?) {
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }
}

/// The square at the end of a bookmark's row. `paper-sunk` holds its place until the picture comes; without one it goes.
struct RowThumbnail: View {
    let thumbnail: Bookmark.Thumbnail
    let library: Library
    let thumbnails: Thumbnails
    @Environment(\.thumbnailFolder) private var folder
    @State private var loaded: (thumbnail: Bookmark.Thumbnail, image: CGImage?)?

    var body: some View {
        let isLoaded = loaded?.thumbnail == thumbnail
        let image = isLoaded ? loaded?.image : thumbnails[thumbnail]
        ZStack {
            // Something to hang the task on when there is nothing to draw.
            Color.clear.frame(width: 0, height: 0)
            if image != nil || !(isLoaded || thumbnails.isMissing(thumbnail)) {
                let shape = RoundedRectangle(cornerRadius: Metrics.radiusSm)
                Color.kk.paperSunk
                    .overlay {
                        if let image { Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill() }
                    }
                .clipShape(shape)
                .overlay { shape.strokeBorder(Color.kk.hairline, lineWidth: 1) }
            }
        }
        .accessibilityHidden(true)
        .task(id: thumbnail) {
            let image = await thumbnails.load(thumbnail, from: library, folder: folder)
            if !Task.isCancelled { loaded = (thumbnail, image) }
        }
    }
}
