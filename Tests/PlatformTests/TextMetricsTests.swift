import CoreGraphics
import Testing
@testable import Platform

struct TextMetricsTests {
    @Test func eachCharacterHasItsOwnShareOfTheWidth() throws {
        let edges = try #require(TextMetrics.fractions(of: "iW"))
        #expect(edges.count == 3)
        #expect(edges[0] == 0)
        #expect(edges[1] < 0.35)
        #expect(edges[2] == 1)
    }

    @Test func aCharacterOfManyUnitsHasOneShare() throws {
        let edges = try #require(TextMetrics.fractions(of: "a👨\u{200D}👩\u{200D}👧b"))
        #expect(edges.count == 4)
        #expect(edges == edges.sorted())
    }

    @Test func aVeryLongWordIsCutInEqualParts() {
        #expect(TextMetrics.fractions(of: String(repeating: "a", count: 100_000)) == nil)
    }

    @Test func theTitleOfAButtonIsInItsMiddle() {
        let frame = CGRect(x: 100, y: 0, width: 200, height: 30)
        let box = ElementReader.titleBox(of: "Save", role: "AXButton", in: frame)
        #expect(box.width < 60)
        #expect(abs(box.midX - frame.midX) < 0.001)
    }

    @Test func anotherTitleStartsAfterThePaddingOfItsFrame() {
        let frame = CGRect(x: 100, y: 0, width: 200, height: 30)
        let box = ElementReader.titleBox(of: "Save", role: "AXCell", in: frame)
        #expect(box.minX > frame.minX && box.minX < frame.minX + 12)
        #expect(box.width < 60)
    }

    @Test func aTitleThatFillsItsFrameKeepsIt() {
        let frame = CGRect(x: 100, y: 0, width: 20, height: 30)
        #expect(ElementReader.titleBox(of: "A long title", role: "AXButton", in: frame) == frame)
    }

    @Test func aPartOfAFrameIsBetweenItsShares() {
        let whole = CGRect(x: 10, y: 5, width: 200, height: 20)
        #expect(ElementReader.cut(whole, from: 0.25, to: 0.75) == CGRect(x: 60, y: 5, width: 100, height: 20))
    }
}
