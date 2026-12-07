import Testing
@testable import Core

@Suite("ArrivalMaximize")
struct ArrivalMaximizeTests {
    @Test func aWindowAloneOnItsWorkspaceStaysMaximized() {
        #expect(!arrivalMaximizeEnds(window: 1, tiled: [1], maximized: [1]))
    }

    @Test func aSecondTiledWindowEndsTheMaximize() {
        #expect(arrivalMaximizeEnds(window: 1, tiled: [1, 2], maximized: [1]))
        #expect(arrivalMaximizeEnds(window: 1, tiled: [2, 1], maximized: [1]))
    }

    @Test func aWindowThatLeftTheLayoutEndsTheMaximize() {
        #expect(arrivalMaximizeEnds(window: 1, tiled: [], maximized: [1]))
        #expect(arrivalMaximizeEnds(window: 1, tiled: [2], maximized: [1]))
    }

    @Test func aMaximizeThatTheUserEndedIsOver() {
        #expect(arrivalMaximizeEnds(window: 1, tiled: [1], maximized: []))
    }

    @Test func aNewFileWithoutAnArrivalKeepsTheMaximizeOfALoneWindow() {
        #expect(restoredArrival(saved: [], maximized: [1], tiled: [1]) == nil)
    }

    @Test func aNewFileSaysWhichWindowArrived() {
        #expect(restoredArrival(saved: [1], maximized: [1], tiled: [1]) == 1)
    }

    @Test func aSavedArrivalOfAWindowThatIsNotMaximizedAnymoreIsDropped() {
        #expect(restoredArrival(saved: [1], maximized: [], tiled: [1]) == nil)
        #expect(restoredArrival(saved: [1], maximized: [1], tiled: [2]) == nil)
    }

    @Test func anOldFileWithALoneMaximizedWindowIsTakenAsAnArrival() {
        // The state that left a window over the others: it must end when a second window joins.
        #expect(restoredArrival(saved: nil, maximized: [118944], tiled: [118944]) == 118944)
    }

    @Test func anOldFileWithCompanyOrNothingMaximizedHasNoArrival() {
        #expect(restoredArrival(saved: nil, maximized: [1], tiled: [1, 2]) == nil)
        #expect(restoredArrival(saved: nil, maximized: [], tiled: [1]) == nil)
        #expect(restoredArrival(saved: nil, maximized: [1, 2], tiled: [1]) == nil)
    }
}
