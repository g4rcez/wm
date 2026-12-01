import CoreGraphics
import Foundation
import Testing
@testable import Core

// A portrait screen: 800 wide, 1000 high, no gaps. A window that must disappear goes to (4000, 3000).
struct ScrollingOrientationTests {
    private let portrait = LayoutContext(
        viewport: CGRect(x: 0, y: 0, width: 800, height: 1000), gaps: Gaps(), hiddenCorner: CGPoint(x: 4000, y: 3000))
    private let landscape = LayoutContext(
        viewport: CGRect(x: 0, y: 0, width: 1000, height: 800), gaps: Gaps(), hiddenCorner: CGPoint(x: 4000, y: 3000))

    private func engine(_ count: WindowID, _ orientation: ScrollOrientation) -> ScrollingEngine {
        var settings = Settings()
        settings.scrolling.singleWindowFit = .keep  // these tests are about widths; a lone column fills by default
        settings.scrolling.orientation = orientation
        var engine = ScrollingEngine(settings: settings)
        for id in 1...count { engine.insert(id, after: id == 1 ? nil : id - 1) }
        return engine
    }

    @Test func rowsFillTheWidthAndTakeHalfTheHeight() {
        var engine = engine(1, .vertical)
        #expect(engine.frames(in: portrait, focused: 1) == [1: CGRect(x: 0, y: 0, width: 800, height: 500)])
    }

    @Test func theStripScrollsDownToTheFocusedRow() {
        var engine = engine(3, .vertical)
        #expect(engine.frames(in: portrait, focused: 3) == [
            1: CGRect(x: 4000, y: 3000, width: 800, height: 500),
            2: CGRect(x: 0, y: 0, width: 800, height: 500),
            3: CGRect(x: 0, y: 500, width: 800, height: 500),
        ])
    }

    @Test func downAndUpMoveAlongTheStripAndSidewaysHasNowhereToGo() {
        var engine = engine(2, .vertical)
        #expect(engine.neighbor(of: 1, .down, wrap: false, in: portrait) == 2)
        #expect(engine.neighbor(of: 2, .up, wrap: false, in: portrait) == 1)
        #expect(engine.neighbor(of: 1, .right, wrap: false, in: portrait) == nil)
    }

    @Test func aStackSitsSideBySideInsideARow() {
        var engine = engine(2, .vertical)
        let joined = engine.perform(.stack(.up), focused: 2, in: portrait)
        #expect(joined)
        #expect(engine.frames(in: portrait, focused: 1) == [
            1: CGRect(x: 0, y: 0, width: 400, height: 500),
            2: CGRect(x: 400, y: 0, width: 400, height: 500),
        ])
    }

    @Test func resizingTheHeightResizesTheRow() {
        var engine = engine(2, .vertical)
        let resized = engine.perform(.resize(.height, 100), focused: 1, in: portrait)
        #expect(resized)
        let frames = engine.frames(in: portrait, focused: 1)
        #expect(frames[1] == CGRect(x: 0, y: 0, width: 800, height: 600))
        #expect(frames[2] == CGRect(x: 0, y: 600, width: 800, height: 500))
    }

    @Test func overviewDrawsTheRowsInScreenSpace() {
        let engine = engine(2, .vertical)
        let overview = engine.overview(in: portrait, focused: 1)
        #expect(overview.frames == [
            1: CGRect(x: 0, y: 0, width: 800, height: 500),
            2: CGRect(x: 0, y: 500, width: 800, height: 500),
        ])
        #expect(overview.viewports == [CGRect(x: 0, y: 0, width: 800, height: 1000)])
    }

    @Test func aWindowKnowsWhichScreenAxisItsStripScrollsAlong() {
        let vertical = engine(1, .vertical)
        #expect(vertical.screenAxis(of: 1, in: portrait) == .vertical)
        let horizontal = engine(1, .horizontal)
        #expect(horizontal.screenAxis(of: 1, in: portrait) == .horizontal)
        #expect(horizontal.screenAxis(of: 9, in: portrait) == nil)
    }

    @Test func autoRunsDownAPortraitScreenAndAcrossALandscapeOne() {
        var tall = engine(2, .auto)
        #expect(tall.frames(in: portrait, focused: 1) == [
            1: CGRect(x: 0, y: 0, width: 800, height: 500),
            2: CGRect(x: 0, y: 500, width: 800, height: 500),
        ])
        var wide = engine(2, .auto)
        #expect(wide.frames(in: landscape, focused: 1) == [
            1: CGRect(x: 0, y: 0, width: 500, height: 800),
            2: CGRect(x: 500, y: 0, width: 500, height: 800),
        ])
    }

    @Test func horizontalStaysHorizontalOnAPortraitScreen() {
        var engine = engine(2, .horizontal)
        #expect(engine.frames(in: portrait, focused: 1) == [
            1: CGRect(x: 0, y: 0, width: 400, height: 1000),
            2: CGRect(x: 400, y: 0, width: 400, height: 1000),
        ])
    }

    @Test func theOrientationOfTheWorkspaceWinsAndToggleTurnsWhatTheScreenShows() {
        var engine = engine(2, .auto)
        let turned = engine.perform(.stripOrientation(nil), focused: nil, in: portrait)
        #expect(turned)
        #expect(!engine.runsVertically(in: portrait))
        #expect(engine.frames(in: portrait, focused: 1)[2] == CGRect(x: 400, y: 0, width: 400, height: 1000))
        let back = engine.perform(.stripOrientation(.vertical), focused: nil, in: landscape)
        #expect(back)
        #expect(engine.runsVertically(in: landscape))
        let again = engine.perform(.stripOrientation(.vertical), focused: nil, in: landscape)
        #expect(!again)
    }

    @Test func theStripScrollsToTheFocusedWindowAfterATurn() {
        var engine = engine(4, .horizontal)
        _ = engine.frames(in: landscape, focused: 4)
        _ = engine.perform(.stripOrientation(.vertical), focused: 4, in: landscape)
        #expect(engine.frames(in: landscape, focused: 4)[4] == CGRect(x: 0, y: 400, width: 1000, height: 400))
    }

    @Test func theChosenOrientationAndSideSurviveAReloadAndSaving() throws {
        var engine = engine(2, .horizontal)
        _ = engine.perform(.stripOrientation(.vertical), focused: nil, in: landscape)
        _ = engine.perform(.stripSide(nil), focused: nil, in: landscape)

        #expect(ScrollingEngine(settings: Settings(), keeping: engine).runsVertically(in: landscape))
        let data = try JSONEncoder().encode(engine.state)
        let state = try JSONDecoder().decode(LayoutState.self, from: data)
        let copy = try #require(makeEngine(restoring: state, settings: Settings()) as? ScrollingEngine)
        #expect(copy.runsVertically(in: landscape))
        // The setting is on the right, so the toggle chose the left; another toggle is a change back.
        var toggled = copy
        let changed = toggled.perform(.stripSide(.left), focused: nil, in: landscape)
        #expect(!changed)
    }

    @Test func aStateSavedWithoutAChoiceFollowsTheConfig() throws {
        let data = try JSONEncoder().encode(engine(1, .horizontal).state)
        #expect(!String(decoding: data, as: UTF8.self).contains("orientation"))
        let state = try JSONDecoder().decode(LayoutState.self, from: data)
        var settings = Settings()
        settings.scrolling.orientation = .vertical
        let copy = try #require(makeEngine(restoring: state, settings: settings) as? ScrollingEngine)
        #expect(copy.runsVertically(in: landscape))
    }
}
