import CoreGraphics
import Testing
@testable import Platform

struct InkMapTests {
    /// A picture 100 wide and 20 high of one grey level, with blocks of other levels at the given columns.
    private func map(background: CGFloat, blocks: [(columns: Range<Int>, level: CGFloat)]) throws -> InkMap {
        let context = try #require(CGContext(
            data: nil, width: 100, height: 20, bitsPerComponent: 8, bytesPerRow: 100,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: background, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 20))
        for block in blocks {
            context.setFillColor(gray: block.level, alpha: 1)
            context.fill(CGRect(x: block.columns.lowerBound, y: 6, width: block.columns.count, height: 8))
        }
        let image = try #require(context.makeImage())
        return try #require(InkMap(image))
    }

    private let box = CGRect(x: 0.1, y: 0, width: 0.8, height: 1)

    private func columns(_ box: CGRect) -> ClosedRange<Int> { Int((box.minX * 100).rounded())...Int((box.maxX * 100).rounded()) }

    @Test(arguments: [(0.0, 1.0), (1.0, 0.0)])
    func theBlankColumnsOnBothSidesAreLeftOut(background: Double, ink: Double) throws {
        let map = try map(background: background, blocks: [(30..<60, ink)])
        #expect(columns(map.trimmed(box)) == 30...60)
    }

    @Test func aDimLetterBesideABrightOneStays() throws {
        let map = try map(background: 0.1, blocks: [(30..<40, 0.25), (40..<60, 0.9)])
        #expect(columns(map.trimmed(box)) == 30...60)
    }

    @Test func theEndOfTheWordBeforeIsLeftOut() throws {
        let map = try map(background: 0, blocks: [(5..<14, 1), (30..<60, 1)])
        #expect(columns(map.trimmed(box)) == 30...60)
    }

    @Test func aFirstLetterOnTheEdgeStaysWhenTheGapAfterItIsSmall() throws {
        let map = try map(background: 0, blocks: [(10..<14, 1), (19..<60, 1)])
        #expect(columns(map.trimmed(box)) == 10...60)
    }

    @Test func aBoxWithNoInkStaysAsItIs() throws {
        #expect(try map(background: 0.5, blocks: []).trimmed(box) == box)
    }
}
