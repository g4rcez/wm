import Core
import Foundation
import Testing
@testable import Scripting

/// `hud` and `pause_on_builtin_display` in a real config.
@Suite("hud config")
struct HudConfigTests {
    private func load(_ lua: String) throws -> Settings {
        try LuaHost(bridge: FakeBridge()).load(configURL: ConfigDir().write("init.lua", lua)).settings
    }

    @Test func theCardIsOffByDefault() throws {
        let settings = try load("")
        #expect(settings.hud == HUDSettings())
        #expect(!settings.pauseOnBuiltinDisplay)
    }

    @Test func theCardTakesItsSettings() throws {
        let settings = try load("wm.config { hud = { enabled = true, style = 'layout', position = 'top', duration = 3 } }")
        #expect(settings.hud.enabled)
        #expect(settings.hud.style == .layout)
        #expect(settings.hud.position == .top)
        #expect(settings.hud.duration == 3)
    }

    @Test(arguments: [
        "wm.config { hud = { style = 'big' } }",
        "wm.config { hud = { position = 'left' } }",
        "wm.config { hud = { duration = 0 } }",
        "wm.config { hud = { duration = 60 } }",
        "wm.config { hud = { colour = 'red' } }",
        "wm.config { hud = true }",
    ])
    func aWrongValueIsAnError(lua: String) {
        #expect(throws: ConfigError.self) { try load(lua) }
    }

    @Test func theBuiltinDisplaySettingIsABoolean() throws {
        #expect(try load("wm.config { pause_on_builtin_display = true }").pauseOnBuiltinDisplay)
        #expect(throws: ConfigError.self) { try load("wm.config { pause_on_builtin_display = 'yes' }") }
    }

    @Test func theFileCanSetTheCardToo() throws {
        let dir = try ConfigDir()
        try dir.write("settings.toml", "[hud]\nenabled = true\nstyle = \"layout\"\n")
        let loaded = try LuaHost(bridge: FakeBridge()).load(configURL: dir.write("init.lua", ""))
        #expect(loaded.settings.hud.enabled)
        #expect(loaded.settings.hud.style == .layout)
    }
}

/// `card` in a real config.
@Suite("card config")
struct CardConfigTests {
    private func load(_ lua: String) throws -> Settings {
        try LuaHost(bridge: FakeBridge()).load(configURL: ConfigDir().write("init.lua", lua)).settings
    }

    @Test func theHoldIsOffByDefault() throws {
        let settings = try load("")
        #expect(settings.card.hold.isEmpty)
        #expect(settings.card.delay == 300)
    }

    @Test func theHoldNamesModifiers() throws {
        #expect(try load("wm.config { card = { hold = 'alt-shift', delay = 250 } }").card == {
            var card = CardSettings()
            card.hold = [.alt, .shift]
            card.delay = 250
            return card
        }())
        #expect(try load("wm.config { card = { hold = 'ctrl+option' } }").card.hold == [.ctrl, .alt])
        #expect(try load("wm.config { card = { hold = '' } }").card.hold.isEmpty)
    }

    @Test(arguments: [
        "wm.config { card = { hold = 'hyper' } }",
        "wm.config { card = { hold = 'alt-banana' } }",
        "wm.config { card = { delay = 10 } }",
        "wm.config { card = { delay = 5000 } }",
        "wm.config { card = { speed = 1 } }",
    ])
    func aWrongValueIsAnError(lua: String) {
        #expect(throws: ConfigError.self) { try load(lua) }
    }
}
