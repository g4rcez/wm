import Core
import Foundation
import Testing
@testable import Scripting

@Suite("Sidebar config", .serialized)
struct SidebarConfigTests {
    private let host = LuaHost(bridge: FakeBridge())
    private let dir: ConfigDir

    init() throws { dir = try ConfigDir() }

    private func load(_ script: String) throws -> LoadedConfig {
        try host.load(configURL: dir.write("init.lua", script))
    }

    @Test func sidebarReadsItsKeys() throws {
        let config = try load("wm.config { sidebar = { open = true, side = 'right', width = 300 } }")
        #expect(config.settings.sidebar.open)
        #expect(config.settings.sidebar.side == .right)
        #expect(config.settings.sidebar.width == 300)
    }

    @Test(arguments: [
        ("wm.config { sidebar = { width = 50 } }", "sidebar.width"),
        ("wm.config { sidebar = { side = 'top' } }", "sidebar.side"),
        ("wm.config { sidebar = { size = 1 } }", "unknown key 'sidebar.size'"),
    ])
    func badValuesAreErrors(script: String, expected: String) {
        let error = #expect(throws: ConfigError.self) { try load(script) }
        #expect(error?.message.contains(expected) == true)
    }

    @Test func sidebarCanBeSetUntilTheNextReload() throws {
        var settings = Settings()
        try applyRuntimeSetting(path: "sidebar.width", value: "320", to: &settings)
        #expect(settings.sidebar.width == 320)
    }
}
