@testable import Core
import Foundation
import Testing
@testable import Scripting

@Suite("Text expansion config", .serialized)
struct ExpandConfigTests {
    private let host = LuaHost(bridge: FakeBridge())
    private let dir: ConfigDir

    init() throws { dir = try ConfigDir() }

    private func load(_ script: String) throws -> LoadedConfig { try host.load(configURL: dir.write("init.lua", script)) }

    private func call(_ id: Int, _ call: ExpandCall) async -> Result<ExpandContent?, ExpandError> {
        await withCheckedContinuation { continuation in host.expand(function: id, call) { continuation.resume(returning: $0) } }
    }

    // MARK: Lua

    @Test func luaMatches() throws {
        let matches = try load("""
        wm.expand(";mail", "me@example.com")
        wm.expand("teh", "the", { word = true, propagate_case = true, label = "typo" })
        wm.expand { regex = ";r\\\\[(?P<N>.*)\\\\]", replace = "{{N}}" }
        """).expansions
        #expect(matches.map(\.name) == [";mail", "teh", #";r\[(?P<N>.*)\]"#])
        #expect(matches[0].content == .text("me@example.com"))
        #expect(matches[1].leftWord && matches[1].rightWord && matches[1].propagateCase)
        #expect(matches[1].label == "typo")
    }

    @Test(arguments: [
        ("wm.expand(';a')", "needs a 'replace'"),
        ("wm.expand('', 'x')", "must not be empty"),
        ("wm.expand { replace = 'x' }", "needs a 'trigger'"),
        ("wm.expand { trigger = ';a', regex = 'b', replace = 'x' }", "not both"),
        ("wm.expand { regex = '(', replace = 'x' }", "regular expression"),
        ("wm.expand { trigger = ';a', replace = 'x', html = 'y' }", "only one of"),
        ("wm.expand(';a', 'x', { wrod = true })", "unknown key 'wrod'"),
        ("wm.expand { trigger = ';a', replace = 'x', vars = { { name = 'v', type = 'nope' } } }", "unknown type 'nope'"),
        ("wm.expand { trigger = ';a', replace = 'x', vars = { { name = 'v', type = 'shell' } } }", "'params.cmd'"),
        ("wm.config { expand = { espanso = true } }", "unknown key 'expand.espanso'"),
        ("wm.config { expand = { apps = { { enabled = false } } } }", "needs an 'app' or a 'title'"),
        ("wm.config { expand = { apps = { { app = '(' } } } }", "regular expression"),
        ("wm.config { expand = { word_separators = { '--' } } }", "one character"),
    ])
    func mistakesInLuaAreErrors(script: String, expected: String) {
        let error = #expect(throws: ConfigError.self) { try load(script) }
        #expect(error?.message.contains(expected) == true, "\(error?.message ?? "")")
    }

    @Test func aLuaFunctionGivesTheReplacement() async throws {
        let matches = try load("""
        wm.expand { regex = ";up\\\\[(?P<text>.*)\\\\]", replace = function(e) return e.vars.text:upper() .. e.trigger end }
        wm.expand(";f", function(e) return e.vars.form.a end)
        wm.expand(";n", function() end)
        wm.expand(";h", function() return { html = "<b>x</b>" } end)
        wm.expand(";bad", function() return { a = 1 } end)
        wm.expand(";boom", function() error("no") end)
        wm.expand(";7", function() return 7 end)
        """).expansions
        let ids = matches.compactMap { if case .function(let id) = $0.content { id } else { nil } }
        #expect(ids.count == 7)
        #expect(await call(ids[0], ExpandCall(trigger: ";up[a]", values: ["text": .text("a")])) == .success(.text("A;up[a]")))
        #expect(await call(ids[1], ExpandCall(trigger: ";f", values: ["form": .fields(["a": "1"])])) == .success(.text("1")))
        #expect(await call(ids[2], ExpandCall(trigger: ";n", values: [:])) == .success(nil))
        #expect(await call(ids[3], ExpandCall(trigger: ";h", values: [:])) == .success(.html("<b>x</b>")))
        #expect(await call(ids[6], ExpandCall(trigger: ";7", values: [:])) == .success(.text("7")))
        for id in ids[4...5] {
            let answer = await call(id, ExpandCall(trigger: "", values: [:]))
            #expect(throws: ExpandError.self) { try answer.get() }
        }
        _ = try load("")
        let old = await call(ids[0], ExpandCall(trigger: "", values: [:]))
        #expect(throws: ExpandError.self) { try old.get() }
    }

    @Test func optionsAreRead() throws {
        let settings = try load("""
        wm.config { expand = { backend = "clipboard", restore_clipboard_delay = 500, word_separators = { " " }, apps = {
          { app = "Terminal", backend = "inject" }, { title = "Vault", enabled = false },
        } } }
        """).settings.expand
        #expect(settings.options.backend == .clipboard && settings.options.enabled)
        #expect(settings.options.restoreClipboardDelay == 0.5)
        #expect(settings.options.wordSeparators == [" "])
        #expect(settings.apps == [ExpandAppRule(app: "Terminal", backend: .inject), ExpandAppRule(title: "Vault", enabled: false)])
    }

    @Test func theTypeStubsDescribeEveryKey() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { root.deleteLastPathComponent() }
        let stubs = try String(contentsOf: root.appendingPathComponent("types/wm.lua"), encoding: .utf8)
        for key in expandMatchKeys + expandConfigKeys + expandAppKeys {
            #expect(stubs.contains("---@field \(key)? "), "types/wm.lua does not describe the key '\(key)'")
        }
    }
}

struct ExpandReportTests {
    private let matches: [ExpandMatch] = {
        var labelled = ExpandMatch(triggers: [";a", ";b"], content: .text("one\ntwo"))
        labelled.label = "Label"
        return [labelled, ExpandMatch(regex: "x+", content: .function(1))]
    }()

    @Test func theTableShowsOneLineForEachMatch() {
        #expect(renderExpandList(matches).split(separator: "\n").map { $0.split(separator: " ").joined(separator: " ") } == [
            "TRIGGER LABEL REPLACE", ";a, ;b Label one", "x+ function",
        ])
    }

    /// The Raycast extension of the author reads these keys.
    @Test func theJSONHasEveryKey() {
        #expect(expandListValue(matches) == .array([
            .table(["triggers": .array([.string(";a"), .string(";b")]), "regex": .nil, "label": .string("Label"), "replace": .string("one\ntwo")]),
            .table(["triggers": .array([]), "regex": .string("x+"), "label": .nil, "replace": .nil]),
        ]))
    }
}
