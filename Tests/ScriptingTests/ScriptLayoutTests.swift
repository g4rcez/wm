import Core
import CoreGraphics
import Foundation
import Testing
@testable import Scripting

/// The answers that a host gave, in order.
private final class Answers: @unchecked Sendable {
    private let lock = NSLock()
    private var _all: [ScriptAnswer] = []
    var all: [ScriptAnswer] { lock.withLock { _all } }
    func add(_ answer: ScriptAnswer) { lock.withLock { _all.append(answer) } }
}

/// `wm.dispatch` does not return before `free` is signalled, as a command that waits for the main thread of the app.
private final class BusyBridge: HostBridge, @unchecked Sendable {
    let started = DispatchSemaphore(value: 0)
    let free = DispatchSemaphore(value: 0)
    func dispatch(_ command: String, window: UInt32?) -> (exitCode: Int32, stdout: String, stderr: String) {
        started.signal()
        _ = free.wait(timeout: .now() + 5)
        return (0, "", "")
    }
    func query(_ what: String) -> LuaValue { .nil }
    func exec(_ command: String) {}
    func log(_ message: String) {}
}

// The two examples of docs/src/content/docs/layouts.md. `theExamplesOfTheDocsAreTheOnesTestedHere` keeps them the same.
private let columnsExample = """
wm.layout("columns", function(ctx)
  local cells = {}
  for i = 1, ctx.count do
    cells[i] = { (i - 1) / ctx.count, 0, 1 / ctx.count, 1 }
  end
  return cells
end)

wm.config { layout = "columns" }            -- the default layout
wm.workspace("3", { layout = "columns" })   -- one workspace
wm.bind("alt-c", "layout set columns")      -- a key
"""

private let accordionExample = """
-- The focused window takes main_ratio of the width, and the others share the rest.
wm.layout("accordion", function(ctx)
  if ctx.count == 1 then return { { 0, 0, 1, 1 } } end
  local small = (1 - ctx.main_ratio) / (ctx.count - 1)
  local cells, x = {}, 0
  for i = 1, ctx.count do
    local width = i == (ctx.focused or 1) and ctx.main_ratio or small
    cells[i] = { x, 0, width, 1 }
    x = x + width
  end
  return cells
end)

wm.bind("alt-equal", "layout master ratio +0.05")
wm.bind("alt-minus", "layout master ratio -0.05")
"""

@Suite("wm.layout", .serialized)
struct ScriptLayoutTests {
    private let bridge = FakeBridge()
    private let host: LuaHost
    private let dir: ConfigDir
    private let answers = Answers()

    init() throws {
        host = LuaHost(bridge: bridge)
        dir = try ConfigDir()
    }

    private func load(_ script: String, settings: String? = nil) throws -> LoadedConfig {
        if let settings { try dir.write("settings.toml", settings) }
        return try host.load(configURL: dir.write("init.lua", script))
    }

    private func loadError(_ script: String, settings: String? = nil) -> String {
        do {
            _ = try load(script, settings: settings)
            return ""
        } catch { return "\(error)" }
    }

    private func request(_ name: String, count: Int, focused: Int? = 1) -> ScriptRequest {
        ScriptRequest(name: name, count: count, width: 1600, height: 1000, focused: focused, mainCount: 1, mainRatio: 0.5)
    }

    /// What the function of the layout `name` in `script` answers.
    private func answer(_ script: String, _ name: String = "own", count: Int, focused: Int? = 1) throws -> ScriptAnswer? {
        let id = try #require(try load(script).settings.scriptLayouts[name])
        host.layout(function: id, request(name, count: count, focused: focused)) { [answers] in answers.add($0) }
        host.flush()
        return answers.all.last
    }

    // MARK: Running

    @Test func theColumnsOfTheDocsFillTheScreen() throws {
        let answer = try answer(columnsExample, "columns", count: 2)
        #expect(answer == .cells([CGRect(x: 0, y: 0, width: 0.5, height: 1), CGRect(x: 0.5, y: 0, width: 0.5, height: 1)]))
    }

    @Test func theAccordionOfTheDocsFollowsTheFocus() throws {
        let answer = try answer(accordionExample, "accordion", count: 3, focused: 2)
        #expect(answer == .cells([
            CGRect(x: 0, y: 0, width: 0.25, height: 1), CGRect(x: 0.25, y: 0, width: 0.5, height: 1),
            CGRect(x: 0.75, y: 0, width: 0.25, height: 1),
        ]))
    }

    @Test func theExamplesOfTheDocsAreTheOnesTestedHere() throws {
        var root = URL(fileURLWithPath: #filePath)
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        let docs = try String(contentsOf: root.appendingPathComponent("docs/src/content/docs/layouts.md"), encoding: .utf8)
        #expect(docs.contains("```lua\n" + columnsExample + "\n```"))
        #expect(docs.contains("```lua\n" + accordionExample + "\n```"))
    }

    @Test func theFunctionGetsWhatItNeeds() throws {
        let script = """
        wm.layout("own", function(ctx)
          wm.log(ctx.count, ctx.width, ctx.height, ctx.focused, ctx.main_count, ctx.main_ratio)
          return { { 0, 0, 1, 1 } }
        end)
        """
        _ = try answer(script, count: 1, focused: 1)
        _ = try answer(script, count: 1, focused: nil)
        #expect(bridge.logs == ["1 1600 1000 1 1 0.5", "1 1600 1000 nil 1 0.5"])
    }

    @Test(arguments: [
        ("error('no way')", "layout 'own': ", "no way"),
        ("return nil", "layout 'own': ", "the function must return a list of cells"),
        ("return { x = 1 }", "layout 'own': ", "the function must return a list of cells"),
        ("return {}", "layout 'own': ", "the function returned 0 cells for 2 windows"),
        ("return { { 0, 0, 1, 1 } }", "layout 'own': ", "the function returned 1 cells for 2 windows"),
        ("return { { 0, 0, 1, 1 }, 5 }", "layout 'own': ", "cell 2 must be { x, y, width, height }"),
        ("return { { 0, 0, 1 }, { 0, 0, 1, 1 } }", "layout 'own': ", "cell 1 must be { x, y, width, height }, four numbers"),
        ("return { { 0, 0, 1, 1 }, { 0, 0, 0 / 0, 1 } }", "layout 'own': ", "cell 2 must have finite numbers"),
        ("return { { 0, 0, 1, 1 }, { 0, 0, 0, 1 } }", "layout 'own': ", "cell 2 is too small"),
        ("return { { 0, 0, -1, 1 }, { 0, 0, 1, 1 } }", "layout 'own': ", "cell 1 is too small"),
        ("return { { 0, 0, 1, 1 }, { 0.5, 0, 0.75, 1 } }", "layout 'own': ", "cell 2 must stay inside 0 to 1: it goes from 0.5, 0.0 to 1.25, 1.0"),
        ("return { print, print }", "layout 'own': ", "cell 1 must be { x, y, width, height }"),
        ("local t = {}; t[1], t[2] = t, t; return t", "layout 'own': ", "cell 1 must be { x, y, width, height }, four numbers"),
    ])
    func aWrongAnswerSaysWhatIsWrong(body: String, layout: String, expected: String) throws {
        guard case .failed(let message)? = try answer("wm.layout('own', function(ctx) \(body) end)", count: 2) else {
            Issue.record("the layout should fail")
            return
        }
        #expect(message.hasPrefix(layout))
        #expect(message.contains(expected))
    }

    @Test func aCellThatIsOutsideByARoundingErrorIsCut() throws {
        let answer = try answer("wm.layout('own', function() return { { -0.0001, 0, 1.0002, 1 } } end)", count: 1)
        #expect(answer == .cells([CGRect(x: 0, y: 0, width: 1, height: 1)]))
    }

    // The result is read after the time limit of the function: 400 million numbers would never end.
    @Test func aHugeAnswerIsRefusedAtOnce() throws {
        let script = """
        wm.layout("own", function()
          local row, cells = {}, {}
          for i = 1, 2e4 do row[i] = 0 end
          for i = 1, 2e4 do cells[i] = row end
          return cells
        end)
        """
        let start = ContinuousClock.now
        #expect(try answer(script, count: 1) == .failed("layout 'own': the function returned 20000 cells for 1 windows"))
        #expect(ContinuousClock.now - start < .milliseconds(900))
    }

    @Test func anEndlessLoopEndsSoonAndTheHostStillWorks() throws {
        let script = """
        wm.layout("own", function() while true do pcall(function() while true do end end) end end)
        wm.on("after", function() wm.dispatch("focus left") end)
        """
        let start = ContinuousClock.now
        let answer = try answer(script, count: 1)
        #expect(ContinuousClock.now - start < .milliseconds(900))
        #expect(answer == .failed("layout 'own': the function ran longer than 50 milliseconds and was aborted"))
        host.fire(event: "after", payload: [:])
        host.flush()
        #expect(bridge.dispatched == ["focus left"])
        #expect(bridge.logs == [])
    }

    @Test(arguments: [
        ("wm.dispatch('focus left')", "wm.dispatch does not work in a layout function"),
        ("wm.exec('true')", "wm.exec does not work in a layout function"),
        ("wm.spawn('true', print)", "wm.spawn does not work in a layout function"),
        ("wm.query('windows')", "wm.query does not work in a layout function"),
        ("wm.every(1, print)", "wm.every does not work in a layout function"),
        ("timer.cancel()", "cancel does not work in a layout function"),
        ("wm.on('window_open', print)", "wm.on does not work in a layout function"),
        ("wm.press('play')", "wm.press does not work in a layout function"),
        ("item:set({ label = 'x' })", "set does not work in a layout function"),
        ("wm.bind('alt-h', 'focus left')", "wm.bind can only be called while the config file loads"),
    ])
    func aLayoutFunctionOnlyComputes(call: String, expected: String) throws {
        let script = """
        timer = wm.every(3600, function() end)
        item = wm.bar():item("clock")
        wm.layout("own", function() \(call) return { { 0, 0, 1, 1 } } end)
        wm.on("after", function() wm.dispatch("focus right") end)
        """
        guard case .failed(let message)? = try answer(script, count: 1) else {
            Issue.record("the layout should fail")
            return
        }
        #expect(message.contains("init.lua:3: " + expected))
        // Outside the layout function the same functions work again.
        host.fire(event: "after", payload: [:])
        host.flush()
        #expect(bridge.dispatched == ["focus right"])
        #expect(bridge.execs == [])
        #expect(bridge.spawned == [])
    }

    @Test func aFunctionOfAnOlderConfigGetsAnAnswer() throws {
        let old = try #require(try load(columnsExample).settings.scriptLayouts["columns"])
        let new = try #require(try load(columnsExample).settings.scriptLayouts["columns"])
        #expect(old != new)
        host.layout(function: old, request("columns", count: 1)) { [answers] in answers.add($0) }
        host.flush()
        #expect(answers.all == [.replaced])
    }

    @Test func aReloadThatFailsKeepsTheOldFunctions() throws {
        let id = try #require(try load(columnsExample).settings.scriptLayouts["columns"])
        #expect(loadError("error('broken')").contains("broken"))
        host.layout(function: id, request("columns", count: 1)) { [answers] in answers.add($0) }
        host.flush()
        #expect(answers.all == [.cells([CGRect(x: 0, y: 0, width: 1, height: 1)])])
    }

    /// The main thread asks for the cells, and Lua may be waiting for the main thread: a caller that waits would stop the app for good.
    @Test func aRequestReturnsAtOnceWhileLuaIsBusy() throws {
        let busy = BusyBridge()
        let host = LuaHost(bridge: busy)
        let config = try host.load(configURL: dir.write("init.lua", columnsExample + "\nwm.on('slow', function() wm.dispatch('x') end)"))
        let id = try #require(config.settings.scriptLayouts["columns"])
        host.fire(event: "slow", payload: [:])
        busy.started.wait()

        host.layout(function: id, request("columns", count: 1)) { [answers] in answers.add($0) }

        #expect(answers.all == [])
        busy.free.signal()
        host.flush()
        #expect(answers.all == [.cells([CGRect(x: 0, y: 0, width: 1, height: 1)])])
    }

    // MARK: Names

    @Test func aNameWorksWhereverALayoutDoes() throws {
        let config = try load("""
        wm.layout("own", function() return {} end)
        wm.config { layout = "own", menubar = { modes = { own = "||" } } }
        wm.workspace("3", { layout = "own", on_empty = { cmd = "true", layout = "own" } })
        wm.rule { app = "Notes", layout = "own" }
        wm.exec("true", { layout = "own" })
        """)
        #expect(config.settings.layout == .script("own"))
        #expect(config.settings.menuBar.modes == [.script("own"): "||"])
        #expect(config.workspaceLayouts == ["3": .script("own")])
        #expect(config.workspaceRules["3"]?.onEmpty?.rule?.layout == .script("own"))
        #expect(config.rules.first?.layout == .script("own"))
        #expect(bridge.execOptions.first?.rule.layout == .script("own"))
        #expect(try parseExecRule("--layout own true", scripts: config.settings.scriptLayouts.keys).rule?.layout == .script("own"))
        var settings = config.settings
        settings.layout = .tiling
        try applyRuntimeSetting(path: "layout", value: "own", to: &settings)
        #expect(settings.layout == .script("own"))
    }

    @Test(arguments: [
        ("wm.layout('grid', print)", "init.lua:1: wm.layout 'grid' has the name of a built-in layout"),
        ("wm.layout('own', print) wm.layout('own', print)", "init.lua:1: wm.layout 'own' is already defined"),
        ("wm.layout('my own', print)", "init.lua:1: wm.layout: a name has letters, digits, '-' and '_', and starts with a letter, not 'my own'"),
        ("wm.layout('3cols', print)", "starts with a letter, not '3cols'"),
        ("wm.layout('own\\n', print)", "starts with a letter"),
        ("wm.layout('', print)", "starts with a letter, not ''"),
        ("wm.layout(3, print)", "init.lua:1: wm.layout expects a name, like 'columns'"),
        ("wm.layout('own', { 1 })", "init.lua:1: wm.layout expects a function as its 2nd argument"),
        ("wm.config { layout = 'own' } wm.layout('own', print)", "init.lua:1: wm.config: 'layout' must be one of \"tiling\", \"scrolling\", \"master\", \"monocle\", \"grid\", \"floating\" or a name that wm.layout has defined, not \"own\""),
        ("wm.workspace('1', { layout = 'own' })", "init.lua:1: wm.workspace: 'layout' must be one of"),
        ("wm.rule { app = 'Notes', layout = 'own' }", "init.lua:1: wm.rule: 'layout' must be one of"),
        ("wm.exec('true', { layout = 'own' })", "init.lua:1: wm.exec: 'layout' must be one of"),
        ("wm.config { menubar = { modes = { own = 'x' } } }", "init.lua:1: wm.config: unknown key 'menubar.modes.own'"),
    ])
    func aWrongNameIsAnErrorWithItsLine(script: String, expected: String) {
        #expect(loadError(script).contains(expected))
    }

    @Test func aLayoutIsDefinedOnlyWhileTheConfigLoads() throws {
        _ = try load("wm.on('tick', function() wm.layout('own', print) end)")
        host.fire(event: "tick", payload: [:])
        host.flush()
        #expect(bridge.logs.first?.contains("wm.layout can only be called while the config file loads") == true)
    }

    @Test func aNameInSettingsTomlIsDefinedByInitLua() throws {
        let config = try load("wm.layout('own', print)", settings: """
        layout = "own"

        [menubar.modes]
        own = "||"

        [[rule]]
        app = "Notes"
        layout = "own"

        [[workspace]]
        name = "2"
        layout = "own"
        """)
        #expect(config.settings.layout == .script("own"))
        #expect(config.settings.menuBar.modes == [.script("own"): "||"])
        #expect(config.rules.first?.layout == .script("own"))
        #expect(config.workspaceLayouts == ["2": .script("own")])
    }

    @Test(arguments: [
        ("layout = \"own\"\n", "settings.toml: 'layout' must be one of"),
        ("[menubar.modes]\nown = \"x\"\n", "settings.toml: unknown key 'menubar.modes.own'"),
        ("[[rule]]\napp = \"Notes\"\nlayout = \"own\"\n", "settings.toml: [[rule]] 'layout' must be one of"),
        ("[[workspace]]\nname = \"2\"\nlayout = \"own\"\n", "settings.toml: [[workspace]] 'layout' must be one of"),
    ])
    func aNameInSettingsTomlThatNothingDefinesIsAnError(settings: String, expected: String) {
        let message = loadError("wm.layout('other', print) wm.config { layout = 'grid' }", settings: settings)
        #expect(message.contains(expected))
        #expect(message.contains("own"))
    }

    // MARK: Around it

    @Test func theCheckOfAConfigDoesNotRunTheFunctions() throws {
        let marker = dir.url.appendingPathComponent("ran").path
        let url = try dir.write("init.lua", "wm.layout('own', function() io.open('\(marker)', 'w'):close() end)\nwm.config { layout = 'own' }")
        #expect(checkConfig(at: url) == .success(ConfigSummary(binds: 0)))
        #expect(!FileManager.default.fileExists(atPath: marker))
    }

    @Test func anEditOfSettingsTomlKeepsANameThatIsThereAndRefusesANewOne() throws {
        let edited = try SettingsCommands.configSet("layout = \"own\"\n", key: "gaps.inner", value: "4")
        #expect(edited == "layout = \"own\"\n\n[gaps]\ninner = 4\n")
        try writeSettings(edited, to: dir.url.appendingPathComponent("settings.toml"))
        let refused = #expect(throws: ConfigError.self) { try SettingsCommands.configSet("", key: "layout", value: "tilling") }
        #expect(refused?.message.hasSuffix("Write a name of wm.layout in settings.toml by hand") == true)
    }
}
