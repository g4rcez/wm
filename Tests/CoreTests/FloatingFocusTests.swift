import Testing
@testable import Core

@Suite struct FloatingFocusTests {
    private let tiled: [WindowID] = [1, 2]
    private let floating: [WindowID] = [10, 11]

    private func next(_ id: WindowID, _ direction: Direction, wrap: Bool = false, tiled: [WindowID]? = nil) -> WindowID? {
        FloatingFocus.next(from: id, direction, tiled: tiled ?? self.tiled, floating: floating, wrap: wrap)
    }

    @Test func goingForwardPastTheTiledWindowsEntersTheFloatingOnes() {
        #expect(FloatingFocus.pastTiledEdge(.right, floating: floating, wrap: false) == 10)
        #expect(FloatingFocus.pastTiledEdge(.down, floating: floating, wrap: true) == 10)
    }

    @Test func goingBackPastTheTiledWindowsGoesAroundToTheLastFloatingOneOnlyWithWrap() {
        #expect(FloatingFocus.pastTiledEdge(.left, floating: floating, wrap: true) == 11)
        #expect(FloatingFocus.pastTiledEdge(.up, floating: floating, wrap: false) == nil)
    }

    @Test func withoutFloatingWindowsThereIsNothingPastTheEdge() {
        #expect(FloatingFocus.pastTiledEdge(.right, floating: [], wrap: true) == nil)
        #expect(FloatingFocus.pastTiledEdge(.left, floating: [], wrap: true) == nil)
    }

    @Test func floatingWindowsAreWalkedInOrder() {
        #expect(next(10, .right) == 11)
        #expect(next(10, .down) == 11)
        #expect(next(11, .left) == 10)
        #expect(next(11, .up) == 10)
    }

    @Test func backFromTheFirstFloatingWindowReturnsToTheLastTiledOne() {
        #expect(next(10, .left) == 2)
        #expect(next(10, .left, wrap: true) == 2)
    }

    @Test func forwardFromTheLastFloatingWindowGoesAroundOnlyWithWrap() {
        #expect(next(11, .right) == nil)
        #expect(next(11, .right, wrap: true) == 1)
    }

    @Test func withoutTiledWindowsTheFloatingOnesGoAroundOnlyWithWrap() {
        #expect(next(10, .left, tiled: []) == nil)
        #expect(next(10, .left, wrap: true, tiled: []) == 11)
        #expect(next(11, .right, wrap: true, tiled: []) == 10)
    }

    @Test func aLoneFloatingWindowNeverFocusesItself() {
        #expect(FloatingFocus.next(from: 10, .right, tiled: [], floating: [10], wrap: true) == nil)
        #expect(FloatingFocus.next(from: 10, .left, tiled: [], floating: [10], wrap: true) == nil)
    }

    @Test func aWindowThatIsNotFloatingHasNoPlaceInIt() {
        #expect(next(1, .right) == nil)
    }
}
