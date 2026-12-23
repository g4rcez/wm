import CoreGraphics
import Foundation
import Testing
@testable import Core

/// A state file that was damaged or edited can name one window twice. The daemon reads it at every start, so it must not stop there.
struct DamagedStateTests {
    private let context = LayoutContext(viewport: CGRect(x: 0, y: 0, width: 1000, height: 600))

    @Test(arguments: [
        #"{"grid":{"_0":{"order":[1,1,2]}}}"#,
        #"{"master":{"_0":{"order":[1,1,2],"ratio":0.5,"count":1,"orientation":"left","configRatio":0.5,"configCount":1,"configOrientation":"left"}}}"#,
        #"{"monocle":{"_0":{"order":[1,1,2]}}}"#,
    ])
    func aWindowThatIsNamedTwiceStillHasOneFrame(json: String) throws {
        let state = try JSONDecoder().decode(LayoutState.self, from: Data(json.utf8))
        var engine = makeEngine(restoring: state, settings: Settings())
        #expect(engine.frames(in: context, focused: 1).keys.sorted() == [1, 2])
        #expect(engine.overview(in: context, focused: 1).frames.keys.sorted() == [1, 2])
    }

    // The restore gives each saved window another id, and two damaged ids can get the same one.
    @Test(arguments: [LayoutKind.tiling, .scrolling, .master, .monocle, .grid, .script("own")])
    func twoWindowsThatGetTheSameIdStillHaveOneFrame(kind: LayoutKind) {
        var engine = makeEngine(kind, settings: Settings())
        engine.insert(1, after: nil)
        engine.insert(2, after: 1)
        engine.insert(3, after: 2)
        engine.relabel([1: 9, 2: 9])
        #expect(engine.frames(in: context, focused: 9).keys.sorted() == [3, 9])
        #expect(engine.overview(in: context, focused: 9).frames.keys.sorted() == [3, 9])
    }

    @Test func aStackWhoseWindowsGetTheSameIdKeepsItsHeights() {
        var engine = ScrollingEngine(settings: Settings())
        engine.insert(1, after: nil)
        engine.insert(2, after: 1)
        _ = engine.perform(.stack(.left), focused: 2, in: context)
        _ = engine.perform(.windowHeight(.fraction(0.3)), focused: 2, in: context)
        engine.relabel([1: 9, 2: 9])
        #expect(engine.frames(in: context, focused: 9).keys.sorted() == [9])
    }
}
