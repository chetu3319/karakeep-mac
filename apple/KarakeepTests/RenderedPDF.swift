import AppKit
import KarakeepKit
import PDFKit
import Testing
import Metal
import QuartzCore
import CoreImage
@testable import Karakeep

/// The view as PDFKit's own layers draw them, filter and all. The view is taken out of its window for it, and put back: a layer
/// is drawn by one renderer at a time. Nothing on the screen is captured.
@MainActor func rendered(_ view: MarkedPDFView) async throws -> NSBitmapImageRep {
    let window = try #require(view.window), parent = try #require(view.superview), frame = view.frame
    let size = view.bounds.size, scale = window.backingScaleFactor
    let device = try #require(MTLCreateSystemDefaultDevice()), queue = try #require(device.makeCommandQueue())
    let description = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .bgra8Unorm, width: Int(size.width * scale), height: Int(size.height * scale), mipmapped: false)
    description.usage = [.renderTarget, .shaderRead]
    let texture = try #require(device.makeTexture(descriptor: description))
    let layer = try #require(view.layer)
    view.removeFromSuperview()
    CATransaction.flush()
    let root = CALayer()
    root.frame = CGRect(origin: .zero, size: CGSize(width: size.width * scale, height: size.height * scale))
    let holder = CALayer()
    holder.anchorPoint = .zero
    holder.bounds = CGRect(origin: .zero, size: size)
    holder.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
    root.addSublayer(holder)
    layer.frame = holder.bounds
    holder.addSublayer(layer)
    let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue])
    renderer.layer = root
    renderer.bounds = root.frame
    CATransaction.flush()
    for _ in 0..<3 {
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        try await Task.sleep(for: .milliseconds(60))
    }
    let buffer = try #require(queue.makeCommandBuffer())
    buffer.commit()
    while buffer.status != .completed, buffer.status != .error { try await Task.sleep(for: .milliseconds(5)) }
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let image = try #require(CIImage(mtlTexture: texture, options: [.colorSpace: space]))
    let png = try #require(CIContext().pngRepresentation(of: image, format: .RGBA8, colorSpace: space))
    layer.removeFromSuperlayer()
    parent.addSubview(view)
    view.frame = frame
    return try #require(NSBitmapImageRep(data: png))
}

