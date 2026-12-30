import Core
import Foundation
import Testing
@testable import Scripting

/// The forms of the Settings window: shortcuts and text expansions.
struct SettingsEditorsTests {
    @Test(arguments: [
        Shortcut(keys: "alt-h", action: "focus left"),
        Shortcut(keys: "ctrl-p>h", remap: "left", mode: "resize", description: "Left", repeating: true, universal: true, hidden: true),
        Shortcut(keys: "alt-j", action: "overview", repeating: false),
        Shortcut(keys: "alt-k", action: "overview", release: true),
        Shortcut(keys: "alt-l", action: "overview", longPress: .on),
        Shortcut(keys: "alt-m", action: "overview", longPress: .seconds(0.8)),
    ])
    func aShortcutComesBackFromItsForm(_ shortcut: Shortcut) throws {
        #expect(try ShortcutDraft(shortcut).shortcut() == shortcut)
    }

    @Test func aFormThatIsNotCompleteSaysWhatIsMissing() {
        #expect(throws: ConfigError.self) { try ShortcutDraft(action: "overview").shortcut() }
        var draft = ShortcutDraft(action: "overview")
        draft.keys = "alt-h"
        draft.when = .longPress
        draft.seconds = "soon"
        #expect(throws: ConfigError.self) { try draft.shortcut() }
    }

    @Test(arguments: [
        "plain", "", " spaces ", "yes", "012", "a: b # c", "it's \"quoted\" \\n", "one\ntwo", "one\n\n  two\n", "\nfirst line empty", "ends\n\n",
        "tab\there\nand", "- dash", "{{date}} $|$", "é 🎉 日本", "  indented\nline", "a\n   \nb", "\u{7}bell", "[x]", "|", "a\u{2028}b",
    ])
    func everyTextComesBackFromTheYaml(_ text: String) throws {
        let value = LuaValue.table(["matches": .array([.table(["trigger": .string(";a"), "replace": .string(text), "vars": .array([.table(["name": .string(text)])])])])])
        #expect(try parseYaml(yamlLines(value).joined(separator: "\n")) == value)
    }

    @Test func aNestedValueComesBackFromTheYaml() throws {
        let value = LuaValue.table([
            "a": .array([.array([.number(1), .bool(false)]), .table([:]), .array([]), .nil]), "a key: with colon": .number(-1.5),
            "b": .table(["c": .table(["d": .string("x\ny")])]),
        ])
        #expect(try parseYaml(yamlLines(value).joined(separator: "\n")) == value)
    }

    @Test func theFormKeepsTheKeysThatItDoesNotShow() throws {
        let dir = try ConfigDir()
        try dir.write("init.lua", "")
        try dir.write("match/wm.yml", """
        global_vars:
          - {name: me, type: echo, params: {echo: Ana}}
        matches:
          - trigger: ;hi
            replace: "Hello {{me}}"
            search_terms: [greeting]
          - regex: "x(?P<n>[0-9])"
            replace: "{{n}}"
        """)
        let config = dir.url.appendingPathComponent("init.lua"), url = ExpandFile.url(for: config)
        var file = try ExpandFile.read(at: url)
        // The form cannot show a regular expression.
        #expect(ExpandDraft(file.matches[1]) == nil)
        var draft = try #require(ExpandDraft(file.matches[0]))
        draft.triggers = ";hi ;hello"
        draft.text = "Hello\n{{me}}!"
        file.matches[0] = try draft.match()
        try file.write(to: url)

        #expect(try ExpandFile.read(at: url) == file)
        let loaded = try LuaHost(bridge: FakeBridge()).load(configURL: config).expansions
        #expect(loaded[0].triggers == [";hi", ";hello"] && loaded[0].searchTerms == ["greeting"] && loaded[0].vars.map(\.name) == ["me"])
        #expect(loaded.count == 2)
    }

    @Test func aFileWithAMistakeIsNotWritten() throws {
        let dir = try ConfigDir()
        let url = dir.url.appendingPathComponent("match/wm.yml")
        try dir.write("match/wm.yml", "matches: [{trigger: ;a}]")
        #expect(throws: ConfigError.self) { try ExpandFile.read(at: url) }
        var file = ExpandFile()
        file.matches = [.table(["trigger": .string(";a")])]
        #expect(throws: ConfigError.self) { try file.write(to: url) }
        #expect(try String(contentsOf: url, encoding: .utf8) == "matches: [{trigger: ;a}]")
        #expect(throws: ConfigError.self) { try ExpandDraft().match() }
    }

    @Test func theLayersOfWmCommandsAreLockedInTheSettings() throws {
        let dir = try ConfigDir()
        try dir.write("init.lua", "wm.commands = { mode = 'persistent' }\nwm.bind('hyper-w>1', 'workspace 1')")
        try dir.write("match/a.yml", "matches: [{trigger: ;a, replace: a}, {trigger: ;b, replace: b}]")
        let config = dir.url.appendingPathComponent("init.lua")
        #expect(try LuaHost(bridge: FakeBridge()).load(configURL: config).provenance.lua["commands"] == .table(["mode": .string("persistent")]))
        #expect(try checkConfig(at: config).get().expansions == 2)
    }
}
