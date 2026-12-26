import Core
import CoreGraphics
import Testing

struct PrivateShiftTests {
    private let corner = CGPoint(x: 1439, y: 899)

    @Test func theCornerIsOnTheMonitorThatEndsFurthestToTheRight() {
        let wide = CGRect(x: 0, y: 0, width: 1440, height: 900), tall = CGRect(x: 1440, y: -300, width: 1080, height: 700)
        #expect(PrivateShift.corner(of: [tall, wide]) == CGPoint(x: 2519, y: 399))
    }

    @Test func aWindowKeepsOnePixelInTheCorner() {
        #expect(PrivateShift.distance(from: CGPoint(x: 100, y: 50), next: nil, corner: corner) == CGVector(dx: 1339, dy: 849))
    }

    /// Moved by the distance for where it is now, a window that goes left or up would slide back into view.
    @Test func aWindowThatMovesLeftAndUpStaysOutOfView() {
        let distance = PrivateShift.distance(from: CGPoint(x: 700, y: 400), next: CGPoint(x: 100, y: 50), corner: corner)
        #expect(distance == CGVector(dx: 1339, dy: 849))
    }

    @Test func aWindowThatMovesRightAndDownStaysOutOfView() {
        let distance = PrivateShift.distance(from: CGPoint(x: 100, y: 50), next: CGPoint(x: 700, y: 400), corner: corner)
        #expect(distance == CGVector(dx: 1339, dy: 849))
    }

    @Test func anOpenMenuKeepsThePointerButGetsTheClicks() {
        #expect(PrivateShift.movesEvent(isPointerMove: true, menuIsOpen: false))
        #expect(!PrivateShift.movesEvent(isPointerMove: true, menuIsOpen: true))
        #expect(PrivateShift.movesEvent(isPointerMove: false, menuIsOpen: true))
    }
}
