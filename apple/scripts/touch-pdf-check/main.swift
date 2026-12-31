import KarakeepKit
import PDFKit
import SwiftUI
import UIKit

/// As Xcode makes from the assets.
extension ImageResource { static let grain = ImageResource(name: "Grain", bundle: .main) }

final class Finger: UITouch {
    var point = CGPoint.zero
    override func location(in view: UIView?) -> CGPoint { point }
}

@MainActor func check(_ what: String, _ isRight: Bool) {
    print(isRight ? "right:" : "WRONG:", what)
    if !isRight { exit(1) }
}

@MainActor func run() async {
    let library = PreviewSession.makeLibrary()
    let reader = PDFReader(file: PDFFile(bookmarkID: "b3", assetID: "a1"), library: library)
    reader.load()
    while reader.phase != .ready { try? await Task.sleep(for: .milliseconds(20)) }
    let view = TouchPDFView(reader: reader, place: NotePlace())
    view.frame = CGRect(x: 0, y: 0, width: 700, height: 900)
    view.show(reader.document!)
    view.layoutIfNeeded()

    let page = view.document!.page(at: 1)!
    let link = page.annotations.first { $0.isLinkWithin }!
    view.go(to: page)
    view.layoutIfNeeded()
    let box = view.convert(link.bounds, from: page)
    let finger = Finger()
    let all = view.gestureRecognizers ?? []
    let theirs = all.filter { $0.delegate === view }
    let ours = all.first { $0.delegate !== view && type(of: $0) == UITapGestureRecognizer.self } ?? all.last!
    print("PDFKit asks the view about \(theirs.count) gestures")

    for (what, point, isOurs) in [("on a citation", CGPoint(x: box.midX, y: box.midY), true),
                                  ("on nothing", CGPoint(x: box.midX, y: box.midY + 200), false)] {
        finger.point = point
        // Those that UIKit asks, if they are there to ask.
        for gesture in theirs { _ = (view as UIGestureRecognizerDelegate).gestureRecognizer?(gesture, shouldReceive: finger) }
        for gesture in theirs { _ = (view as UIGestureRecognizerDelegate).gestureRecognizer?(gesture, shouldRecognizeSimultaneouslyWith: ours) }
        check("a finger \(what) is taken", ours.delegate?.gestureRecognizer?(ours, shouldReceive: finger) == true)
        let waits = theirs.filter { $0 is UITapGestureRecognizer }.map { ours.delegate?.gestureRecognizer?(ours, shouldBeRequiredToFailBy: $0) ?? false }
        check("PDFKit's taps \(isOurs ? "wait for ours" : "are its own") \(what)", !waits.isEmpty && waits.allSatisfy { $0 == isOurs })
    }
    exit(0)
}

await run()
