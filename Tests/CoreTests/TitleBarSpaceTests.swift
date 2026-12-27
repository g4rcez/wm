import Core
import CoreGraphics
import Testing

struct TitleBarSpaceTests {
    @Test func emptySpaceMovesTheWindow() {
        #expect(TitleBarSpace.moves(role: "AXWindow"))
        #expect(TitleBarSpace.moves(role: "AXToolbar"))
        #expect(TitleBarSpace.moves(role: nil))
    }

    @Test func aControlInTheTitleBarKeepsThePress() {
        #expect(!TitleBarSpace.moves(role: "AXButton"))
        #expect(!TitleBarSpace.moves(role: "AXRadioButton"))
        #expect(!TitleBarSpace.moves(role: "AXTextField"))
    }

    @Test func aClickThatShakesIsNoDrag() {
        #expect(!TitleBarSpace.isDrag(dx: 2, dy: 2))
        #expect(TitleBarSpace.isDrag(dx: 0, dy: -4))
    }

    @Test func anEdgeResizesOneSideAndACornerTwo() throws {
        let frame = CGRect(x: 100, y: 100, width: 400, height: 300)
        let right = try #require(TitleBarSpace.resizeAxes(at: CGPoint(x: 498, y: 250), in: frame))
        #expect(right == (horizontal: true, vertical: false))
        let corner = try #require(TitleBarSpace.resizeAxes(at: CGPoint(x: 490, y: 398), in: frame))
        #expect(corner == (horizontal: true, vertical: true))
        #expect(TitleBarSpace.resizeAxes(at: CGPoint(x: 300, y: 250), in: frame) == nil)
    }
}
