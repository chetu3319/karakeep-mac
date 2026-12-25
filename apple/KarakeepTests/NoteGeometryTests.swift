import CoreGraphics
import Testing
@testable import Karakeep

// MARK: The arithmetic

@Suite struct NoteGeometryTests {
    private let page = CGRect(x: 0, y: 0, width: 400, height: 600)

    @Test(arguments: [
        (CGRect(x: 20, y: 0, width: 100, height: 10), NoteGeometry.Side.left),
        (CGRect(x: 280, y: 0, width: 100, height: 10), .right),
        // In the middle, and as good as.
        (CGRect(x: 150, y: 0, width: 100, height: 10), .right),
        (CGRect(x: 140, y: 0, width: 101, height: 10), .right),
        (CGRect(x: 135, y: 0, width: 100, height: 10), .left),
    ]) func theNearerEdgeWinsAndATieGoesRight(box: CGRect, side: NoteGeometry.Side) {
        #expect(NoteGeometry.side(of: box, page: page) == side)
    }

    @Test func theLineJoinedIsTheOneNearestTheSide() {
        let lines = [CGRect(x: 100, y: 0, width: 280, height: 10), CGRect(x: 40, y: 12, width: 340, height: 10),
                     CGRect(x: 40, y: 24, width: 60, height: 10)]
        #expect(NoteGeometry.joinLine(lines, side: .right) == lines[0])
        #expect(NoteGeometry.joinLine(lines, side: .left) == lines[1])
        #expect(NoteGeometry.joinLine([], side: .left) == nil)
    }

    @Test func cardsMoveDownRatherThanOverlap() {
        let items: [(want: CGFloat, height: CGFloat)] = [(0, 50), (10, 50), (20, 50), (300, 50)]
        #expect(NoteGeometry.stack(items, spacing: 8, pinned: nil) == [0, 58, 116, 300])
        // The chosen one stays level with its mark; those before it move up.
        #expect(NoteGeometry.stack(items, spacing: 8, pinned: 2) == [-96, -38, 20, 300])
        #expect(NoteGeometry.stack(items, spacing: 8, pinned: 1) == [-48, 10, 68, 300])
        #expect(NoteGeometry.stack([], spacing: 8, pinned: nil).isEmpty)
    }

    @Test func fittingLeavesRoomOnlyWhereNotesAre() {
        // A page of 480 points: nothing kept without notes.
        #expect(NoteGeometry.fit(width: 976, page: 480, notes: [:]) == .init(scale: 2, left: 0, right: 0))
        let one = NoteGeometry.fit(width: 976, page: 480, notes: [.right: 1])
        #expect(one.left == 0 && one.right == 224 && abs(one.scale - 752.0 / 484) < 0.001)
        let both = NoteGeometry.fit(width: 1600, page: 480, notes: [.left: 1, .right: 1])
        #expect(both.left == 224 && both.right == 224 && abs(both.scale - 1152.0 / 480) < 0.001)
    }

    @Test func cardsNarrowBeforeThePageGetsSmallAndThenBecomeMarkers() throws {
        // 600 wide: full cards would take the page under a readable scale, narrower ones don't.
        let narrower = NoteGeometry.fit(width: 600, page: 480, notes: [.right: 1])
        #expect(narrower.right - 24 < 200 && narrower.right - 24 >= 150)
        #expect(abs(narrower.scale - 0.85) < 0.001)
        // Narrower still: only markers, and the page nearly full width.
        let markers = NoteGeometry.fit(width: 420, page: 480, notes: [.left: 1, .right: 1])
        #expect(markers.left == 26 && markers.right == 26 && markers.scale > 0.7)
    }

    /// The first note on the other side must not take away the cards there are.
    @Test func withRoomForOneSideTheBusierGetsTheCards() {
        let left = NoteGeometry.fit(width: 780, page: 612, notes: [.left: 2, .right: 1])
        #expect(left.left - 24 >= 150 && left.right == 26)
        let right = NoteGeometry.fit(width: 780, page: 612, notes: [.left: 1, .right: 1])
        #expect(right.right - 24 >= 150 && right.left == 26)
        // An ordinary page in a fairly wide pane has room for both, at a scale that is easy to read.
        let both = NoteGeometry.fit(width: 900, page: 612, notes: [.left: 1, .right: 1])
        #expect(both.left == both.right && both.left - 24 >= 150 && both.scale >= 0.85)
    }

    @Test func aCardNeedsRoom() {
        #expect(NoteGeometry.cardWidth(room: 500) == 200)
        #expect(NoteGeometry.cardWidth(room: 190) == 166)
        #expect(NoteGeometry.cardWidth(room: 173.2) == 149)
        #expect(NoteGeometry.cardWidth(room: 170) == nil)
        #expect(NoteGeometry.cardWidth(room: -200) == nil)
    }

    @Test func theLineRunsUnderTheWordsAndTurnsOffThePage() {
        let page = CGRect(x: 100, y: 0, width: 400, height: 600)
        let line = CGRect(x: 300, y: 40, width: 100, height: 20)
        let right = NoteGeometry.connector(side: .right, line: line, page: page, to: CGPoint(x: 516, y: 90))
        #expect(right.onPage == [CGPoint(x: 400, y: 61), CGPoint(x: 500, y: 61)])
        #expect(right.off == [CGPoint(x: 500, y: 61), CGPoint(x: 508, y: 61), CGPoint(x: 508, y: 90), CGPoint(x: 516, y: 90)])
        let left = NoteGeometry.connector(side: .left, line: line, page: page, to: CGPoint(x: 84, y: 61))
        #expect(left.onPage == [CGPoint(x: 300, y: 61), CGPoint(x: 100, y: 61)])
        #expect(left.off.last == CGPoint(x: 84, y: 61))
        // A marker over the page: it stops short of it.
        let over = NoteGeometry.connector(side: .right, line: line, page: page, to: CGPoint(x: 460, y: 61))
        #expect(over.off.isEmpty && over.onPage.first == CGPoint(x: 400, y: 61) && over.onPage.last == CGPoint(x: 460, y: 61))
    }

    @Test func dotsAreOnThePageAndApart() {
        let page = CGRect(x: 100, y: 50, width: 400, height: 600)
        let line = CGRect(x: 150, y: 200, width: 80, height: 16)
        let first = NoteGeometry.dot(after: line, page: page, taken: [])
        #expect(first == CGRect(x: 228, y: 195, width: 8, height: 8))
        let second = NoteGeometry.dot(after: line, page: page, taken: [first])
        #expect(second == CGRect(x: 236, y: 195, width: 8, height: 8))
        #expect(NoteGeometry.dot(after: line, page: page, taken: [first, second]).minX == 244)
        // At the page's edge and its top.
        #expect(NoteGeometry.dot(after: CGRect(x: 450, y: 50, width: 50, height: 16), page: page, taken: [])
                == CGRect(x: 492, y: 50, width: 8, height: 8))
        // Never too small to see, nor larger than on a web page.
        #expect(NoteGeometry.dot(after: CGRect(x: 150, y: 200, width: 80, height: 6), page: page, taken: []).width == 7)
        #expect(NoteGeometry.dot(after: CGRect(x: 150, y: 200, width: 80, height: 60), page: page, taken: []).width == 12)
    }
}
