import Foundation
import Testing
@testable import Scripting

/// What `wm config`, `wm rules` and `wm workspaces` do to the text of settings.toml.
@Suite("settings commands")
struct SettingsCommandsTests {
    // MARK: Values

    @Test func aValueIsTypedFromItsText() throws {
        #expect(try settingsValue(fromText: "true") == .scalar(.bool(true)))
        #expect(try settingsValue(fromText: "12") == .scalar(.int(12)))
        #expect(try settingsValue(fromText: "0.5") == .scalar(.double(0.5)))
        #expect(try settingsValue(fromText: "grid") == .scalar(.string("grid")))
        #expect(try settingsValue(fromText: "#89b4fa") == .scalar(.string("#89b4fa")))
        #expect(try settingsValue(fromText: "0.3,0.5") == .list([.double(0.3), .double(0.5)]))
        #expect(try settingsValue(fromText: "[\"kitty\", \"Ghostty\"]") == .list([.string("kitty"), .string("Ghostty")]))
        #expect(throws: ConfigError.self) { try settingsValue(fromText: "[1, 2") }
    }

    @Test func aKeyIsADottedPath() throws {
        #expect(try settingsKeyPath("gaps.inner") == ["gaps", "inner"])
        #expect(throws: ConfigError.self) { try settingsKeyPath("gaps..inner") }
        #expect(throws: ConfigError.self) { try settingsKeyPath("gaps inner") }
        #expect(throws: ConfigError.self) { try settingsKeyPath("rule.app") }
    }

    // MARK: config

    @Test func configSetChecksTheValueLikeTheConfigFile() throws {
        let text = try SettingsCommands.configSet(settingsFileHeader, key: "gaps.inner", value: "12")
        #expect(text == settingsFileHeader + "\n[gaps]\ninner = 12\n")
        #expect(throws: ConfigError.self) { try SettingsCommands.configSet(text, key: "gaps.inner", value: "wide") }
        #expect(throws: ConfigError.self) { try SettingsCommands.configSet(text, key: "gaps.nothing", value: "1") }
        #expect(throws: ConfigError.self) { try SettingsCommands.configSet(text, key: "nothing", value: "1") }
        // A table cannot become a value.
        #expect(throws: ConfigError.self) { try SettingsCommands.configSet(text, key: "gaps", value: "4") }
    }

    @Test func configSetWritesListsOfNumbersAndStrings() throws {
        var text = try SettingsCommands.configSet("", key: "scrolling.presets", value: "0.5,1")
        #expect(text == "[scrolling]\npresets = [0.5, 1]\n")
        text = try SettingsCommands.configSet(text, key: "swallow.terminals", value: "[\"kitty\", \"Ghostty\"]")
        #expect(text.contains("terminals = [\"kitty\", \"Ghostty\"]"))
    }

    @Test func configResetRemovesAKeyOrATable() throws {
        let text = "layout = \"grid\"\n\n[gaps]\ninner = 8\nsmart = true\n\n[border]\nwidth = 2\n"
        let one = try SettingsCommands.configReset(text, key: "gaps.smart")
        #expect(one.removed == ["gaps.smart"])
        #expect(one.text == "layout = \"grid\"\n\n[gaps]\ninner = 8\n\n[border]\nwidth = 2\n")
        let table = try SettingsCommands.configReset(text, key: "gaps")
        #expect(table.removed == ["gaps.inner", "gaps.smart"])
        #expect(table.text == "layout = \"grid\"\n\n[border]\nwidth = 2\n")
        let none = try SettingsCommands.configReset(text, key: "dim.amount")
        #expect(none.removed.isEmpty)
        #expect(none.text == text)
    }

    @Test func removingATopLevelKeyDoesNotLeaveADoubleBlankLine() throws {
        let text = "# header\n\nlayout = \"grid\"\n\n[gaps]\ninner = 8\n"
        #expect(try SettingsCommands.configReset(text, key: "layout").text == "# header\n\n[gaps]\ninner = 8\n")
    }

    @Test func entriesShowWhereEachSettingComesFrom() {
        var provenance = ConfigProvenance()
        provenance.file = ["layout": .string("grid"), "gaps": .table(["inner": .number(20), "smart": .bool(true)])]
        provenance.lua = ["gaps": .table(["inner": .number(5)])]
        let entries = SettingsCommands.entries(provenance)
        #expect(entries.map(\.key) == ["gaps.inner", "gaps.smart", "layout"])
        #expect(entries.map(\.source) == ["init.lua", "settings.toml", "settings.toml"])
        #expect(entries[0].value == .number(5))
    }

    @Test func luaConfigCallsAreMergedInTheProvenance() throws {
        let dir = try ConfigDir()
        let loaded = try LuaHost(bridge: FakeBridge()).load(configURL: dir.write("init.lua", """
        wm.config { gaps = { inner = 5 } }
        wm.config { gaps = { smart = true }, layout = "master" }
        """))
        #expect(loaded.provenance.lua == ["gaps": .table(["inner": .number(5), "smart": .bool(true)]), "layout": .string("master")])
        #expect(loaded.provenance.luaKeys == ["gaps.inner", "gaps.smart", "layout"])
    }

    // MARK: rules

    @Test func ruleOptionsBecomeTheKeysOfARule() throws {
        let entries = try SettingsCommands.ruleEntries(["--app", "Slack", "--workspace=3", "--title", "^Inbox", "--float", "--size", "0.5,0.6"])
        #expect(entries.map(\.key) == ["app", "title", "float", "workspace", "size"])
        #expect(entries[3].value == .scalar(.string("3")))
        #expect(entries[4].value == .list([.double(0.5), .double(0.6)]))
        #expect(try SettingsCommands.ruleEntries(["--app", "Notes", "--tile"]).last?.value == .scalar(.bool(false)))
    }

    @Test(arguments: [
        ["--workspace", "3"],
        ["--app", "Slack"],
        ["--app", "Slack", "--nothing"],
        ["--app", "Slack", "--workspace"],
        ["--app", "Slack", "--size", "0.5"],
        ["Slack"],
    ])
    func aRuleNeedsAMatchAndAnAction(words: [String]) {
        #expect(throws: ConfigError.self) { try SettingsCommands.ruleEntries(words) }
    }

    @Test func addingARuleWithTheSameMatchChangesItInPlace() throws {
        var text = ""
        var result = try SettingsCommands.addRule(text, entries: SettingsCommands.ruleEntries(["--app", "Slack", "--workspace", "3"]))
        #expect((result.number, result.updated) == (1, false))
        text = result.text
        result = try SettingsCommands.addRule(text, entries: SettingsCommands.ruleEntries(["--app", "Notes", "--float"]))
        #expect((result.number, result.updated) == (2, false))
        text = result.text
        result = try SettingsCommands.addRule(text, entries: SettingsCommands.ruleEntries(["--app", "Slack", "--workspace", "4"]))
        #expect((result.number, result.updated) == (1, true))
        #expect(try parseSettings(result.text).rules.map(\.spec) == [
            .table(["app": .string("Slack"), "workspace": .string("4")]), .table(["app": .string("Notes"), "float": .bool(true)]),
        ])
        // A title makes it another rule.
        result = try SettingsCommands.addRule(result.text, entries: SettingsCommands.ruleEntries(["--app", "Slack", "--title", "x", "--float"]))
        #expect((result.number, result.updated) == (3, false))
    }

    @Test func aRuleThatDoesNotLoadIsNotSaved() {
        #expect(throws: ConfigError.self) {
            try SettingsCommands.addRule("", entries: SettingsCommands.ruleEntries(["--title", "(", "--float"]))
        }
        #expect(throws: ConfigError.self) {
            try SettingsCommands.addRule("", entries: SettingsCommands.ruleEntries(["--app", "A", "--layout", "nothing"]))
        }
    }

    @Test func removingRulesByNumberAndByApp() throws {
        var text = ""
        for words in [["--app", "Slack", "--workspace", "3"], ["--app", "Notes", "--float"], ["--app", "slack", "--title", "x", "--float"]] {
            text = try SettingsCommands.addRule(text, entries: SettingsCommands.ruleEntries(words)).text
        }
        let byApp = try SettingsCommands.removeRules(text, app: "Slack")
        #expect(byApp.removed == 2)
        #expect(try parseSettings(byApp.text).rules.count == 1)
        let byNumber = try SettingsCommands.removeRule(text, number: 2)
        #expect(try parseSettings(byNumber).rules.count == 2)
        #expect(throws: ConfigError.self) { try SettingsCommands.removeRule(text, number: 4) }
        #expect(throws: ConfigError.self) { try SettingsCommands.removeRule("", number: 1) }
    }

    @Test func aRuleIsDescribedInTwoTexts() throws {
        let rule = try #require(try parseSettings("[[rule]]\napp = \"Slack\"\ntitle = \"^Inbox\"\nworkspace = \"3\"\nfloat = true\n").rules.first)
        let text = SettingsCommands.describe(rule: rule.spec)
        #expect(text.match == "app=Slack title=^Inbox")
        #expect(text.actions == "float=true workspace=3")
    }

    // MARK: workspaces

    @Test func aWorkspaceIsAddedChangedAndCleared() throws {
        var text = try SettingsCommands.setWorkspace("", name: "3", key: "monitor", value: .scalar(.string("secondary")))
        #expect(text == "[[workspace]]\nname = \"3\"\nmonitor = \"secondary\"\n")
        text = try SettingsCommands.setWorkspace(text, name: "3", key: "launch", value: .list([.string("Slack")]))
        text = try SettingsCommands.setWorkspace(text, name: "3", key: "monitor", value: .scalar(.int(2)))
        #expect(text == "[[workspace]]\nname = \"3\"\nmonitor = 2\nlaunch = [\"Slack\"]\n")
        text = try SettingsCommands.setWorkspace(text, name: "4", key: "layout", value: .scalar(.string("grid")))
        #expect(try parseSettings(text).workspaces.map(\.name) == ["3", "4"])

        let cleared = try SettingsCommands.clearWorkspace(text, name: "3")
        #expect(cleared.found)
        #expect(try parseSettings(cleared.text).workspaces.map(\.name) == ["4"])
        #expect(try SettingsCommands.clearWorkspace(text, name: "9").found == false)
    }

    @Test func aWorkspaceWithNothingButItsNameGoesAway() throws {
        var text = try SettingsCommands.setWorkspace("", name: "2", key: "launch", value: .list([.string("Slack")]))
        text = try SettingsCommands.setWorkspace(text, name: "2", key: "launch", value: nil)
        #expect(try parseSettings(text).workspaces.isEmpty)
        // A key that is not there, on a workspace that is not there, changes nothing.
        #expect(try SettingsCommands.setWorkspace("", name: "2", key: "launch", value: nil) == "")
    }

    @Test func aMonitorThatDoesNotLoadIsNotSaved() {
        #expect(throws: ConfigError.self) {
            try SettingsCommands.setWorkspace("", name: "2", key: "layout", value: .scalar(.string("nothing")))
        }
    }

    // MARK: Settings window

    @Test func anAppDroppedOnACardIsOnThatCardOnly() throws {
        var text = try SettingsCommands.routeApp("", bundleID: "com.tinyspeck.slackmacgap", workspace: "3")
        #expect(try parseSettings(text).rules.map(\.spec) == [.table(["app": .string("com.tinyspeck.slackmacgap"), "workspace": .string("3")])])
        text = try SettingsCommands.routeApp(text, bundleID: "com.tinyspeck.slackmacgap", workspace: nil)
        #expect(try parseSettings(text).rules.map(\.spec) == [.table(["app": .string("com.tinyspeck.slackmacgap"), "float": .bool(true)])])
        text = try SettingsCommands.routeApp(text, bundleID: "com.tinyspeck.slackmacgap", workspace: "5")
        #expect(try parseSettings(text).rules.map(\.spec) == [.table(["app": .string("com.tinyspeck.slackmacgap"), "workspace": .string("5")])])
    }

    @Test func aDropLeavesTheRulesWithATitleAlone() throws {
        var text = try SettingsCommands.addRule("", entries: SettingsCommands.ruleEntries(["--app", "Slack", "--title", "^Huddle", "--float"])).text
        text = try SettingsCommands.routeApp(text, bundleID: "Slack", workspace: "2")
        let rules = try parseSettings(text).rules.map(\.spec)
        #expect(rules.count == 2)
        #expect(rules.contains(.table(["app": .string("Slack"), "title": .string("^Huddle"), "float": .bool(true)])))
        #expect(rules.contains(.table(["app": .string("Slack"), "workspace": .string("2")])))
    }

    @Test func aDropOnAFileThatHasAnErrorChangesNothing() {
        #expect(throws: ConfigError.self) { try SettingsCommands.routeApp("layout = \n", bundleID: "Slack", workspace: "2") }
    }
}
