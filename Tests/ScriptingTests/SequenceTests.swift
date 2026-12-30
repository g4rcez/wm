import Core
import Foundation
import Testing
@testable import Scripting

@Suite("parseChordSequence")
struct ChordSequenceTests {
    @Test func singleChordGivesOneStep() throws {
        #expect(try parseChordSequence("alt-h") == [Chord(modifiers: [.option], key: "h")])
    }

    @Test func aSequenceCanStartWithTheHyperKey() throws {
        #expect(try parseChordSequence("hyper-w>1") == [Chord(modifiers: [.hyper], key: "w"), Chord(modifiers: [], key: "1")])
    }

    @Test func twoSteps() throws {
        #expect(try parseChordSequence("ctrl-p>h") == [Chord(modifiers: [.control], key: "p"), Chord(modifiers: [], key: "h")])
    }

    @Test func spacesAroundSeparatorsAreIgnored() throws {
        #expect(try parseChordSequence("alt-space > t > n") == [
            Chord(modifiers: [.option], key: "space"), Chord(modifiers: [], key: "t"), Chord(modifiers: [], key: "n"),
        ])
    }

    @Test(arguments: [">h", "ctrl-p>", "ctrl-p>>h", "ctrl-p> >h", ">"])
    func emptyStepIsAnError(text: String) {
        let error = #expect(throws: ChordError.self) { try parseChordSequence(text) }
        #expect(error?.message.contains("invalid key sequence '\(text)': a step is empty") == true)
    }

    @Test func badKeyInsideNamesTheKey() {
        let error = #expect(throws: ChordError.self) { try parseChordSequence("ctrl-p>foo") }
        #expect(error?.message.contains("unknown key 'foo'") == true)
    }
}

@Suite("Key sequences in config", .serialized)
struct SequenceConfigTests {
    let host = LuaHost(bridge: FakeBridge())
    let dir: ConfigDir

    init() throws { dir = try ConfigDir() }

    private func load(_ script: String) throws -> LoadedConfig {
        try host.load(configURL: dir.write("init.lua", script))
    }

    @Test func commandsAreNormalByDefault() throws {
        let config = try load("wm.bind('ctrl-p>h', 'focus left')")

        #expect(config.settings.commands.mode == .normal)
        #expect(config.settings.commands.timeout == 0.8)
    }

    @Test func commandsCanBePersistentWithATimeoutInMilliseconds() throws {
        let config = try load("wm.commands = { mode = 'persistent', timeout = 500 }")

        #expect(config.settings.commands.mode == .persistent)
        #expect(config.settings.commands.timeout == 0.5)
    }

    @Test func aLayerHasItsOwnModeAndTimeout() throws {
        let config = try load("""
        wm.commands = { mode = 'normal', timeout = 500, layers = { ['hyper-w'] = { mode = 'persistent', timeout = 1200 }, ['ctrl-p'] = { mode = 'persistent' } } }
        """)
        let commands = config.settings.commands

        #expect(commands.resolved(forPrefix: "hyper-w") == .init(mode: .persistent, timeout: 1.2))
        #expect(commands.resolved(forPrefix: "ctrl-p") == .init(mode: .persistent, timeout: 0.5))
        #expect(commands.resolved(forPrefix: "alt-space") == .init(mode: .normal, timeout: 0.5))
    }

    @Test func aPersistentLayerWithTheTimeoutZeroStaysOpen() throws {
        let commands = try load("""
        wm.commands = { mode = 'persistent', timeout = 500, layers = { ['hyper-w'] = { timeout = 0 }, ['ctrl-p'] = { mode = 'normal', timeout = 0 } } }
        """).settings.commands

        #expect(commands.resolved(forPrefix: "hyper-w").staysOpen)
        #expect(!commands.resolved(forPrefix: "ctrl-p").staysOpen)
        #expect(!commands.resolved(forPrefix: "alt-space").staysOpen)
    }

    /// The layer `hyper-w` with the binds `1`, `w` and `a>b`.
    private func step(_ chord: String, after pending: [String] = ["hyper-w"], staysOpen: Bool = true) throws -> SequenceStep {
        let binds = try [["hyper-w", "1"], ["hyper-w", "w"], ["hyper-w", "a", "b"]].map { try $0.map { try parseChord($0) } }
        return SequenceStep.next(
            after: try pending.map { try parseChord($0) }, chord: try parseChord(chord), staysOpen: staysOpen,
            isBound: { binds.contains($0) }, isStart: { steps in binds.contains { $0.count > steps.count && $0.starts(with: steps) } })
    }

    @Test func aLayerThatStaysOpenEndsWithEscapeOrItsFirstChord() throws {
        #expect(try step("esc") == .end)
        #expect(try step("hyper-w") == .end)
        #expect(try step("hyper-w", after: ["hyper-w", "a"]) == .end)
        // Without hyper it is the bind of the layer.
        #expect(try step("w") == .run([parseChord("hyper-w"), parseChord("w")]))
        #expect(try step("x") == .ignore)
        #expect(try step("hyper-1") == .run([parseChord("hyper-w"), parseChord("1")]))
        #expect(try step("a") == .wait([parseChord("hyper-w"), parseChord("a")]))
    }

    @Test func anotherLayerEndsWithAnyKeyThatItDoesNotBind() throws {
        #expect(try step("x", staysOpen: false) == .end)
        #expect(try step("hyper-w", staysOpen: false) == .run([parseChord("hyper-w"), parseChord("w")]))
    }

    @Test(arguments: [
        "wm.commands = { layers = { ['hyper-w'] = { mode = 'forever' } } }",
        "wm.commands = { layers = { ['hyper-w'] = { timeout = 5 } } }",
        "wm.commands = { layers = { ['hyper-w'] = { sticky = true } } }",
        "wm.commands = { layers = { ['nope-w'] = { mode = 'persistent' } } }",
        "wm.commands = { layers = 3 }",
    ])
    func aWrongLayerIsAConfigError(script: String) {
        #expect(throws: ConfigError.self) { try load(script) }
    }

    @Test func aModeCanHaveATimeoutInMilliseconds() throws {
        let config = try load("wm.mode('vim', { h = 'focus left' }, { timeout = 800 })")

        #expect(config.modeOptions["vim"]?.timeout == 0.8)
    }

    @Test func aModeTimeoutOutOfRangeIsAConfigError() {
        #expect(throws: ConfigError.self) { try load("wm.mode('vim', {}, { timeout = 5 })") }
    }

    @Test func commandsCanComeFromWmConfigToo() throws {
        let config = try load("wm.config { commands = { mode = 'persistent' } }")

        #expect(config.settings.commands.mode == .persistent)
        #expect(config.settings.commands.timeout == 0.8)
    }

    @Test(arguments: [
        ("wm.commands = { mode = 'sticky' }", "'commands.mode' must be one of \"normal\", \"persistent\""),
        ("wm.commands = { timeout = 50 }", "'commands.timeout' must be between 100 and 10000"),
        ("wm.commands = { timeout = '800' }", "'commands.timeout' must be a number"),
        ("wm.commands = { delay = 1 }", "unknown key 'commands.delay'"),
        ("wm.commands = 'persistent'", "'commands' must be a table"),
    ])
    func badCommandsAreErrors(script: String, expected: String) {
        let error = #expect(throws: ConfigError.self) { try load(script) }
        #expect(error?.message.contains(expected) == true)
    }

    @Test func sequencesAreSeparateFromSingleChords() throws {
        let config = try load("""
        wm.bind("alt-a", "focus left")
        wm.bind("ctrl-p>h", "focus left")
        wm.bind("alt-space > t > n", "")
        wm.mode("windows", {
          ["x"] = "close",
          ["g>g"] = "focus first",
          ["g>e"] = function() end,
        })
        """)

        #expect(config.binds["main"]?.count == 1)
        #expect(config.binds["main"]?[try parseChord("alt-a")] == .command("focus left"))
        #expect(config.sequences["main"]?.count == 2)
        #expect(config.sequences["main"]?[try parseChordSequence("ctrl-p>h")] == .command("focus left"))
        #expect(config.sequences["main"]?[try parseChordSequence("alt-space>t>n")] == .command("noop"))
        #expect(config.binds["windows"]?.count == 1)
        #expect(config.sequences["windows"]?[try parseChordSequence("g>g")] == .command("focus first"))
        guard case .function? = config.sequences["windows"]?[try parseChordSequence("g>e")] else {
            Issue.record("g>e is not a function bind")
            return
        }
    }

    @Test func noSequencesGivesAnEmptyDictionary() throws {
        #expect(try load("wm.bind('alt-a', 'x')").sequences == [:])
    }

    @Test func aSequenceCanTurnTheRepeatsOff() throws {
        let config = try load("""
        wm.bind("ctrl-p>h", "focus left")
        wm.bind("ctrl-p>q", "close", { repeating = false })
        wm.bind("ctrl-p>z", "zen", { repeating = false })
        wm.bind("ctrl-p>z", "focus right")
        """)

        #expect(config.noRepeat["main"] == [try parseChordSequence("ctrl-p>q")])
    }

    @Test func rebindingTheSameSequenceReplacesIt() throws {
        let config = try load("""
        wm.bind("ctrl-p>h", "first")
        wm.bind("ctrl-p > h", "second")
        """)

        #expect(config.sequences["main"] == [try parseChordSequence("ctrl-p>h"): .command("second")])
    }

    @Test func definingAModeAgainDropsItsOldSequences() throws {
        let config = try load("""
        wm.mode("m", { ["a>b"] = "first" })
        wm.mode("m", { ["a"] = "second" })
        """)

        #expect(config.sequences["m"] == nil)
        #expect(config.binds["m"] == [try parseChord("a"): .command("second")])
    }

    @Test func sameChordsInDifferentModesDoNotConflict() throws {
        let config = try load("""
        wm.bind("ctrl-p", "x")
        wm.mode("m", { ["ctrl-p>h"] = "y" })
        """)

        #expect(config.binds["main"]?.count == 1)
        #expect(config.sequences["m"]?.count == 1)
    }

    @Test(arguments: [
        // A chord bound by itself and also the first step of a sequence, in both orders.
        ("wm.bind('ctrl-p', 'x')\nwm.bind('ctrl-p>h', 'y')",
         "mode 'main': 'ctrl-p' is bound by itself and is also the first step of the sequence 'ctrl-p>h'"),
        ("wm.bind('ctrl-p>h', 'y')\nwm.bind('ctrl-p', 'x')",
         "mode 'main': 'ctrl-p' is bound by itself and is also the first step of the sequence 'ctrl-p>h'"),
        // The same inside a mode, where the table order is not defined.
        ("wm.mode('m', { ['a'] = 'x', ['a>b'] = 'y' })",
         "mode 'm': 'a' is bound by itself and is also the first step of the sequence 'a>b'"),
        // A sequence that is the start of a longer one, in both orders.
        ("wm.bind('a>b', 'x')\nwm.bind('a>b>c', 'y')",
         "mode 'main': the sequence 'a>b' is the start of the sequence 'a>b>c'"),
        ("wm.bind('a>b>c', 'y')\nwm.bind('a>b', 'x')",
         "mode 'main': the sequence 'a>b' is the start of the sequence 'a>b>c'"),
        ("wm.mode('m', { ['a>b'] = 'x', ['a>b>c'] = 'y' })",
         "mode 'm': the sequence 'a>b' is the start of the sequence 'a>b>c'"),
        // Names are canonical, so spelling does not hide a conflict.
        ("wm.bind('control-p', 'x')\nwm.bind('ctrl + p > h', 'y')",
         "mode 'main': 'ctrl-p' is bound by itself and is also the first step of the sequence 'ctrl-p>h'"),
    ])
    func conflictsNameBothBindingsAndTheMode(script: String, expected: String) throws {
        let error = #expect(throws: ConfigError.self) { try load(script) }
        #expect(error?.message.contains(expected) == true)
        #expect(error?.message.contains("init.lua:") == true)
    }

    @Test(arguments: [
        ("wm.bind('ctrl-p>', 'x')", "mode 'main': invalid key sequence 'ctrl-p>': a step is empty"),
        ("wm.bind('>h', 'x')", "mode 'main': invalid key sequence '>h': a step is empty"),
        ("wm.mode('m', { ['a>foo'] = 'x' })", "mode 'm': invalid chord 'foo': unknown key 'foo'"),
    ])
    func badSequencesAreConfigErrors(script: String, expected: String) throws {
        let error = #expect(throws: ConfigError.self) { try load(script) }
        #expect(error?.message.contains(expected) == true)
    }
}

@Suite("prefix config", .serialized)
struct PrefixConfigTests {
    let host = LuaHost(bridge: FakeBridge())
    let dir: ConfigDir

    init() throws { dir = try ConfigDir() }

    @Test func defaultsStayWithoutAPrefixTable() throws {
        let config = try host.load(configURL: dir.write("init.lua", "wm.config { layout = 'scrolling' }"))
        #expect(config.settings.prefix == PrefixSettings())
    }

    @Test func allKeysAreRead() throws {
        let config = try host.load(configURL: dir.write("init.lua", """
        wm.config {
          prefix = {
            timeout = 2.5,
            menubar = false,
            label = {
              enabled = false,
              position = "top-right",
              offset = { x = 10, y = -20 },
            },
          },
        }
        """))
        let prefix = config.settings.prefix

        #expect(prefix.menuBar == false)
        #expect(prefix.label.enabled == false)
        #expect(prefix.label.position == .topRight)
        #expect(prefix.label.offsetX == 10)
        #expect(prefix.label.offsetY == -20)
    }

    @Test func missingKeysKeepTheirValue() throws {
        let config = try host.load(configURL: dir.write("init.lua", """
        wm.config { prefix = { label = { position = "center", offset = { x = 4 } } } }
        """))
        let prefix = config.settings.prefix

        #expect(prefix.label.position == .center)
        #expect(prefix.label.offsetX == 4)
        #expect(prefix.label.offsetY == 0)
    }

    @Test(arguments: [
        ("wm.config { prefix = { label = { position = 'middle' } } }", "'prefix.label.position' must be one of \"top-left\", \"top-center\""),
        ("wm.config { prefix = { colour = 1 } }", "wm.config: unknown key 'prefix.colour'"),
        ("wm.config { prefix = { label = { colour = '#fff' } } }", "wm.config: unknown key 'prefix.label.colour'"),
        ("wm.config { prefix = { timeout = 0 } }", "'prefix.timeout' must be at least 0.1"),
        ("wm.config { prefix = { timeout = 'soon' } }", "'prefix.timeout' must be a number"),
        ("wm.config { prefix = { menubar = 1 } }", "'prefix.menubar' must be true or false"),
        ("wm.config { prefix = { label = { enabled = 'yes' } } }", "'prefix.label.enabled' must be true or false"),
        ("wm.config { prefix = { label = { offset = { z = 1 } } } }", "unknown key 'prefix.label.offset.z'"),
        ("wm.config { prefix = { label = { offset = { x = 'a' } } } }", "'prefix.label.offset.x' must be a number"),
        ("wm.config { prefix = 3 }", "'prefix' must be a table"),
    ])
    func errorsNameTheKey(script: String, expected: String) throws {
        let error = #expect(throws: ConfigError.self) {
            try host.load(configURL: dir.write("init.lua", script))
        }
        #expect(error?.message.contains(expected) == true)
        #expect(error?.message.contains("init.lua:1:") == true)
    }
}

@Suite("wm.dispatch options", .serialized)
struct DispatchOptionTests {
    let bridge = FakeBridge()
    let host: LuaHost
    let dir: ConfigDir

    init() throws {
        host = LuaHost(bridge: bridge)
        dir = try ConfigDir()
    }

    @Test func windowIsPassedToTheBridge() throws {
        bridge.dispatchResults["close"] = (0, "done", "")
        _ = try host.load(configURL: dir.write("init.lua", """
        local a = wm.dispatch("close")
        local b = wm.dispatch("close", { window = 42 })
        local c = wm.dispatch("close", {})
        local d = wm.dispatch("close", { window = 0 })
        local e = wm.dispatch("close", { window = 7.0 })
        wm.log(a, b, c, d, e)
        """))

        #expect(bridge.dispatched == ["close", "close", "close", "close", "close"])
        #expect(bridge.dispatchedWindows == [nil, 42, nil, 0, 7])
        #expect(bridge.logs == ["done done done done done"])
    }

    @Test func failureWithAWindowStillReturnsNilAndStderr() throws {
        bridge.dispatchResults["focus"] = (1, "", "no such window")
        _ = try host.load(configURL: dir.write("init.lua", """
        local out, err = wm.dispatch("focus", { window = 9 })
        wm.log(tostring(out), err)
        """))

        #expect(bridge.dispatchedWindows == [9])
        #expect(bridge.logs == ["nil no such window"])
    }

    @Test(arguments: [
        ("wm.dispatch('x', { windw = 1 })", "wm.dispatch: unknown option 'windw'"),
        ("wm.dispatch('x', { window = -1 })", "'window' must be a whole number >= 0"),
        ("wm.dispatch('x', { window = 1.5 })", "'window' must be a whole number >= 0"),
        ("wm.dispatch('x', { window = '7' })", "'window' must be a whole number >= 0"),
        ("wm.dispatch('x', { window = 4294967296 })", "'window' must be a whole number >= 0"),
        ("wm.dispatch('x', 7)", "the options must be a table"),
        ("wm.dispatch('x', 'window')", "the options must be a table"),
    ])
    func badOptionsAreErrors(script: String, expected: String) throws {
        let error = #expect(throws: ConfigError.self) {
            try host.load(configURL: dir.write("init.lua", script))
        }
        #expect(error?.message.contains(expected) == true)
        #expect(error?.message.contains("init.lua:1:") == true)
        #expect(bridge.dispatched == [])
    }
}
