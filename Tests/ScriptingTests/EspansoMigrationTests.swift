@testable import Core
import Foundation
import Testing
@testable import Scripting

@Suite("wm migrate espanso", .serialized)
struct EspansoMigrationTests {
    private let dir: ConfigDir
    private var config: URL { dir.url.appendingPathComponent("wm/init.lua") }
    private var folder: URL { dir.url.appendingPathComponent("espanso") }
    private var expandLua: URL { dir.url.appendingPathComponent("wm/expand.lua") }

    init() throws {
        dir = try ConfigDir()
        try write("wm/init.lua", "wm.config { wrap_focus = true }\n")
    }

    @discardableResult
    private func write(_ name: String, _ text: String) throws -> URL {
        let file = dir.url.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    private func plan(_ files: [String: String]) throws -> EspansoMigration {
        for (name, text) in files { try write("espanso/" + name, text) }
        return try planEspansoMigration(from: folder, config: config)
    }

    /// Migrates, loads the config with the real loader and gives what it has.
    private func migrate(_ files: [String: String]) throws -> LoadedConfig {
        try plan(files).apply(config: config, force: false)
        return try LuaHost(bridge: FakeBridge()).load(configURL: config)
    }

    /// Everything that a match can have must be the same after YAML -> Lua -> wm.
    @Test func luaHasTheSameMatchesAsTheYaml() throws {
        let files = ["match/base.yml": #"""
        matches:
            - replace: "{{pass}} \"q\" \\ \t é 🙌🏾\r\n\x011"
              regex: ;pass\[(?P<N>.*)\]
              vars:
                  - {name: clipboard, type: clipboard}
                  - {name: pass, type: shell, params: {cmd: 'x "$1"', shell: bash, trim: false}}
              label: Password
            - {trigger: ;a, replace: "one\ntwo", label: "it's"}
            - {triggers: [";b", ";c"], replace: b, word: true, propagate_case: true, uppercase_style: capitalize_words, search_terms: [x, y]}
            - {trigger: ;l, replace: l, left_word: true, force_mode: keys}
            - {trigger: ;r, replace: r, right_word: true, force_clipboard: true}
            - {trigger: ;h, html: "<b>x</b>"}
            - {trigger: ;m, markdown: "**x**"}
            - {trigger: ;i, image_path: /tmp/a.png}
            - {prefix: ;s, body: ["a $1", "$0"], description: S}
            - trigger: ;ask
              form: "Hi [[name]] [[size]] [[text]]"
              form_fields:
                  size: {type: choice, values: [S, M], default: M}
                  text: {multiline: true}
            - trigger: ;v
              replace: "{{d}}{{r}}{{c}}{{e}}{{m}}{{s}}"
              vars:
                  - {name: d, type: date, params: {format: "%d", offset: -86400, locale: pt-BR, tz: UTC}}
                  - {name: r, type: random, params: {choices: [04538-133, b]}}
                  - {name: c, type: choice, params: {values: [a, {id: 1, label: One}]}}
                  - {name: e, type: echo, params: {echo: "{{d}}"}, inject_vars: false, depends_on: [r]}
                  - {name: m, type: match, params: {trigger: ;a}}
                  - {name: s, type: script, params: {args: [python3, -c, "print(1)"]}}
        """#]
        let loaded = try migrate(files)
        let wanted = try readEspanso(folder: folder)
        #expect(wanted.problems.isEmpty)
        #expect(loaded.expansions.count == 11)
        #expect(loaded.expansions == wanted.files.flatMap(\.matches))
        #expect(loaded.settings.wrapFocus)
    }

    @Test func aSimpleMatchIsOneLine() throws {
        let plan = try plan(["match/base.yml": "matches: [{trigger: ;git, replace: https://github.com, label: GitHub}]"])
        #expect(plan.files[0].text.contains(#"wm.expand(";git", "https://github.com", { label = "GitHub" })"#))
        #expect(plan.initLine == #"if wm.expand then require("expand") end"#)
    }

    @Test func commandsGetTheNamesOfWm() throws {
        let loaded = try migrate([
            "match/base.yml": #"""
            matches:
              - trigger: ;a
                replace: "{{x}}{{y}}"
                vars:
                  - {name: x, type: shell, params: {cmd: 'a "$ESPANSO_CLIPBOARD" ${ESPANSO_N}'}}
                  - {name: y, type: script, params: {args: [scripts/a.py, "%HOME%/b"]}}
            """#, "scripts/a.py": "",
        ])
        #expect(loaded.expansions[0].vars[0].kind == .shell(command: #"a "$WM_VAR_CLIPBOARD" ${WM_VAR_N}"#, shell: nil, trim: true))
        #expect(loaded.expansions[0].vars[1].kind == .script(arguments: [folder.resolvingSymlinksInPath().path + "/scripts/a.py", "~/b"], trim: true))
        #expect(try planEspansoMigration(from: folder, config: config).problems.count == 1)
    }

    /// The config folder can be in a public repository, so the text of a file that is kept apart must not go there.
    @Test func aFileOutsideTheFolderStaysOutside() throws {
        let outside = try write("private/shortcuts.yml", "matches: [{trigger: ;cpf, replace: '000-secret'}]")
        let loaded = try migrate(["match/base.yml": "imports: ['\(outside.path)', missing.yml]\nmatches: [{trigger: ;a, replace: a}]"])
        #expect(Set(loaded.expansions.map(\.name)) == [";a", ";cpf"])
        #expect(try !String(contentsOf: expandLua, encoding: .utf8).contains("secret"))
        let own = dir.url.appendingPathComponent("private/shortcuts.lua")
        #expect(try String(contentsOf: own, encoding: .utf8).contains("000-secret"))
        // Another Mac does not have it.
        try FileManager.default.removeItem(at: own)
        #expect(try LuaHost(bridge: FakeBridge()).load(configURL: config).expansions.map(\.name) == [";a"])
    }

    @Test func globalVariablesPackagesAndPrivateFiles() throws {
        let loaded = try migrate([
            "match/base.yml": "imports: [_p.yml]\nglobal_vars: [{name: me, type: echo, params: {echo: Ann}}]\nmatches: [{trigger: ;me, replace: 'I am {{me}}'}, {trigger: ;x, replace: x}]",
            "match/_p.yml": "matches: [{trigger: ;p, replace: p}]", "match/_unused.yml": "matches: [{trigger: ;u, replace: u}]",
            "match/packages/emoji/package.yml": "matches: [{trigger: ':)', replace: 🙂}]", "match/notes.txt": "x",
        ])
        #expect(Set(loaded.expansions.map(\.name)) == [";me", ";x", ";p", ":)"])
        #expect(loaded.expansions.first { $0.name == ";me" }?.vars == [ExpandVar(name: "me", kind: .echo("Ann"))])
        #expect(loaded.expansions.first { $0.name == ";x" }?.vars == [])
    }

    /// One wrong match does not take the others away.
    @Test func aMistakeSkipsOnlyThatPart() throws {
        let plan = try plan([
            "match/a.yml": "matches:\n  - {trigger: ;a, replace: a, colour: red}\n  - {trigger: ;b}\n  - {trigger: ;c, replace: c}", "match/b.yml": "matches: [",
        ])
        #expect(plan.files[0].matches == 2)
        #expect(plan.problems.count == 3)
        #expect(plan.problems.contains("match/a.yml: unknown key 'colour'"))
        #expect(plan.problems.contains { $0.hasPrefix("match/a.yml ';b': needs a 'replace'") })
        #expect(plan.problems.contains { $0.hasPrefix("match/b.yml: line 1") })
    }

    @Test func optionsAndAppsAreKept() throws {
        let files = [
            "config/default.yml": "toggle_key: ALT\nsearch_shortcut: off\nbackend: Clipboard\nrestore_clipboard_delay: 500\nword_separators: [' ', '\"']",
            "config/terminal.yml": "filter_class: ^com\\.apple\\.Terminal$\nbackend: Inject", "config/vault.yml": "filter_title: Vault\nenable: false",
            "config/web.yml": "filter_exec: Web\nexcludes: ['../match/base.yml']", "config/windows.yml": "filter_os: windows\nfilter_title: x\nenable: false",
            "match/base.yml": "matches: [{trigger: ;a, replace: a}]",
        ]
        let problems = try plan(files).problems
        let settings = try migrate(files).settings.expand
        #expect(settings.options.backend == .clipboard && settings.options.restoreClipboardDelay == 0.5 && settings.options.wordSeparators == [" ", "\""])
        #expect(settings.apps == [ExpandAppRule(app: #"^com\.apple\.Terminal$"#, backend: .inject), ExpandAppRule(title: "Vault", enabled: false)])
        #expect(problems == [
            "config/default.yml: 'toggle_key' is not used: bind `expand toggle` to a key",
            "config/web.yml: its own list of match files is not kept: in wm every match works in every app",
        ])
    }

    @Test func aSecondRunNeedsForceAndAddsTheLineOnce() throws {
        let files = ["match/base.yml": "matches: [{trigger: ;a, replace: a}]"]
        _ = try migrate(files)
        let again = try plan(["match/base.yml": "matches: [{trigger: ;a, replace: b}]"])
        #expect(again.initLine == nil)
        #expect(throws: ConfigError.self) { try again.apply(config: config, force: false) }
        #expect(try String(contentsOf: expandLua, encoding: .utf8).contains(#""a")"#))
        try again.apply(config: config, force: true)
        #expect(try String(contentsOf: expandLua, encoding: .utf8).contains(#""b")"#))
        #expect(try String(contentsOf: config, encoding: .utf8).components(separatedBy: "require(\"expand\")").count == 2)
    }

    /// `return` at the end of init.lua: the line after it is an error, so nothing may change.
    @Test func whenTheConfigDoesNotLoadEveryFileIsAsItWas() throws {
        let text = "do end\nreturn {}\n"
        try write("wm/init.lua", text)
        let plan = try plan(["match/base.yml": "matches: [{trigger: ;a, replace: a}]"])
        #expect(throws: ConfigError.self) { try plan.apply(config: config, force: false) }
        #expect(try String(contentsOf: config, encoding: .utf8) == text)
        #expect(!FileManager.default.fileExists(atPath: expandLua.path))
    }

    @Test func aLinkToTheConfigStaysALink() throws {
        let real = try write("dotfiles/init.lua", "wm.config {}\n")
        try FileManager.default.removeItem(at: config)
        try FileManager.default.createSymbolicLink(at: config, withDestinationURL: real)
        _ = try migrate(["match/base.yml": "matches: [{trigger: ;a, replace: a}]"])
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: config.path) == real.path)
        #expect(try String(contentsOf: real, encoding: .utf8).contains("require(\"expand\")"))
    }

    @Test func aFolderThatIsNotEspansoIsAnError() {
        #expect(throws: ConfigError.self) { try planEspansoMigration(from: dir.url, config: config) }
    }
}
