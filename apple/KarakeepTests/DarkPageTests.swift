import AppKit
import KarakeepKit
import PDFKit
import Testing
@testable import Karakeep

/// Print in a paper's small size, a chart drawn in lines, and a picture.
@MainActor private func paper() -> Data {
    let data = NSMutableData(); var box = CGRect(x: 0, y: 0, width: 480, height: 640)
    let c = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
    c.beginPDFPage(nil)
    let font = CTFontCreateWithName("Times New Roman" as CFString, 11, nil)
    let text = NSAttributedString(string: PreviewPDF.pages[0], attributes: [.init(kCTFontAttributeName as String): font])
    CTFrameDraw(CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(text), CFRange(), CGPath(rect: CGRect(x: 48, y: 400, width: 384, height: 190), transform: nil), nil), c)
    // A chart, vector.
    for (i, col) in [CGColor(red: 0.85, green: 0.1, blue: 0.1, alpha: 1), CGColor(red: 0.1, green: 0.5, blue: 0.2, alpha: 1), CGColor(red: 0.1, green: 0.2, blue: 0.8, alpha: 1)].enumerated() {
        c.setStrokeColor(col); c.setLineWidth(2); c.move(to: CGPoint(x: 60, y: 260 + i * 20)); c.addLine(to: CGPoint(x: 220, y: 330 + i * 15)); c.strokePath()
    }
    c.setStrokeColor(.black); c.stroke(CGRect(x: 55, y: 240, width: 170, height: 140), width: 1)
    // A photo: sky, sun and ground.
    let b = CGContext(data: nil, width: 170, height: 140, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    b.setFillColor(CGColor(red: 0.55, green: 0.75, blue: 0.95, alpha: 1)); b.fill(CGRect(x: 0, y: 0, width: 170, height: 140))
    b.setFillColor(CGColor(red: 1, green: 0.9, blue: 0.4, alpha: 1)); b.fillEllipse(in: CGRect(x: 110, y: 90, width: 30, height: 30))
    b.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.15, alpha: 1)); b.fill(CGRect(x: 0, y: 0, width: 170, height: 50))
    c.draw(b.makeImage()!, in: CGRect(x: 250, y: 240, width: 170, height: 140))
    c.endPDFPage(); c.closePDF()
    return data as Data
}

@MainActor private struct Pane {
    let reader: PDFReader
    let view: MarkedPDFView
    let window: NSWindow

    init(_ appearance: NSAppearance.Name) async throws {
        let marks: [(String, HighlightColor)] = [("A field guide", .yellow), ("Grain runs the way", .red), ("Weight is given", .blue),
                                                 ("80 gsm", .green)]
        let api = PDFAPI(paper(), highlights: marks.enumerated().map { index, mark in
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

    /// The colour at the top of some words' box, clear of the letters.
    func colour(at words: String? = nil, place: CGPoint? = nil, in image: NSBitmapImageRep) throws -> SIMD3<Double> {
        // In the page's margin, unless there are words or a place on the page to look at.
        var point = CGPoint(x: 300, y: 20)
        if let place {
            let shown = view.convert(place, from: try #require(view.document?.page(at: 0)))
            point = CGPoint(x: shown.x, y: view.bounds.height - shown.y)
        }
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

private func shade(_ token: String, dark: Bool = false) -> SIMD3<Double> {
    let shade = MarkAnnotation.shade(token, isOnDark: dark)
    return SIMD3(shade.redComponent, shade.greenComponent, shade.blueComponent)
}

/// The steepest steps from light to dark between neighbours in the print: blurred print has none.
private func sharpness(_ image: NSBitmapImageRep) -> Double {
    var steps: [Double] = []
    for y in 100..<400 {
        var last: Double?
        for x in 130..<900 {
            guard let value = image.colorAt(x: x, y: y)?.brightnessComponent else { continue }
            if let last { steps.append(abs(value - last)) }
            last = value
        }
    }
    steps.sort()
    return steps.isEmpty ? 0 : steps[steps.count * 995 / 1000]
}

@MainActor @Suite(.serialized) struct DarkPageTests {
    /// PDFKit's dark mode isn't in its headers. If a new system drops it, this says so; the app shows the file's own colours.
    @Test func thisSystemCan() {
        #expect(DarkPages.set(true, on: PDFView()))
    }

    /// As drawn by PDFKit's own layers, and at once when the theme or the setting changes.
    @Test func pagesFollowTheTheme() async throws {
        let pane = try await Pane(.aqua)
        defer { pane.window.close() }
        let shots = ProcessInfo.processInfo.environment["PDF_SHOTS"] != nil
        func check(_ name: String, isDark: Bool) async throws -> NSBitmapImageRep {
            try await Task.sleep(for: .milliseconds(400))
            let image = try await rendered(pane.view)
            if shots { Attachment.record(try #require(image.representation(using: .png, properties: [:])), named: "pages-\(name).png") }
            #expect(isNear(try pane.colour(in: image), isDark ? shade("paper-raised", dark: true) : .one), "\(name)")
            #expect(pane.view.notes.isOnDark == isDark, "\(name)")
            // A picture is left alone.
            #expect(isNear(try pane.colour(place: CGPoint(x: 280, y: 350), in: image), SIMD3(0.55, 0.75, 0.95), 0.1), "\(name)")
            // Each mark is in its own colour, and shows.
            let yellow = try pane.colour(at: "A field guide", in: image), blue = try pane.colour(at: "Weight is given", in: image)
            #expect(yellow.x > yellow.z + 0.15 && blue.z > blue.x + 0.15, "\(name) \(yellow) \(blue)")
            #expect(isDark ? yellow.max() < 0.6 && yellow.max() > 0.35 : yellow.max() > 0.9, "\(name) \(yellow)")
            return image
        }
        let light = sharpness(try await check("light", isDark: false))
        pane.window.appearance = NSAppearance(named: .darkAqua)
        let dark = sharpness(try await check("dark", isDark: true))
        // Light on dark has a shorter way to go, but goes it as fast.
        #expect(light > 0.7 && dark > 0.8 * light, "\(light) \(dark)")
        pane.view.originalColors = true
        _ = try await check("original", isDark: false)
        pane.view.originalColors = false
        _ = try await check("dark-again", isDark: true)
        pane.window.appearance = NSAppearance(named: .aqua)
        _ = try await check("light-again", isDark: false)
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
