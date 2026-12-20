import Core
import Foundation
import Testing
@testable import Scripting

/// `settings.toml`: the parser, the editor that keeps the comments, and who wins when `init.lua` sets the same key.
@Suite("settings.toml")
struct SettingsFileTests {
    // MARK: Parser

    @Test func readsTopLevelKeysTablesAndLists() throws {
        let document = try parseSettings("""
        # my settings
        layout = "scrolling"
        wrap_focus = true

        [gaps]
        inner = 12
        smart = false

        [scrolling]
        presets = [0.5, 0.66, 1.0]   # the widths
        """)
        #expect(document.config["layout"] == .string("scrolling"))
        #expect(document.config["wrap_focus"] == .bool(true))
        #expect(document.config["gaps"] == .table(["inner": .number(12), "smart": .bool(false)]))
        #expect(document.config["scrolling"] == .table(["presets": .array([.number(0.5), .number(0.66), .number(1)])]))
        #expect(document.configKeys == ["gaps.inner", "gaps.smart", "layout", "scrolling.presets", "wrap_focus"])
    }

    @Test func readsNestedTables() throws {
        let document = try parseSettings("""
        [scrolling.vertical]
        side = "left"
        """)
        #expect(document.config["scrolling"] == .table(["vertical": .table(["side": .string("left")])]))
        #expect(document.configKeys == ["scrolling.vertical.side"])
    }

    @Test func readsRulesAndWorkspaces() throws {
        let document = try parseSettings("""
        [[rule]]
        app = "Slack"
        workspace = "3"

        [[rule]]
        app = "Notes"
        float = true

        [[workspace]]
        name = "3"
        monitor = "secondary"
        launch = ["Slack", "com.apple.Notes"]

        [workspace.gaps]
        inner = 2
        """)
        #expect(document.rules.count == 2)
        #expect(document.rules[0].spec == .table(["app": .string("Slack"), "workspace": .string("3")]))
        #expect(document.rules[1].spec == .table(["app": .string("Notes"), "float": .bool(true)]))
        let workspace = try #require(document.workspaces.first)
        #expect(workspace.name == "3")
        #expect(workspace.spec == .table([
            "monitor": .string("secondary"), "launch": .array([.string("Slack"), .string("com.apple.Notes")]),
            "gaps": .table(["inner": .number(2)]),
        ]))
        try document.validate()
    }

    @Test func aWorkspaceNameCanBeANumber() throws {
        let document = try parseSettings("[[workspace]]\nname = 3\nlayout = \"grid\"\n")
        #expect(document.workspaces.first?.name == "3")
    }

    @Test(arguments: [
        ("[gaps]\ninner = 1\ninner = 2\n", "line 3: the key 'inner' is set twice"),
        ("[gaps]\n[gaps]\n", "line 2: the table [gaps] is set twice"),
        ("gaps = 4\n[gaps]\n", "line 2: 'gaps' is a value, not a table"),
        ("layout = \n", "line 1: the key has no value"),
        ("presets = [1, 2\n", "line 1: the list is not closed"),
        ("gaps = { inner = 1 }\n", "line 1: inline tables are not supported"),
        ("[[other]]\n", "line 1: only [[rule]] and [[workspace]] are lists of tables"),
        ("[rule.x]\n", "line 1: [rule.x] needs a [[rule]] above it"),
        ("[[workspace]]\nlayout = \"grid\"\n", "line 1: a [[workspace]] needs a name"),
        ("[[workspace]]\nname = \"1\"\n[[workspace]]\nname = \"1\"\n", "line 3: the workspace '1' is set twice"),
        ("layout \"x\"\n", "line 1: expected `key = value`"),
    ])
    func rejectsWhatItCannotRead(text: String, message: String) {
        #expect(throws: TomlError.self) { try parseSettings(text) }
        do { _ = try parseSettings(text) } catch let error as TomlError {
            #expect(error.description.contains(message), "\(error.description)")
        } catch {}
    }

    @Test func validationReusesTheConfigChecks() throws {
        let bad = try parseSettings("[gaps]\ninner = \"wide\"\n")
        #expect(throws: ConfigError.self) { try bad.validate() }
        do { try bad.validate() } catch let error as ConfigError {
            #expect(error.message.hasPrefix("settings.toml: "), "\(error.message)")
            #expect(error.message.contains("gaps.inner"))
        }
        let unknown = try parseSettings("nonsense = 1\n")
        #expect(throws: ConfigError.self) { try unknown.validate() }
        let rule = try parseSettings("[[rule]]\nfloat = true\n")
        #expect(throws: ConfigError.self) { try rule.validate() }
    }

    @Test func aWorkspaceCanLaunchApps() throws {
        let rule = try parseWorkspaceRule(name: "2", .table(["launch": .array([.string("Slack"), .string("com.apple.Notes")])]))
        #expect(rule.launch == ["Slack", "com.apple.Notes"])
        #expect(throws: ConfigError.self) { try parseWorkspaceRule(name: "2", .table(["launch": .array([.string(" ")])])) }
    }

    // MARK: Editor

    @Test func setReplacesTheValueAndKeepsTheComments() throws {
        let text = """
        # my settings
        layout = "tiling"   # the default

        [gaps]
        # between windows
        inner = 8
        outer = 4
        """
        let changed = try SettingsEditor.set(text, path: ["gaps", "inner"], value: .scalar(.int(20)))
        #expect(changed == text.replacingOccurrences(of: "inner = 8", with: "inner = 20"))
        let top = try SettingsEditor.set(text, path: ["layout"], value: .scalar(.string("grid")))
        #expect(top.contains("layout = \"grid\"\n"))
        #expect(top.contains("# between windows"))
    }

    @Test func setAddsTheKeyToItsTable() throws {
        let text = "[gaps]\ninner = 8\n\n[border]\nwidth = 2\n"
        let changed = try SettingsEditor.set(text, path: ["gaps", "smart"], value: .scalar(.bool(true)))
        #expect(changed == "[gaps]\ninner = 8\nsmart = true\n\n[border]\nwidth = 2\n")
    }

    @Test func setCreatesTheTableWhenItIsMissing() throws {
        let changed = try SettingsEditor.set("layout = \"grid\"\n", path: ["gaps", "inner"], value: .scalar(.int(4)))
        #expect(changed == "layout = \"grid\"\n\n[gaps]\ninner = 4\n")
        let fromEmpty = try SettingsEditor.set("", path: ["gaps", "inner"], value: .scalar(.int(4)))
        #expect(fromEmpty == "[gaps]\ninner = 4\n")
        let nested = try SettingsEditor.set("", path: ["scrolling", "vertical", "side"], value: .scalar(.string("left")))
        #expect(nested == "[scrolling.vertical]\nside = \"left\"\n")
    }

    @Test func setPutsATopLevelKeyAboveTheFirstTable() throws {
        let text = "# settings of wm\n\n# the gaps\n[gaps]\ninner = 8\n"
        let changed = try SettingsEditor.set(text, path: ["wrap_focus"], value: .scalar(.bool(true)))
        #expect(changed == "# settings of wm\n\nwrap_focus = true\n\n# the gaps\n[gaps]\ninner = 8\n")
        let onlyKeys = try SettingsEditor.set("layout = \"grid\"\n", path: ["wrap_focus"], value: .scalar(.bool(true)))
        #expect(onlyKeys == "layout = \"grid\"\nwrap_focus = true\n")
        let onlyComment = try SettingsEditor.set("# settings\n", path: ["wrap_focus"], value: .scalar(.bool(true)))
        #expect(onlyComment == "# settings\nwrap_focus = true\n")
    }

    @Test func setWritesListsAndNumbers() throws {
        let changed = try SettingsEditor.set("", path: ["presets"], value: .list([.double(0.5), .double(1), .int(2)]))
        #expect(changed == "presets = [0.5, 1.0, 2]\n")
        let document = try parseSettings(changed)
        #expect(document.config["presets"] == .array([.number(0.5), .number(1), .number(2)]))
    }

    @Test func resetRemovesTheKeyAndAnEmptyTable() throws {
        let text = "layout = \"grid\"\n\n[gaps]\ninner = 8\n\n[border]\nwidth = 2\n"
        let one = try SettingsEditor.reset(text, path: ["gaps", "inner"])
        #expect(one == "layout = \"grid\"\n\n[border]\nwidth = 2\n")
        let top = try SettingsEditor.reset(text, path: ["layout"])
        #expect(top == "[gaps]\ninner = 8\n\n[border]\nwidth = 2\n")
        let last = try SettingsEditor.reset(text, path: ["border", "width"])
        #expect(last == "layout = \"grid\"\n\n[gaps]\ninner = 8\n")
        #expect(try SettingsEditor.reset(text, path: ["gaps", "outer"]) == text)
        #expect(try SettingsEditor.reset(text, path: ["nothing", "here"]) == text)
    }

    @Test func resetKeepsATableThatHasAComment() throws {
        let text = "[gaps]\n# keep me\ninner = 8\n"
        #expect(try SettingsEditor.reset(text, path: ["gaps", "inner"]) == "[gaps]\n# keep me\n")
    }

    @Test func anEditNeverWritesOverAFileThatItCannotRead() {
        let text = "layout = \n"
        #expect(throws: ConfigError.self) { try SettingsEditor.set(text, path: ["wrap_focus"], value: .scalar(.bool(true))) }
        #expect(throws: ConfigError.self) { try SettingsEditor.reset(text, path: ["layout"]) }
        #expect(throws: ConfigError.self) { try SettingsEditor.appendBlock(text, kind: "rule", entries: []) }
    }

    @Test func blocksAreAppendedChangedAndRemoved() throws {
        var text = "# rules\n[[rule]]\napp = \"Slack\"\nworkspace = \"3\"\n\n# notes\n[[rule]]\napp = \"Notes\"\nfloat = true\n"
        #expect(try SettingsEditor.blockCount(text, kind: "rule") == 2)

        text = try SettingsEditor.setBlockKey(text, kind: "rule", index: 0, key: "workspace", value: .scalar(.string("4")))
        text = try SettingsEditor.setBlockKey(text, kind: "rule", index: 1, key: "title", value: .scalar(.string("^Inbox")))
        #expect(text == "# rules\n[[rule]]\napp = \"Slack\"\nworkspace = \"4\"\n\n# notes\n[[rule]]\napp = \"Notes\"\nfloat = true\ntitle = \"^Inbox\"\n")

        text = try SettingsEditor.removeBlockKey(text, kind: "rule", index: 1, key: "float")
        #expect(text.contains("app = \"Notes\"\ntitle"))

        text = try SettingsEditor.appendBlock(text, kind: "rule", entries: [("app", .scalar(.string("Mail"))), ("float", .scalar(.bool(true)))])
        #expect(try SettingsEditor.blockCount(text, kind: "rule") == 3)
        #expect(text.hasSuffix("\n\n[[rule]]\napp = \"Mail\"\nfloat = true\n"))

        text = try SettingsEditor.removeBlock(text, kind: "rule", index: 0)
        #expect(text == "# rules\n\n# notes\n[[rule]]\napp = \"Notes\"\ntitle = \"^Inbox\"\n\n[[rule]]\napp = \"Mail\"\nfloat = true\n")
        #expect(try parseSettings(text).rules.count == 2)
    }

    @Test func aBlockTableStaysWithItsBlock() throws {
        let text = "[[workspace]]\nname = \"1\"\n\n[workspace.gaps]\ninner = 2\n\n[[workspace]]\nname = \"2\"\n"
        let changed = try SettingsEditor.setBlockKey(text, kind: "workspace", index: 0, key: "layout", value: .scalar(.string("grid")))
        #expect(changed == "[[workspace]]\nname = \"1\"\nlayout = \"grid\"\n\n[workspace.gaps]\ninner = 2\n\n[[workspace]]\nname = \"2\"\n")
        let removed = try SettingsEditor.removeBlock(text, kind: "workspace", index: 0)
        #expect(removed == "\n[[workspace]]\nname = \"2\"\n")
    }

    @Test func writeSettingsRefusesWhatDoesNotValidate() throws {
        let dir = try ConfigDir()
        let url = dir.url.appendingPathComponent("settings.toml")
        #expect(throws: ConfigError.self) { try writeSettings("[gaps]\ninner = \"wide\"\n", to: url) }
        #expect(!FileManager.default.fileExists(atPath: url.path))
        try writeSettings("[gaps]\ninner = 3\n", to: url)
        #expect(try readSettings(at: url).config["gaps"] == .table(["inner": .number(3)]))
    }

    // MARK: Loading

    private func load(_ lua: String, settings: String?) throws -> LoadedConfig {
        let dir = try ConfigDir()
        if let settings { try dir.write("settings.toml", settings) }
        return try LuaHost(bridge: FakeBridge()).load(configURL: dir.write("init.lua", lua))
    }

    @Test func aMissingFileChangesNothing() throws {
        let loaded = try load("", settings: nil)
        #expect(loaded.settings == (try load("", settings: "")).settings)
        #expect(loaded.provenance.fileKeys.isEmpty)
    }

    @Test func theFileSetsWhatInitLuaLeavesAlone() throws {
        let loaded = try load("", settings: "layout = \"grid\"\n\n[gaps]\ninner = 20\n")
        #expect(loaded.settings.layout == .grid)
        #expect(loaded.settings.gaps.inner == 20)
        #expect(loaded.provenance.fileKeys == ["layout", "gaps.inner"])
        #expect(loaded.provenance.luaKeys.isEmpty)
    }

    @Test func initLuaWinsOverTheFile() throws {
        let loaded = try load("wm.config { gaps = { inner = 5 } }", settings: "layout = \"grid\"\n\n[gaps]\ninner = 20\nsmart = true\n")
        #expect(loaded.settings.gaps.inner == 5)
        // A key that init.lua does not set still comes from the file.
        #expect(loaded.settings.layout == .grid)
        #expect(loaded.settings.gaps.smart)
        #expect(loaded.provenance.luaKeys == ["gaps.inner"])
        #expect(loaded.provenance.fileKeys == ["layout", "gaps.inner", "gaps.smart"])
    }

    @Test func rulesOfTheFileGoAfterTheRulesOfInitLuaAndBeforeTheDefaults() throws {
        let loaded = try load(
            "wm.rule { app = 'Slack', workspace = '1' }",
            settings: "[[rule]]\napp = \"Slack\"\nworkspace = \"2\"\n\n[[rule]]\napp = \"Notes\"\nfloat = true\n")
        let slack = loaded.rules.filter { $0.app == "Slack" }
        #expect(slack.map(\.workspace) == ["1", "2"])
        let first = try #require(loaded.rules.firstIndex { $0.app == "Slack" && $0.workspace == "2" })
        let notes = try #require(loaded.rules.firstIndex { $0.app == "Notes" })
        #expect(first + 1 == notes)
        #expect(loaded.provenance.fileRuleCount == 2)
        // The default floating rules come last.
        #expect(loaded.rules.count > 3)
        #expect(notes + 1 < loaded.rules.count)
    }

    @Test func aWorkspaceOfInitLuaIsNotReplacedByTheFile() throws {
        let loaded = try load(
            "wm.workspace('1', { layout = 'monocle' })",
            settings: "[[workspace]]\nname = \"1\"\nlayout = \"grid\"\n\n[[workspace]]\nname = \"2\"\nlayout = \"master\"\nlaunch = [\"Slack\"]\n")
        #expect(loaded.workspaceRules["1"]?.layout == .monocle)
        #expect(loaded.workspaceRules["2"]?.layout == .master)
        #expect(loaded.workspaceRules["2"]?.launch == ["Slack"])
        #expect(loaded.provenance.luaWorkspaces == ["1"])
        #expect(loaded.provenance.fileWorkspaces == ["2"])
    }

    @Test func aBrokenFileFailsTheLoadWithItsName() throws {
        let error = try #require(throws: ConfigError.self) { try load("", settings: "[gaps]\ninner = \"wide\"\n") }
        #expect(error.message.hasPrefix("settings.toml: "), "\(error.message)")
        let syntax = try #require(throws: ConfigError.self) { try load("", settings: "layout = \n") }
        #expect(syntax.message.hasPrefix("settings.toml line 1: "), "\(syntax.message)")
    }

    @Test func configCheckReadsTheFileToo() throws {
        let dir = try ConfigDir()
        try dir.write("settings.toml", "nonsense = 1\n")
        let result = checkConfig(at: try dir.write("init.lua", ""))
        guard case .failure(let error) = result else {
            Issue.record("wm config check accepted a broken settings.toml")
            return
        }
        #expect(error.message.contains("nonsense"))
    }
}
