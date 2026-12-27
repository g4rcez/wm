import Core
import Foundation
import Testing
@testable import Scripting

@Suite("Passthrough, palette and theme config", .serialized)
struct NewConfigKeysTests {
    private let host = LuaHost(bridge: FakeBridge())
    private let dir: ConfigDir

    init() throws { dir = try ConfigDir() }

    private func load(_ config: String) throws -> Settings {
        try host.load(configURL: dir.write("init.lua", "wm.config { \(config) }")).settings
    }

    @Test func passthroughFindsTheAppByIdOrName() throws {
        let settings = try load("passthrough = { apps = { 'com.utmapp.UTM', 'Windows App' }, keep = { 'shift+cmd-H' } }").passthrough
        #expect(settings.includes(bundleID: "com.utmapp.utm", name: "UTM"))
        #expect(settings.includes(bundleID: "com.microsoft.rdc.macos", name: "windows app"))
        #expect(!settings.includes(bundleID: "com.apple.Safari", name: "Safari"))
        #expect(settings.keep == ["shift-cmd-h"])
    }

    @Test func theThemeFilesAreRead() throws {
        let files = try load("""
        theme = { apps = { 'tmux', 'neovim' }, templates = { { input = '/a/in', output = '/a/out', run = 'true' } } }
        """).themeFiles
        #expect(files.apps == [.tmux, .neovim])
        #expect(files.templates == [ThemeTemplate(input: "/a/in", output: "/a/out", run: "true")])
    }

    @Test func theClipboardHistoryIsOffUntilTheConfigTurnsItOn() throws {
        #expect(try !load("layout = 'tiling'").palette.clipboardHistory)
        #expect(try load("palette = { clipboard_history = true }").palette.clipboardHistory)
    }

    @Test(arguments: [
        ("passthrough = { keep = { 'alt-' } }", "passthrough.keep"),
        ("theme = { apps = { 'emacs' } }", "not \"emacs\""),
        ("theme = { templates = { { input = 'in', output = '/out' } } }", "theme.templates[1].input"),
        ("theme = { templates = { { input = '/same', output = '/same' } } }", "theme.templates[1]"),
        ("palette = { clipboard_history = 'yes' }", "palette.clipboard_history"),
    ])
    func badValuesAreErrors(config: String, expected: String) {
        let error = #expect(throws: ConfigError.self) { try load(config) }
        #expect(error?.message.contains(expected) == true, "\(error?.message ?? "")")
    }
}
