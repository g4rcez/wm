import Core
import Foundation
import Testing
@testable import Scripting

struct ThemeTests {
    let bridge = FakeBridge()
    let host: LuaHost
    let dir: ConfigDir
    let nord = try! #require(ColorTheme.named("nord"))

    init() throws {
        host = LuaHost(bridge: bridge)
        dir = try ConfigDir()
    }

    @Test func aThemeGivesTheColorsThatTheConfigDoesNotSet() throws {
        let config = try host.load(configURL: dir.write("init.lua", "wm.config { appearance = { accent = '#ff0000' } }"), theme: nord)
        #expect(config.settings.appearance.accent == Color(red: 1, green: 0, blue: 0))
        #expect(config.settings.appearance.foreground == Color(hex: "#eceff4"))
        #expect(config.settings.appearance.theme == .dark)
        #expect(config.settings.border.active == Color(hex: "#88c0d0"))
        #expect(config.settings.hints.background == Color(hex: "#88c0d0"))
        #expect(config.settings.hints.text == Color(hex: "#2e3440"))
    }

    @Test func scrollModeTakesTheAccentUnlessTheConfigSetsItsColor() throws {
        func color(_ config: String, theme: ColorTheme? = nil) throws -> Color {
            try host.load(configURL: dir.write("init.lua", "wm.config { \(config) }"), theme: theme).settings.scrollAreaColor
        }
        #expect(try color("layout = 'tiling'") == Color(hex: "#0a84ff"))
        #expect(try color("layout = 'tiling'", theme: nord) == Color(hex: "#88c0d0"))
        #expect(try color("appearance = { accent = '#ff0000' }", theme: nord) == Color(hex: "#ff0000"))
        #expect(try color("appearance = { accent = '#ff0000' }, hints = { area = '#00ff00' }", theme: nord) == Color(hex: "#00ff00"))
    }

    @Test func withoutAThemeTheDefaultsStay() throws {
        let config = try host.load(configURL: dir.write("init.lua", "wm.config { layout = 'tiling' }"))
        #expect(config.settings.appearance == AppearanceSettings())
        #expect(config.settings.border == BorderSettings())
    }

    @Test func luaReadsTheColorsOfTheTheme() throws {
        _ = try host.load(configURL: dir.write("init.lua", "wm.log(wm.theme.name, wm.theme.accent, tostring(wm.theme.dark))"), theme: nord)
        #expect(bridge.logs.last == "nord #88c0d0 true")
        _ = try host.load(configURL: dir.write("init.lua", "wm.log(tostring(wm.theme))"))
        #expect(bridge.logs.last == "nil")
    }

    @Test func theBarTakesTheColorsOfTheThemeUnlessTheConfigSetsThem() throws {
        _ = try host.load(configURL: dir.write("init.lua", "wm.bar {}:widget('clock')"), theme: nord)
        host.flush()
        #expect(bridge.bars.first?.style.background == Color(hex: "#2e3440"))
        #expect(bridge.bars.first?.style.color == Color(hex: "#eceff4"))
        _ = try host.load(configURL: dir.write("init.lua", "wm.bar { background = '#000000' }:widget('clock')"), theme: nord)
        host.flush()
        #expect(bridge.bars.first?.style.background == Color(hex: "#000000"))
        _ = try host.load(configURL: dir.write("init.lua", "wm.bar { blur = 10 }:widget('clock')"), theme: nord)
        host.flush()
        #expect(bridge.bars.first?.style.background == Color(hex: "#2e344099"))
    }

    @Test func everyThemeHasValidColorsAndAUniqueName() {
        let themes = ColorTheme.builtIn
        #expect(Set(themes.map(\.name)).count == themes.count)
        #expect(themes.flatMap(\.roles).allSatisfy { Color(hex: $0.1) != nil })
        #expect(themes.allSatisfy { $0.swatches.count == 6 })
    }
}
