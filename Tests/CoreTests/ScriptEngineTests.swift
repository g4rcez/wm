import CoreGraphics
import Foundation
import Testing
@testable import Core

// The layout "columns" on a screen of 1600x1000. The engine gets its cells with `take`, as the app does after Lua has answered.
struct ScriptEngineTests {
    private let wide = LayoutContext(viewport: CGRect(x: 0, y: 0, width: 1600, height: 1000))
    private let halves = [CGRect(x: 0, y: 0, width: 0.5, height: 1), CGRect(x: 0.5, y: 0, width: 0.5, height: 1)]

    private func engine(settings: Settings = Settings()) -> ScriptEngine {
        var engine = ScriptEngine(name: "columns", settings: settings)
        engine.insert(1, after: nil)
        engine.insert(2, after: 1)
        return engine
    }

    private func filled() -> ScriptEngine {
        var engine = engine()
        _ = engine.take(halves, for: engine.request(in: wide, focused: 1))
        return engine
    }

    private func frames(_ engine: ScriptEngine, _ context: LayoutContext) -> [WindowID: CGRect] {
        var copy = engine
        return copy.frames(in: context, focused: 1)
    }

    // MARK: Names

    @Test func onlyADefinedNameIsALayout() {
        #expect(LayoutKind(rawValue: "columns") == nil)
        #expect(LayoutKind("columns", scripts: []) == nil)
        #expect(LayoutKind("columns", scripts: ["columns"]) == .script("columns"))
        #expect(LayoutKind("grid", scripts: ["columns"]) == .grid)
        #expect(LayoutKind.allCases.map(\.rawValue) == ["tiling", "scrolling", "master", "monocle", "grid", "floating"])
    }

    @Test func aLayoutIsSavedAsItsWord() throws {
        let kinds: [String: LayoutKind] = ["1": .grid, "2": .script("columns")]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(kinds)
        #expect(String(decoding: data, as: UTF8.self) == #"{"1":"grid","2":"columns"}"#)
        #expect(try JSONDecoder().decode([String: LayoutKind].self, from: data) == kinds)
    }

    @Test func aLayoutThatIsGoneBecomesTheDefaultOne() {
        var settings = Settings()
        settings.scriptLayouts = ["columns": 1]
        settings.layout = .script("columns")
        #expect(settings.existing(.script("columns")) == .script("columns"))
        #expect(settings.existing(.script("gone")) == .script("columns"))
        #expect(settings.existing(.grid) == .grid)
        settings.scriptLayouts = [:]
        #expect(settings.existing(.script("columns")) == .tiling)
        settings.layout = .master
        #expect(settings.existing(.script("columns")) == .master)
    }

    @Test func theMenuBarShowsTheFirstLetterOfTheName() {
        #expect(StatusLabel.letter(layout: .script("columns"), floating: false) == "C")
        #expect(StatusLabel.letter(layout: .script("columns"), floating: false, modes: [.script("columns"): "||"]) == "||")
    }

    // MARK: Placement

    @Test func theWindowsShowAsAGridBeforeTheFirstAnswer() {
        let script = engine()
        #expect(!script.hasCells)
        #expect(frames(script, wide) == [
            1: CGRect(x: 0, y: 0, width: 800, height: 1000), 2: CGRect(x: 800, y: 0, width: 800, height: 1000),
        ])
    }

    @Test func theCellsPlaceTheWindowsInOrder() {
        var script = engine()
        let moved = script.take(
            [CGRect(x: 0, y: 0, width: 0.25, height: 1), CGRect(x: 0.25, y: 0, width: 0.75, height: 0.5)],
            for: script.request(in: wide, focused: 1))
        #expect(moved)
        #expect(frames(script, wide) == [
            1: CGRect(x: 0, y: 0, width: 400, height: 1000), 2: CGRect(x: 400, y: 0, width: 1200, height: 500),
        ])
    }

    @Test func theGapsAreAtTheEdgeAndBetweenTheWindows() {
        let script = filled()
        var context = wide
        context.gaps = Gaps(inner: 10, outer: 20)
        #expect(frames(script, context) == [
            1: CGRect(x: 20, y: 20, width: 775, height: 960), 2: CGRect(x: 805, y: 20, width: 775, height: 960),
        ])
    }

    @Test func aCellSmallerThanTheGapStillHasAPlace() throws {
        var script = engine()
        _ = script.take(
            [CGRect(x: 0, y: 0, width: 0.01, height: 1), CGRect(x: 0.01, y: 0, width: 0.99, height: 1)],
            for: script.request(in: wide, focused: 1))
        var context = wide
        context.gaps = Gaps(inner: 40, outer: 20)
        let small = try #require(frames(script, context)[1])
        #expect(small.isFinite)
        #expect(small.width > 0)
    }

    @Test func anAnswerForAnotherNumberOfWindowsOrAnotherLayoutIsNotUsed() {
        var script = engine()
        let old = script.request(in: wide, focused: 1)
        script.insert(3, after: 2)
        let tookOld = script.take(halves, for: old)
        #expect(!tookOld)
        #expect(script.answered == nil)
        #expect(!script.hasCells)
        #expect(frames(script, wide)[1]?.size == CGSize(width: 800, height: 500))

        var other = engine()
        var request = other.request(in: wide, focused: 1)
        request.name = "rows"
        let tookOther = other.take(halves, for: request)
        #expect(!tookOther)
        #expect(other.answered == nil)
    }

    @Test func theSameCellsAgainMoveNothing() {
        var script = filled()
        let request = script.request(in: wide, focused: 2)
        let moved = script.take(halves, for: request)
        #expect(!moved)
        #expect(script.answered == request)
    }

    // MARK: Requests

    @Test func aRequestSaysWhatTheFunctionNeeds() {
        var settings = Settings()
        settings.master.count = 2
        settings.master.ratio = 0.6
        var context = wide
        context.gaps = Gaps(inner: 10, outer: 20)
        let script = engine(settings: settings)
        #expect(script.request(in: context, focused: 2) == ScriptRequest(
            name: "columns", count: 2, width: 1560, height: 960, focused: 2, mainCount: 2, mainRatio: 0.6))
        #expect(script.request(in: context, focused: 9).focused == nil)
        #expect(script.request(in: context, focused: nil).focused == nil)
    }

    // MARK: Commands

    @Test func moveSwapsByPositionAndRotateTurnsTheOrder() {
        var script = filled()
        let moved = script.perform(.move(.right), focused: 1, in: wide)
        #expect(moved)
        #expect(script.windows == [2, 1])
        #expect(frames(script, wide)[1] == CGRect(x: 800, y: 0, width: 800, height: 1000))
        let atTheEdge = script.perform(.move(.right), focused: 1, in: wide)
        #expect(!atTheEdge)
        script.insert(3, after: 1)
        let turned = script.perform(.rotate(clockwise: true), focused: nil, in: wide)
        #expect(turned)
        #expect(script.windows == [3, 2, 1])
    }

    @Test func theFocusGoesByPosition() {
        var script = filled()
        let right = script.neighbor(of: 1, .right, wrap: false, in: wide)
        let left = script.neighbor(of: 1, .left, wrap: false, in: wide)
        #expect(right == 2)
        #expect(left == nil)
    }

    @Test func theMainCountAndRatioHaveTheLimitsOfTheMasterLayout() {
        var script = engine()
        let more = script.perform(.masterCount(1, relative: true), focused: nil, in: wide)
        #expect(more)
        #expect(script.request(in: wide, focused: 1).mainCount == 2)
        _ = script.perform(.masterCount(-5, relative: true), focused: nil, in: wide)
        #expect(script.request(in: wide, focused: 1).mainCount == 1)
        _ = script.perform(.masterCount(500, relative: false), focused: nil, in: wide)
        #expect(script.request(in: wide, focused: 1).mainCount == 99)
        _ = script.perform(.masterRatio(0.7, relative: false), focused: nil, in: wide)
        #expect(script.request(in: wide, focused: 1).mainRatio == 0.7)
        _ = script.perform(.masterRatio(3, relative: true), focused: nil, in: wide)
        #expect(script.request(in: wide, focused: 1).mainRatio == 0.9)
        let broken = script.perform(.masterRatio(.nan, relative: false), focused: nil, in: wide)
        #expect(!broken)
    }

    @Test func aResizeABalanceAndATilePatternChangeNothing() {
        var script = filled()
        let resized = script.perform(.resizeEdge(.right, 50), focused: 1, in: wide)
        let balanced = script.perform(.balance, focused: 1, in: wide)
        let tiled = script.perform(.applyTemplate(.two), focused: 1, in: wide)
        #expect(!resized)
        #expect(!balanced)
        #expect(!tiled)
        #expect(script.templateError(.two, focused: 1) == "tile templates are for the tiling and scrolling layouts")
    }

    // MARK: Saved state

    @Test func aRestartKeepsTheOrderTheValuesAndTheCells() throws {
        var script = filled()
        _ = script.perform(.masterCount(3, relative: false), focused: nil, in: wide)
        _ = script.take(
            [CGRect(x: 0, y: 0, width: 0.25, height: 1), CGRect(x: 0.25, y: 0, width: 0.75, height: 1)],
            for: script.request(in: wide, focused: 1))
        let saved = try JSONDecoder().decode(LayoutState.self, from: JSONEncoder().encode(script.state))
        #expect(saved.kind == .script("columns"))
        let copy = try #require(makeEngine(restoring: saved, settings: Settings()) as? ScriptEngine)
        #expect(copy.windows == [1, 2])
        #expect(copy.request(in: wide, focused: 1).mainCount == 3)
        #expect(frames(copy, wide)[2] == CGRect(x: 400, y: 0, width: 1200, height: 1000))
        // The function may be another one after the restart, so it is asked again.
        #expect(copy.answered == nil)
    }

    @Test func savedCellsOutOfSightAreDropped() throws {
        var script = ScriptEngine(name: "columns", settings: Settings())
        script.insert(1, after: nil)
        let request = script.request(in: wide, focused: 1)
        _ = script.take([CGRect(x: 5, y: 5, width: 0.1, height: 0.1)], for: request)
        let saved = try JSONDecoder().decode(LayoutState.self, from: JSONEncoder().encode(script.state))
        let copy = try #require(makeEngine(restoring: saved, settings: Settings()) as? ScriptEngine)
        #expect(copy.windows == [1])
        #expect(copy.hasCells == false)
    }

    @Test func theSavedStateOfABuiltInLayoutIsTheSameAsBefore() throws {
        var grid = GridEngine(settings: Settings())
        grid.insert(1, after: nil)
        grid.insert(2, after: 1)
        #expect(String(decoding: try JSONEncoder().encode(grid.state), as: UTF8.self) == #"{"grid":{"_0":{"order":[1,2]}}}"#)
        var master = MasterEngine(settings: Settings())
        master.insert(1, after: nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        #expect(String(decoding: try encoder.encode(master.state), as: UTF8.self)
            == #"{"master":{"_0":{"configCount":1,"configOrientation":"left","configRatio":0.55,"count":1,"order":[1],"orientation":"left","ratio":0.55}}}"#)
    }

    // MARK: Undo

    @Test func newCellsAreNoStepOfUndoAndANewMainCountIsOne() {
        let before = LayoutStep(layout: engine().state)
        let answered = LayoutStep(layout: filled().state)
        #expect(!before.isRearranged(by: answered, settings: Settings()))
        var changed = filled()
        _ = changed.perform(.masterCount(2, relative: false), focused: nil, in: wide)
        #expect(answered.isRearranged(by: LayoutStep(layout: changed.state), settings: Settings()))
        var moved = filled()
        _ = moved.perform(.move(.right), focused: 1, in: wide)
        #expect(answered.isRearranged(by: LayoutStep(layout: moved.state), settings: Settings()))
    }
}
