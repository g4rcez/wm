import Foundation
import Testing
@testable import Core

/// Every text is 10 points per character and 10 high.
private func frames(_ bar: BarSpec, _ width: CGFloat, _ height: CGFloat) -> [Int: CGRect] {
    let layout = BarLayout(vertical: bar.position.isVertical) { node, _ in
        CGSize(width: node.content.count * 10, height: node.content.isEmpty ? 0 : 10)
    }
    let result = layout.frames(of: bar, in: CGSize(width: width, height: height))
    return Dictionary(uniqueKeysWithValues: result.map { ($0.node.key, $0.frame) })
}

private func text(_ key: Int, _ content: String) -> BarNode { BarNode(key: key, kind: .text, content: content) }

private func bar(_ position: BarSpec.Position = .top, start: [BarNode] = [], center: [BarNode] = [], end: [BarNode] = []) -> BarSpec {
    var bar = BarSpec()
    bar.position = position
    bar.style = BarStyle(spacing: 4, padding: BarInsets(top: 0, right: 8, bottom: 0, left: 8))
    bar.start = start
    bar.center = center
    bar.end = end
    return bar
}

/// The frames of a top bar of 200 points with a notch from 80 to 120.
private func notched(_ bar: BarSpec) -> [CGRect] {
    let layout = BarLayout(vertical: false) { node, _ in CGSize(width: node.content.count * 10, height: 10) }
    let result = layout.frames(of: bar, in: CGSize(width: 200, height: 30), notch: CGRect(x: 80, y: 0, width: 40, height: 30))
    return result.filter { $0.node.kind == .text }.sorted { $0.node.key < $1.node.key }.map(\.frame)
}

@Suite struct BarLayoutTests {
    @Test func theCenterGroupJoinsTheRightOneAtANotch() {
        let found = notched(bar(start: [text(1, "a")], center: [text(2, "ab")], end: [text(3, "a")]))
        #expect(found.map(\.minX) == [8, 158, 182])
        #expect(notched(bar(center: [text(1, "ab")])).map(\.minX) == [172])
        // It stays right of the notch when the end group does not fit with it.
        let full = notched(bar(center: [text(1, "ab")], end: [text(2, "abcd"), text(3, "abcd")]))
        #expect(full.map(\.minX) == [128, 40, 152])
    }

    @Test func whatDoesNotFitRightOfTheNotchGoesOnAtItsLeft() {
        // 72 points from the notch to the padding: the last icon of the row fits there, the first one does not.
        let row = BarNode(key: 9, kind: .box, events: [.drop], children: [text(1, "abc"), text(2, "ab")])
        let found = notched(bar(end: [row, text(3, "abc"), text(4, "a")]))
        #expect(found.map(\.minX) == [50, 124, 148, 182])
        #expect(found.allSatisfy { $0.maxX <= 80 || $0.minX >= 120 })
    }

    @Test func aRowThatIsAButtonIsNotCutAtTheNotch() {
        let button = BarNode(key: 9, kind: .box, events: [.click], children: [text(1, "abcd"), text(2, "abcd")])
        let found = notched(bar(end: [button]))
        #expect(found.map(\.minX) == [0, 40])
    }

    @Test func theGroupsSitAtTheStartTheMiddleAndTheEnd() {
        let found = frames(bar(start: [text(1, "ab"), text(2, "c")], center: [text(3, "ab")], end: [text(4, "abc")]), 200, 30)
        #expect(found[1] == CGRect(x: 8, y: 10, width: 20, height: 10))
        #expect(found[2] == CGRect(x: 32, y: 10, width: 10, height: 10))
        #expect(found[3] == CGRect(x: 90, y: 10, width: 20, height: 10))
        #expect(found[4] == CGRect(x: 162, y: 10, width: 30, height: 10))
    }

    @Test func aVerticalBarStacksItsGroupsAndItsBoxes() {
        let box = BarNode(key: 1, kind: .box, children: [text(2, "a"), text(3, "b")])
        let found = frames(bar(.left, start: [box], end: [text(4, "a")]), 46, 100)
        #expect(found[1] == CGRect(x: 18, y: 0, width: 10, height: 20))
        #expect(found[3] == CGRect(x: 18, y: 10, width: 10, height: 10))
        #expect(found[4] == CGRect(x: 18, y: 90, width: 10, height: 10))
    }

    @Test func textOnGlassTakesTheSystemColorUnlessANodeSetsOne() {
        let red = Color(red: 1, green: 0, blue: 0)
        var colored = text(2, "b")
        colored.style.color = red
        var spec = bar(start: [text(1, "a"), colored])
        let layout = BarLayout(vertical: false) { _, _ in CGSize(width: 10, height: 10) }
        func paint(_ key: Int) -> Color? { layout.frames(of: spec, in: CGSize(width: 100, height: 30)).first { $0.node.key == key }?.text.paint }
        #expect(paint(1) != nil)
        spec.style.material = .glass
        #expect(paint(1) == nil)
        #expect(paint(2) == red)
        // A glass node in a solid bar too.
        spec.style.material = nil
        spec.start[0].style.material = .clear
        #expect(paint(1) == nil)
    }

    @Test func aSpacerTakesTheFreeRoomOfARow() {
        var style = BarStyle(spacing: 0, padding: BarInsets(top: 0, right: 5, bottom: 0, left: 5))
        style.width = 100
        let row = BarNode(key: 1, kind: .row, style: style, children: [text(2, "a"), BarNode(key: 3, kind: .spacer), text(4, "b")])
        let found = frames(bar(start: [row]), 200, 30)
        #expect(found[3]?.width == 70)
        #expect(found[4]?.minX == 93)
    }

    @Test func stretchFillsTheHeightOfTheContainer() {
        var style = BarStyle()
        style.align = .stretch
        style.height = 24
        let row = BarNode(key: 1, kind: .row, style: style, children: [text(2, "a")])
        #expect(frames(bar(start: [row]), 200, 30)[2] == CGRect(x: 8, y: 3, width: 10, height: 24))
    }

    @Test func aHiddenNodeAndAnEmptyTextTakeNoRoom() {
        var hidden = text(1, "abc")
        hidden.style.hidden = true
        var empty = text(2, "")
        empty.style.padding = BarInsets(top: 0, right: 6, bottom: 0, left: 6)
        let found = frames(bar(start: [hidden, empty, text(3, "a")]), 200, 30)
        #expect(found[1] == nil)
        #expect(found[3]?.minX == 8)
    }

    @Test func aTextThatDoesNotFitIsCutAndAnIconKeepsItsSize() {
        var style = BarStyle(spacing: 2)
        style.maxWidth = 50
        let icon = BarNode(key: 2, kind: .icon, content: "a")
        let box = BarNode(key: 1, kind: .box, style: style, children: [icon, text(3, "abcdefgh")])
        let found = frames(bar(start: [box]), 200, 30)
        #expect(found[1]?.width == 50)
        #expect(found[2]?.width == 10)
        #expect(found[3]?.width == 38)
    }

    @Test func theStartGroupGivesWayToTheEndGroup() {
        let found = frames(bar(start: [text(1, "ab"), text(2, "abcdef")], end: [text(3, "abcd")]), 100, 30)
        #expect(found[1]?.width == 20)
        #expect(found[2]?.width == 16)
        #expect(found[3]?.minX == 52)
    }

    @Test func anEmptyPartOfABoxAddsNoSpacing() {
        let style = BarStyle(spacing: 4, padding: BarInsets(top: 0, right: 6, bottom: 0, left: 6))
        let first = BarNode(key: 1, kind: .box, style: style, children: [text(2, "a"), text(3, "")])
        let second = BarNode(key: 4, kind: .box, style: style, children: [text(5, ""), text(6, "b")])
        let found = frames(bar(start: [first, second]), 200, 30)
        #expect(found[1]?.width == 22)
        #expect(found[2]?.minX == 14)
        // 6 of padding, 4 between the boxes and 6 of padding: 16 from one text to the next.
        #expect(found[6]?.minX == 40)
    }

    @Test func aBoxWithNothingInItTakesNoRoom() {
        let empty = BarNode(key: 1, kind: .box, style: BarStyle(padding: BarInsets(top: 0, right: 6, bottom: 0, left: 6)), children: [text(2, "")])
        let found = frames(bar(start: [empty, text(3, "a")]), 200, 30)
        #expect(found[1]?.width == 0)
        #expect(found[3]?.minX == 8)
    }

    @Test func aPopupIsAsLargeAsItsContent() {
        let padding = BarStyle(spacing: 2, padding: BarInsets(top: 5, right: 5, bottom: 5, left: 5))
        let column = BarNode(key: 1, kind: .column, style: padding, children: [text(2, "ab"), text(3, "abcd")])
        let layout = BarLayout(vertical: false) { node, _ in CGSize(width: node.content.count * 10, height: 10) }
        let placed = layout.frames(popup: column, in: BarSpec())
        #expect(placed.size == CGSize(width: 50, height: 32))
        #expect(placed.frames.map(\.node.key) == [1, 2, 3])
        #expect(placed.frames[2].frame == CGRect(x: 5, y: 17, width: 40, height: 10))
    }

    @Test(arguments: [
        (BarSpec.Position.top, CGRect(x: 900, y: 32, width: 100, height: 50)),
        (.bottom, CGRect(x: 900, y: -50, width: 100, height: 50)),
    ])
    func aPopupGoesBesideTheBarAndStaysOnTheDisplay(position: BarSpec.Position, expected: CGRect) {
        let frame = placePopup(
            CGSize(width: 100, height: 50), anchor: CGRect(x: 970, y: 0, width: 20, height: 32),
            bar: CGRect(x: 0, y: 0, width: 1000, height: 32), position: position,
            in: CGRect(x: 0, y: -100, width: 1000, height: 800))
        #expect(frame == expected)
    }

    @Test func aSliderIsAsLargeAsTheMeasureSays() {
        let slider = BarNode(key: 1, kind: .slider, content: "50")
        let layout = BarLayout(vertical: false) { node, _ in node.kind == .slider ? CGSize(width: 140, height: 16) : .zero }
        let found = layout.frames(of: bar(start: [slider]), in: CGSize(width: 300, height: 30))
        #expect(found.first?.frame == CGRect(x: 8, y: 7, width: 140, height: 16))
    }

    @Test func theDeepestNodeThatHandlesTheEventIsHit() {
        let child = text(2, "a")
        var parent = BarNode(key: 1, kind: .row, children: [child])
        parent.events = [.click]
        let layout = BarLayout(vertical: false) { _, _ in CGSize(width: 10, height: 10) }
        let result = layout.frames(of: bar(start: [parent]), in: CGSize(width: 100, height: 30))
        #expect(BarLayout.hit(result, at: CGPoint(x: 12, y: 15), event: .click) == 1)
        #expect(BarLayout.hit(result, at: CGPoint(x: 12, y: 15), event: .scroll) == nil)
        #expect(BarLayout.hit(result, at: CGPoint(x: 60, y: 15), event: .click) == nil)
    }

    @Test func anEmptyGroupAfterAButtonTakesADropNextToIt() {
        var button = text(1, "v")
        button.events = [.drop]
        var tray = BarNode(key: 2, kind: .box)
        tray.events = [.drop]
        let layout = BarLayout(vertical: false) { node, _ in node.kind == .text ? CGSize(width: 10, height: 10) : .zero }
        // The button is at x 8 to 18; the empty tray and the battery start after it.
        let result = layout.frames(of: bar(start: [button, tray, text(3, "battery")]), in: CGSize(width: 200, height: 30))

        #expect(BarLayout.drop(result, at: CGPoint(x: 13, y: 15), vertical: false) == 1)
        #expect(BarLayout.drop(result, at: CGPoint(x: 23, y: 15), vertical: false) == 2)
        #expect(BarLayout.drop(result, at: CGPoint(x: 190, y: 15), vertical: false) == nil)
    }

    @Test func reservingBarsShrinkTheAreaOneAfterTheOther() {
        var top = BarSpec()
        top.size = 30
        top.margin = 5
        var side = BarSpec()
        side.position = .left
        side.size = 40
        var floating = BarSpec()
        floating.position = .bottom
        floating.size = 20
        floating.reserve = false
        let placed = placeBars([top, side, floating], in: CGRect(x: 0, y: 0, width: 1000, height: 800))
        #expect(placed.frames[0] == CGRect(x: 5, y: 5, width: 990, height: 30))
        #expect(placed.frames[1] == CGRect(x: 0, y: 35, width: 40, height: 765))
        #expect(placed.frames[2] == CGRect(x: 40, y: 780, width: 960, height: 20))
        #expect(placed.remaining == CGRect(x: 40, y: 35, width: 960, height: 765))
    }
}
