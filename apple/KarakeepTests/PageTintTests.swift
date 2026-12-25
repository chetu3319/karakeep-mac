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

@MainActor private struct Pane {
    let reader: PDFReader
    let view: MarkedPDFView
    let window: NSWindow

    init(_ appearance: NSAppearance.Name) async throws {
        let marks: [(String, HighlightColor)] = [("A field guide", .yellow), ("Grain runs the way", .red), ("Weight is given", .blue),
                                                 ("80 gsm", .green)]
        let api = PDFAPI(highlights: marks.enumerated().map { index, mark in
            Highlight(id: "\(index)", bookmarkId: "b3", startOffset: 0, endOffset: 0, color: mark.1, text: mark.0, note: "A note")
        })
        reader = PDFReader(file: PDFFile(bookmarkID: "b3", assetID: "a1"), library: Library(client: api))
        reader.load()
        try await wait("load") { [reader] in reader.text != nil && !reader.marks.contains { $0.place == .unknown } }
        view = MarkedPDFView(reader: reader)
        view.frame = NSRect(x: 0, y: 0, width: 640, height: 640)
        window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView?.addSubview(view)
        window.orderBack(nil)
        view.show(try #require(reader.document))
        view.update(reader.marks)
        try await Task.sleep(for: .milliseconds(500))
    }

    /// The colour just inside the right end of some words' box, clear of the letters, or in the page's margin.
    func colour(at words: String?, in image: NSBitmapImageRep) throws -> SIMD3<Double> {
        var point = CGPoint(x: 300, y: 20)
        if let words {
            let page = try #require(view.document?.page(at: 0))
            let range = (try #require(page.string) as NSString).range(of: words)
            let box = try #require(page.selection(for: range)).bounds(for: page)
            let shown = view.convert(box, from: page)
            point = CGPoint(x: shown.midX, y: view.bounds.height - shown.maxY + 1.5)
        }
        let scale = Double(image.pixelsWide) / view.bounds.width
        let found = try #require(image.colorAt(x: Int(point.x * scale), y: Int(point.y * scale)))
        return SIMD3(found.redComponent, found.greenComponent, found.blueComponent)
    }
}

private func isNear(_ one: SIMD3<Double>, _ other: SIMD3<Double>, _ by: Double = 0.02) -> Bool {
    let apart = one - other
    return max(abs(apart.x), abs(apart.y), abs(apart.z)) <= by
}

@MainActor @Suite(.serialized) struct PageTintTests {
    @Test func whiteIsPaperAndHuesStay() {
        let light = PageTint(isDark: false), dark = PageTint(isDark: true)
        #expect(isNear(light.applied(to: .one), light.paper, 0.001) && light.applied(to: .zero) == .zero)
        #expect(isNear(dark.applied(to: .one), dark.paper, 0.001) && isNear(dark.applied(to: .zero), dark.ink, 0.001))
        for (colour, strongest) in [(SIMD3(0.8, 0.1, 0.1), 0), (SIMD3(0.1, 0.6, 0.2), 1), (SIMD3(0.1, 0.2, 0.8), 2)] {
            for tint in [light, dark] {
                let new = tint.applied(to: colour)
                #expect((0..<3).allSatisfy { new[$0] <= new[strongest] }, "\(colour) \(new)")
            }
        }
    }

    /// Print, and print on each mark, can be read in dark.
    @Test func darkPagesAreReadable() throws {
        let tint = PageTint(isDark: true)
        func luminance(_ colour: SIMD3<Double>) -> Double {
            let parts = (0..<3).map { colour[$0] <= 0.04045 ? colour[$0] / 12.92 : pow((colour[$0] + 0.055) / 1.055, 2.4) }
            return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        }
        let ink = luminance(tint.applied(to: .zero))
        var grounds = [SIMD3<Double>.one]
        for color in HighlightColor.allCases {
            let shade = MarkAnnotation.shade("mark-\(color.rawValue)")
            grounds.append(SIMD3(shade.redComponent, shade.greenComponent, shade.blueComponent))
        }
        for ground in grounds {
            let contrast = (ink + 0.05) / (luminance(tint.applied(to: ground)) + 0.05)
            #expect(contrast >= 4.5, "\(ground) \(contrast)")
        }
    }

    /// As drawn by PDFKit's own layers, through the filter; and at once when the theme or the setting changes.
    @Test func pagesFollowTheTheme() async throws {
        let pane = try await Pane(.aqua)
        defer { pane.window.close() }
        let shots = ProcessInfo.processInfo.environment["PDF_SHOTS"] != nil
        func check(_ name: String, _ expected: SIMD3<Double>) async throws -> NSBitmapImageRep {
            try await Task.sleep(for: .milliseconds(400))
            let image = try await rendered(pane.view)
            #expect(isNear(try pane.colour(at: nil, in: image), expected), "\(name)")
            if shots { Attachment.record(try #require(image.representation(using: .png, properties: [:])), named: "tint-\(name).png") }
            return image
        }
        let light = PageTint(isDark: false), dark = PageTint(isDark: true)
        _ = try await check("light", light.paper)
        pane.window.appearance = NSAppearance(named: .darkAqua)
        let image = try await check("dark", dark.paper)
        #expect(pane.view.notes.isOnDark)
        // The marks go with it, each in its own colour.
        let yellow = try pane.colour(at: "A field guide", in: image), blue = try pane.colour(at: "Weight is given", in: image)
        #expect(yellow.x > yellow.z + 0.1 && blue.z > blue.x + 0.1, "\(yellow) \(blue)")
        #expect(yellow.max() < 0.6 && blue.max() < 0.6)
        pane.view.originalColors = true
        _ = try await check("original", .one)
        #expect(!pane.view.notes.isOnDark)
        pane.view.originalColors = false
        _ = try await check("dark-again", dark.paper)
        pane.window.appearance = NSAppearance(named: .aqua)
        _ = try await check("light-again", light.paper)
    }

    @Test func theMenuHasIt() async throws {
        let pane = try await Pane(.aqua)
        defer { pane.window.close() }
        let press = try #require(NSEvent.mouseEvent(
            with: .rightMouseDown, location: pane.view.convert(CGPoint(x: 300, y: 300), to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: pane.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let item = try #require(pane.view.menu(for: press)?.items.last)
        #expect(item.title == "Original Page Colors" && item.state == .off)
        var asked: Bool?
        pane.view.setOriginalColors = { asked = $0 }
        NSApp.sendAction(try #require(item.action), to: item.target, from: item)
        #expect(asked == true)
    }
}
