import CoreGraphics
import Foundation
import Testing
@testable import Core

// A wide screen of 1600x1000 and the same one turned.
struct GridEngineTests {
    private let wide = LayoutContext(viewport: CGRect(x: 0, y: 0, width: 1600, height: 1000))
    private let tall = LayoutContext(viewport: CGRect(x: 0, y: 0, width: 1000, height: 1600))

    private func engine(_ count: WindowID) -> GridEngine {
        var engine = GridEngine(settings: Settings())
        for id in 1...count { engine.insert(id, after: id == 1 ? nil : id - 1) }
        return engine
    }

    @Test(arguments: [
        (1, 1, 1, 1, 1), (2, 2, 1, 1, 2), (3, 2, 2, 2, 2), (4, 2, 2, 2, 2),
        (5, 3, 2, 2, 3), (6, 3, 2, 2, 3), (7, 3, 3, 3, 3), (9, 3, 3, 3, 3),
    ])
    func theShapeFollowsTheScreen(count: Int, wideColumns: Int, wideRows: Int, tallColumns: Int, tallRows: Int) {
        for gaps in [Gaps(), Gaps(inner: 10, outer: 20)] {
            let onWide = GridEngine.shape(windows: count, in: gaps.tilingArea(wide.viewport), gaps: gaps)
            let onTall = GridEngine.shape(windows: count, in: gaps.tilingArea(tall.viewport), gaps: gaps)
            #expect(onWide == (wideColumns, wideRows))
            #expect(onTall == (tallColumns, tallRows))
        }
    }

    @Test func everyWindowHasTheSameSizeAndALastRowThatIsNotFullIsCentered() {
        var engine = engine(5)
        let frames = engine.frames(in: LayoutContext(viewport: CGRect(x: 0, y: 0, width: 1200, height: 800)), focused: 1)
        #expect(Set(frames.values.map(\.size.width)) == [400])
        #expect(Set(frames.values.map(\.size.height)) == [400])
        #expect(frames[1] == CGRect(x: 0, y: 0, width: 400, height: 400))
        #expect(frames[4] == CGRect(x: 200, y: 400, width: 400, height: 400))
        #expect(frames[5] == CGRect(x: 600, y: 400, width: 400, height: 400))
    }

    @Test func theGapsAreAtTheEdgeAndBetweenTheWindows() {
        var engine = engine(2)
        var context = wide
        context.gaps = Gaps(inner: 10, outer: 20)
        let frames = engine.frames(in: context, focused: 1)
        #expect(frames[1] == CGRect(x: 20, y: 20, width: 775, height: 960))
        #expect(frames[2] == CGRect(x: 805, y: 20, width: 775, height: 960))
    }

    @Test func moveSwapsAndRotateTurnsTheOrder() {
        var engine = engine(3)
        let moved = engine.perform(.move(.right), focused: 1, in: wide)
        #expect(moved)
        #expect(engine.windows == [2, 1, 3])
        let turned = engine.perform(.rotate(clockwise: true), focused: nil, in: wide)
        #expect(turned)
        #expect(engine.windows == [3, 2, 1])
        let resized = engine.perform(.resize(.width, 50), focused: 1, in: wide)
        #expect(!resized)
    }

    @Test func theOrderIsSaved() throws {
        var engine = engine(3)
        engine.remove(2)
        let data = try JSONEncoder().encode(engine.state)
        let copy = makeEngine(restoring: try JSONDecoder().decode(LayoutState.self, from: data), settings: Settings())
        #expect(copy.state.kind == .grid)
        #expect(copy.windows == [1, 3])
    }
}
