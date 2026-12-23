import CoreGraphics
import Foundation
import Testing
@testable import Core

// Viewport 1000x600, no gaps, default settings.
struct TabGroupTests {
    private let context = LayoutContext(viewport: CGRect(x: 0, y: 0, width: 1000, height: 600))
    private let whole = CGRect(x: 0, y: 0, width: 1000, height: 600)
    private let left = CGRect(x: 0, y: 0, width: 500, height: 600)
    private let right = CGRect(x: 500, y: 0, width: 500, height: 600)
    private let topRight = CGRect(x: 500, y: 0, width: 500, height: 300)
    private let bottomRight = CGRect(x: 500, y: 300, width: 500, height: 300)

    // 1 | 2 over 3
    private func threeWindows() -> DwindleEngine {
        var engine = DwindleEngine(settings: Settings())
        engine.insert(1, after: nil)
        engine.insert(2, after: 1)
        engine.insert(3, after: 2)
        _ = engine.frames(in: context, focused: 3)
        return engine
    }

    // 1 and 3 in tabs (3 shows) | 2
    private func groupOnTheLeft() -> DwindleEngine {
        var engine = threeWindows()
        _ = engine.perform(.stack(.left), focused: 3, in: context)
        return engine
    }

    // MARK: Join and leave

    @Test func joinMakesTheWindowATabOfTheTileOnThatSide() {
        var engine = threeWindows()
        #expect(engine.perform(.stack(.left), focused: 3, in: context) == true)
        #expect(engine.tabs(of: 1) == [1, 3])
        #expect(engine.tabs(of: 3) == [1, 3])
        #expect(engine.tabs(of: 2) == nil)
        #expect(engine.windows == [1, 3, 2])
        #expect(engine.tiles == [3, 2])
        #expect(engine.frames(in: context, focused: 3) == [1: left, 3: left, 2: right])
    }

    @Test func aThirdWindowJoinsAfterTheTabThatShows() {
        var afterTheLast = groupOnTheLeft()
        #expect(afterTheLast.perform(.stack(.left), focused: 2, in: context) == true)
        #expect(afterTheLast.tabs(of: 2) == [1, 3, 2])
        #expect(afterTheLast.frames(in: context, focused: 2) == [1: whole, 3: whole, 2: whole])

        var afterTheFirst = groupOnTheLeft()
        _ = afterTheFirst.frames(in: context, focused: 1)
        #expect(afterTheFirst.perform(.stack(.left), focused: 2, in: context) == true)
        #expect(afterTheFirst.tabs(of: 2) == [1, 2, 3])
    }

    @Test func onlyTheFocusedTabJoinsAnotherTile() {
        var engine = groupOnTheLeft()
        #expect(engine.perform(.stack(.right), focused: 3, in: context) == true)
        #expect(engine.tabs(of: 2) == [2, 3])
        #expect(engine.tabs(of: 1) == nil)
        #expect(engine.frames(in: context, focused: 3) == [1: left, 2: right, 3: right])
    }

    @Test func joinNeedsATileOnThatSide() {
        var engine = groupOnTheLeft()
        #expect(engine.perform(.stack(.left), focused: 3, in: context) == false)
        #expect(engine.tabs(of: 3) == [1, 3])
    }

    @Test(arguments: [
        (Direction.left, CGRect(x: 0, y: 0, width: 250, height: 600), CGRect(x: 250, y: 0, width: 250, height: 600)),
        (.right, CGRect(x: 250, y: 0, width: 250, height: 600), CGRect(x: 0, y: 0, width: 250, height: 600)),
        (.up, CGRect(x: 0, y: 0, width: 500, height: 300), CGRect(x: 0, y: 300, width: 500, height: 300)),
        (.down, CGRect(x: 0, y: 300, width: 500, height: 300), CGRect(x: 0, y: 0, width: 500, height: 300)),
    ])
    func leaveGivesTheTabATileOnThatSide(side: Direction, own: CGRect, other: CGRect) {
        var engine = groupOnTheLeft()
        #expect(engine.perform(.unstack(side), focused: 3, in: context) == true)
        #expect(engine.tabs(of: 1) == nil)
        #expect(engine.frames(in: context, focused: 3) == [3: own, 1: other, 2: right])
    }

    @Test func leaveNeedsAGroup() {
        var engine = groupOnTheLeft()
        #expect(engine.perform(.unstack(.right), focused: 2, in: context) == false)
    }

    // MARK: Toggle

    @Test func toggleGroupsATileWithTheTilesOfItsSplit() {
        var pair = threeWindows()
        #expect(pair.perform(.toggleTabs, focused: 2, in: context) == true)
        #expect(pair.tabs(of: 2) == [2, 3])
        #expect(pair.tiles == [1, 2])
        #expect(pair.frames(in: context, focused: 2) == [1: left, 2: right, 3: right])

        var all = threeWindows()
        #expect(all.perform(.toggleTabs, focused: 1, in: context) == true)
        #expect(all.tabs(of: 1) == [1, 2, 3])
        #expect(all.tiles == [1])
    }

    @Test func toggleTakesTheTabsOfAGroupInTheSameSplit() {
        var engine = groupOnTheLeft()
        #expect(engine.perform(.toggleTabs, focused: 2, in: context) == true)
        #expect(engine.tabs(of: 2) == [1, 3, 2])
        #expect(engine.tiles == [2])
    }

    @Test func toggleSplitsAGroupIntoTilesInTabOrder() {
        var engine = threeWindows()
        _ = engine.perform(.toggleTabs, focused: 1, in: context)
        #expect(engine.perform(.toggleTabs, focused: 3, in: context) == true)
        #expect(engine.tabs(of: 1) == nil)
        #expect(engine.windows == [1, 2, 3])
        #expect(engine.frames(in: context, focused: 3) == [1: left, 2: topRight, 3: bottomRight])
    }

    @Test func toggleNeedsASecondTile() {
        var engine = DwindleEngine(settings: Settings())
        engine.insert(1, after: nil)
        #expect(engine.perform(.toggleTabs, focused: 1, in: context) == false)
    }

    @Test func theHeightsOfAStackHaveNoMeaning() {
        var engine = groupOnTheLeft()
        #expect(engine.perform(.equalizeStack, focused: 3, in: context) == false)
        #expect(engine.perform(.windowHeight(.fraction(0.5)), focused: 3, in: context) == false)
    }

    // MARK: Windows that open and close

    // The window that was used last is also the one that macOS shows when the one over it goes away.
    @Test func theTabUsedBeforeTakesTheTileOfATabThatCloses() {
        var engine = threeWindows()
        _ = engine.perform(.toggleTabs, focused: 1, in: context)
        _ = engine.frames(in: context, focused: 1)
        engine.remove(1)
        #expect(engine.tabs(of: 2) == [2, 3])
        #expect(engine.tiles == [3])
    }

    @Test func theTabUsedBeforeShowsWhenTheOneOverItLeaves() {
        var engine = threeWindows()
        _ = engine.perform(.toggleTabs, focused: 1, in: context)
        _ = engine.frames(in: context, focused: 1)
        _ = engine.frames(in: context, focused: 3)
        #expect(engine.perform(.unstack(.right), focused: 3, in: context) == true)
        #expect(engine.tiles == [1, 3])
    }

    @Test func aSwapDoesNotChangeWhichTabWasUsedBefore() {
        var engine = threeWindows()
        _ = engine.perform(.toggleTabs, focused: 1, in: context)
        _ = engine.frames(in: context, focused: 2)
        _ = engine.frames(in: context, focused: 1)
        engine.relabel([2: 3, 3: 2])
        engine.remove(1)
        #expect(engine.tiles == [2])
    }

    @Test func theNextTabTakesTheTileWhenNoneWasUsed() {
        var engine = makeEngine(restoring: threeTabs().state, settings: Settings())
        engine.remove(1)
        #expect(engine.tiles == [2])
    }

    // 1, 2 and 3 in tabs (1 shows)
    private func threeTabs() -> DwindleEngine {
        var engine = threeWindows()
        _ = engine.perform(.stack(.left), focused: 2, in: context)
        _ = engine.perform(.stack(.left), focused: 3, in: context)
        _ = engine.frames(in: context, focused: 1)
        return engine
    }

    @Test func theTabBeforeTakesTheTileOfTheLastTab() {
        var engine = threeWindows()
        _ = engine.perform(.toggleTabs, focused: 3, in: context)
        engine.remove(3)
        #expect(engine.frames(in: context, focused: nil) == [1: left, 2: right])
        #expect(engine.tabs(of: 2) == nil)
    }

    @Test func aTabThatDoesNotShowClosesWithoutAChange() {
        var engine = groupOnTheLeft()
        engine.remove(1)
        #expect(engine.tabs(of: 3) == nil)
        #expect(engine.windows == [3, 2])
        #expect(engine.frames(in: context, focused: 3) == [3: left, 2: right])
    }

    @Test func aWindowOpensBesideTheGroup() {
        var engine = groupOnTheLeft()
        engine.insert(4, after: 1)
        #expect(engine.tabs(of: 1) == [1, 3])
        #expect(engine.windows == [1, 3, 4, 2])
        let top = CGRect(x: 0, y: 0, width: 500, height: 300)
        #expect(engine.frames(in: context, focused: 4) == [1: top, 3: top, 4: CGRect(x: 0, y: 300, width: 500, height: 300), 2: right])
    }

    // MARK: One tile

    @Test func moveAndSwapTakeTheWholeGroup() {
        var moved = groupOnTheLeft()
        #expect(moved.perform(.move(.right), focused: 1, in: context) == true)
        #expect(moved.frames(in: context, focused: 1) == [2: left, 1: right, 3: right])

        var swapped = groupOnTheLeft()
        swapped.swapTiles(2, 1)
        #expect(swapped.frames(in: context, focused: 2) == [2: left, 1: right, 3: right])
    }

    @Test func rotateTakesTheWholeGroup() {
        var engine = groupOnTheLeft()
        #expect(engine.perform(.rotate(clockwise: true), focused: 3, in: context) == true)
        #expect(engine.frames(in: context, focused: 3) == [2: left, 1: right, 3: right])
    }

    @Test func balanceCountsAGroupOnce() {
        var engine = groupOnTheLeft()
        #expect(engine.perform(.splitRatio(0.8, relative: false), focused: 1, in: context) == true)
        #expect(engine.frames(in: context, focused: 1)[2] == CGRect(x: 800, y: 0, width: 200, height: 600))
        #expect(engine.perform(.balance, focused: 1, in: context) == true)
        #expect(engine.frames(in: context, focused: 1) == [1: left, 3: left, 2: right])
    }

    @Test func aTabUnderAnotherOneResizesTheTile() {
        var engine = groupOnTheLeft()
        #expect(engine.perform(.resizeEdge(.right, 100), focused: 1, in: context) == true)
        let wide = CGRect(x: 0, y: 0, width: 600, height: 600)
        #expect(engine.frames(in: context, focused: 1) == [1: wide, 3: wide, 2: CGRect(x: 600, y: 0, width: 400, height: 600)])
    }

    @Test func focusEntersAGroupAtTheTabThatShowedLast() {
        var engine = groupOnTheLeft()
        _ = engine.frames(in: context, focused: 1)
        _ = engine.frames(in: context, focused: 2)
        #expect(engine.neighbor(of: 2, .left, wrap: false, in: context) == 1)
        _ = engine.frames(in: context, focused: 3)
        _ = engine.frames(in: context, focused: 2)
        #expect(engine.neighbor(of: 2, .left, wrap: false, in: context) == 3)
    }

    @Test func focusNeverStaysInTheGroup() {
        var engine = groupOnTheLeft()
        #expect(engine.neighbor(of: 1, .right, wrap: false, in: context) == 2)
        #expect(engine.neighbor(of: 1, .up, wrap: true, in: context) == nil)
        #expect(engine.neighbor(of: 3, .left, wrap: true, in: context) == 2)
    }

    @Test func aPatternCountsTiles() {
        var engine = groupOnTheLeft()
        #expect(engine.templateError(.threeQuarters, focused: 3) == nil)
        #expect(engine.perform(.applyTemplate(.threeQuarters), focused: 3, in: context) == true)
        let big = CGRect(x: 0, y: 0, width: 750, height: 600)
        #expect(engine.frames(in: context, focused: 3) == [1: big, 3: big, 2: CGRect(x: 750, y: 0, width: 250, height: 600)])
        #expect(engine.perform(.releaseTemplate, focused: 3, in: context) == true)
        #expect(engine.frames(in: context, focused: 3) == [1: left, 3: left, 2: right])
    }

    // MARK: Relabel

    @Test func twoTabsOfOneGroupTradePlaces() {
        var engine = groupOnTheLeft()
        engine.relabel([1: 3, 3: 1])
        #expect(engine.tabs(of: 1) == [3, 1])
        #expect(engine.frames(in: context, focused: 3) == [1: left, 3: left, 2: right])
    }

    @Test func tabsOfTwoGroupsTradePlaces() {
        var engine = groupOnTheLeft()
        engine.insert(4, after: 2)
        _ = engine.perform(.toggleTabs, focused: 4, in: context)
        // 1 and 3 | 2 and 4. 1 does not show, 4 does.
        engine.relabel([1: 4, 4: 1])
        #expect(engine.tabs(of: 3) == [4, 3])
        #expect(engine.tabs(of: 2) == [2, 1])
        #expect(engine.tiles == [3, 1])
        #expect(engine.frames(in: context, focused: nil) == [4: left, 3: left, 2: right, 1: right])
    }

    @Test func aTabAndAWindowOutsideTheGroupTradePlaces() {
        var shown = groupOnTheLeft()
        shown.relabel([3: 2, 2: 3])
        #expect(shown.tabs(of: 1) == [1, 2])
        #expect(shown.frames(in: context, focused: nil) == [1: left, 2: left, 3: right])

        var under = groupOnTheLeft()
        under.relabel([1: 2, 2: 1])
        #expect(under.tabs(of: 3) == [2, 3])
        #expect(under.frames(in: context, focused: nil) == [2: left, 3: left, 1: right])
    }

    // MARK: Saved state

    @Test func groupsAreSaved() throws {
        let data = try JSONEncoder().encode(groupOnTheLeft().state)
        var copy = makeEngine(restoring: try JSONDecoder().decode(LayoutState.self, from: data), settings: Settings())
        #expect(copy.tabs(of: 1) == [1, 3])
        #expect(copy.tiles == [3, 2])
        #expect(copy.frames(in: context, focused: nil) == [1: left, 3: left, 2: right])
    }

    @Test func aStateOfAnOlderVersionHasNoGroups() throws {
        let json = """
        {"tiling":{"_0":{"root":{"split":{"_0":{"orientation":"horizontal","pinned":false,"ratio":0.5,\
        "first":{"leaf":{"_0":1}},"second":{"leaf":{"_0":2}}}}}}}}
        """
        let state = try JSONDecoder().decode(LayoutState.self, from: Data(json.utf8))
        var engine = makeEngine(restoring: state, settings: Settings())
        #expect(engine.tabs(of: 1) == nil)
        #expect(engine.frames(in: context, focused: nil) == [1: left, 2: right])
    }

    @Test func groupsThatDoNotFitTheTreeAreDropped() throws {
        let json = """
        {"tiling":{"_0":{"groups":[[],[9],[8,9],[1,2]],"root":{"split":{"_0":{"orientation":"horizontal","pinned":false,"ratio":0.5,\
        "first":{"leaf":{"_0":1}},"second":{"leaf":{"_0":2}}}}}}}}
        """
        let state = try JSONDecoder().decode(LayoutState.self, from: Data(json.utf8))
        var engine = makeEngine(restoring: state, settings: Settings())
        #expect(engine.windows == [1, 2])
        #expect(engine.frames(in: context, focused: nil) == [1: left, 2: right])
    }

    @Test func makingTabsIsAStepOfUndoAndChoosingATabIsNot() {
        var engine = DwindleEngine(settings: Settings())
        engine.insert(1, after: nil)
        engine.insert(2, after: 1)
        let tiles = LayoutStep(layout: engine.state)
        _ = engine.perform(.toggleTabs, focused: 1, in: context)
        let tabs = LayoutStep(layout: engine.state)
        _ = engine.frames(in: context, focused: 2)
        let otherTab = LayoutStep(layout: engine.state)
        #expect(tiles.isRearranged(by: tabs, settings: Settings()))
        #expect(!tabs.isRearranged(by: otherTab, settings: Settings()))
    }

    // MARK: Drops

    @Test func aDropOnTheMiddleOfAGroupTradesPlacesWithTheTabThatShows() {
        var after = DropPlan.apply(.middle(3), dragged: 2, to: groupOnTheLeft(), in: context)
        #expect(after?.tabs(of: 2) == [1, 2])
        #expect(after?.frames(in: context, focused: 2) == [1: left, 2: left, 3: right])
    }

    @Test func aDropBesideAGroupOpensATileThere() {
        var after = DropPlan.apply(.beside(3, .left), dragged: 2, to: groupOnTheLeft(), in: context)
        #expect(after?.tabs(of: 1) == [1, 3])
        #expect(after?.frames(in: context, focused: 2) == [2: left, 1: right, 3: right])
    }

    @Test func aDraggedTabLeavesItsGroup() {
        var after = DropPlan.apply(.screenEdge(.right), dragged: 1, to: groupOnTheLeft(), in: context)
        #expect(after?.tabs(of: 3) == nil)
        #expect(after?.frames(in: context, focused: 1)[1] == right)
    }

    // MARK: Overview

    @Test func theOverviewShowsTheTabsSideBySide() {
        let engine = groupOnTheLeft()
        #expect(engine.overview(in: context, focused: 3).frames == [
            1: CGRect(x: 0, y: 0, width: 500, height: 300),
            3: CGRect(x: 0, y: 300, width: 500, height: 300),
            2: right,
        ])
    }
}

struct TabTargetTests {
    @Test func itReadsTheWordsOfTheCommand() {
        #expect(TabTarget(parsing: "next") == .next)
        #expect(TabTarget(parsing: "prev") == .prev)
        #expect(TabTarget(parsing: "1") == .number(1))
        #expect(TabTarget(parsing: "9") == .number(9))
    }

    @Test(arguments: ["0", "10", "-1", "+1", "last", "", "1.5"])
    func itRefusesOtherWords(word: String) {
        #expect(TabTarget(parsing: word) == nil)
    }

    @Test func nextAndPrevGoAround() {
        #expect(TabTarget.next.resolve(from: 0, count: 3) == 1)
        #expect(TabTarget.next.resolve(from: 2, count: 3) == 0)
        #expect(TabTarget.prev.resolve(from: 0, count: 3) == 2)
    }

    @Test func aNumberPastTheLastTabHasNoTab() {
        #expect(TabTarget.number(3).resolve(from: 0, count: 3) == 2)
        #expect(TabTarget.number(4).resolve(from: 0, count: 3) == nil)
    }
}
