import Core
import Foundation
import Testing
@testable import Scripting

@Suite("Text expansion in YAML", .serialized)
struct ExpandYamlTests {
    private let dir: ConfigDir

    init() throws { dir = try ConfigDir() }

    private func load(_ files: [String: String], lua: String = "") throws -> LoadedConfig {
        for (name, text) in files {
            try FileManager.default.createDirectory(at: dir.url.appendingPathComponent(name).deletingLastPathComponent(), withIntermediateDirectories: true)
            try dir.write(name, text)
        }
        return try LuaHost(bridge: FakeBridge()).load(configURL: dir.write("init.lua", lua))
    }

    @Test func theMatchFolderLoadsAfterTheMatchesOfLua() throws {
        let matches = try load([
            "match/base.yml": """
            imports: [_private.yml]
            global_vars:
              - {name: me, type: echo, params: {echo: Ann}}
            matches:
              - trigger: ;me
                replace: "I am {{me}}"
              - {triggers: [teh, hte], replace: the, word: true}
            """,
            "match/_private.yml": "matches: [{trigger: ;p, replace: p}]",
            "match/_unused.yml": "matches: [{trigger: ;u, replace: u}]",
            "match/packages/emoji/package.yaml": "matches: [{trigger: ':)', replace: 🙂}]",
        ], lua: "wm.expand(';lua', 'x')").expansions
        #expect(matches.first?.name == ";lua")
        #expect(Set(matches.map(\.name)) == [";lua", ";me", "teh", ";p", ":)"])
        let me = try #require(matches.first { $0.name == ";me" })
        #expect(me.content == .text("I am {{me}}") && me.vars == [ExpandVar(name: "me", kind: .echo("Ann"))])
        let teh = try #require(matches.first { $0.name == "teh" })
        #expect(teh.triggers == ["teh", "hte"] && teh.leftWord && teh.rightWord)
    }

    @Test func theNamesOfFoldersBecomePaths() throws {
        let matches = try load([
            "match/a.yml": """
            matches:
              - trigger: ;a
                replace: "{{s}}{{p}}"
                vars:
                  - {name: s, type: shell, params: {cmd: "cat '%CONFIG%/a' '%HOME%/b'"}}
                  - {name: p, type: script, params: {args: [python3, scripts/a.py, "%PACKAGES%/b.py"]}}
              - {trigger: ;i, image_path: "%CONFIG%/a.png"}
            """, "scripts/a.py": "",
        ]).expansions
        let root = dir.url.resolvingSymlinksInPath().path, home = FileManager.default.homeDirectoryForCurrentUser.path
        #expect(matches[0].vars[0].kind == .shell(command: "cat '\(root)/a' '\(home)/b'", shell: nil, trim: true))
        #expect(matches[0].vars[1].kind == .script(arguments: ["python3", "\(root)/scripts/a.py", "\(root)/match/packages/b.py"], trim: true))
        #expect(matches[1].content == .image("\(root)/a.png"))
    }

    @Test func theSnippetsOfVSCodeWorkInYamlAndInLua() throws {
        let yaml = #"""
        matches:
          - prefix: [";log", ";l"]
            body:
              - "console.log($1);"
              - "$0"
            description: Log to the console
        """#
        let matches = try load(["match/a.yml": yaml], lua: """
        wm.expand { prefix = ";log", body = { "console.log($1);", "$0" }, description = "Log to the console" }
        """).expansions
        #expect(matches.map(\.triggers) == [[";log"], [";log", ";l"]])
        for match in matches {
            #expect(match.content == .text("console.log($1);\n$0") && match.syntax == .vscode && match.label == "Log to the console")
        }
    }

    @Test func theFilesOutsideTheConfigFolderAreKnownSoThatTheirChangesLoad() throws {
        let other = try ConfigDir()
        let mine = other.url.appendingPathComponent("mine.yml"), linked = other.url.appendingPathComponent("linked")
        try other.write("mine.yml", "matches: [")
        try FileManager.default.createDirectory(at: linked, withIntermediateDirectories: true)
        try other.write("linked/b.yml", "matches: [{trigger: ;b, replace: b}]")
        let match = dir.url.appendingPathComponent("match")
        try FileManager.default.createDirectory(at: match, withIntermediateDirectories: true)
        try dir.write("match/a.yml", "imports: ['\(mine.path)']")
        try FileManager.default.createSymbolicLink(at: match.appendingPathComponent("linked"), withDestinationURL: linked)

        let real = { (url: URL) in url.resolvingSymlinksInPath().path }
        #expect(outsideMatchPaths(nextTo: dir.url.appendingPathComponent("init.lua"))
            == [real(mine), real(linked), real(linked.appendingPathComponent("b.yml"))])
    }

    @Test func aMatchFolderThatIsALinkLoads() throws {
        let other = try ConfigDir()
        try other.write("base.yml", "matches: [{trigger: ;b, replace: b}]")
        try FileManager.default.createSymbolicLink(at: dir.url.appendingPathComponent("match"), withDestinationURL: other.url)
        #expect(try load([:]).expansions.map(\.name) == [";b"])
    }

    @Test(arguments: [
        ("matches: [", "match/a.yml: line 1"),
        ("matches: [{trigger: ;b}]", "match/a.yml ';b': needs a 'replace'"),
        ("matches: [{trigger: ;b, replace: b, wrod: true}]", "match/a.yml: unknown key 'wrod'"),
        ("matches: {trigger: ;b}", "match/a.yml: 'matches' must be a list"),
        ("imports: [no.yml]", "match/a.yml: there is no file no.yml to import"),
    ])
    func aMistakeStopsTheLoadAndNamesTheFile(yaml: String, expected: String) {
        let error = #expect(throws: ConfigError.self) { try load(["match/a.yml": yaml]) }
        #expect(error?.message.contains(expected) == true, "\(error?.message ?? "")")
    }
}
