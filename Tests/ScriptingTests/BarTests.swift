import Core
import Foundation
import Testing
@testable import Scripting

@Suite("wm.bar", .serialized)
struct BarScriptTests {
    let bridge = FakeBridge()
    let host: LuaHost
    let dir: ConfigDir

    init() throws {
        host = LuaHost(bridge: bridge)
        dir = try ConfigDir()
    }

    private func load(_ lua: String) throws {
        _ = try host.load(configURL: dir.write("init.lua", lua))
    }

    private func loadError(_ lua: String) -> String {
        do {
            try load(lua)
            return ""
        } catch {
            return (error as? ConfigError)?.message ?? "\(error)"
        }
    }

    /// The label of the first item of the first bar.
    private var label: String? { bridge.bars.first?.start.first?.children.last?.content }

    @Test func aBarWithItemsAndNodesReachesTheHost() throws {
        try load("""
        local bar = wm.bar { position = "left", size = 40, reserve = false, background = "#000000" }
        bar:item("app", { icon = "sf:star", label = "hi" })
        bar:bottom(function() bar:add(wm.ui.row { wm.ui.text { text = 7, max_width = 90 } }) end)
        """)
        let bar = try #require(bridge.bars.first)
        #expect(bar.position == .left)
        #expect(bar.size == 40)
        #expect(!bar.reserve)
        #expect(bar.style.background == Color(red: 0, green: 0, blue: 0))
        #expect(bar.start.first?.kind == .box)
        #expect(bar.start.first?.children.first?.symbol == "star")
        #expect(label == "hi")
        #expect(bar.end.first?.children.first?.content == "7")
        #expect(bar.end.first?.children.first?.style.maxWidth == 90)
    }

    @Test func aGlassBarHasNoDefaultBackground() throws {
        try load("""
        local bar = wm.bar { material = "glass" }
        bar:item("app", { label = "hi", material = "clear" })
        wm.bar { material = "clear", background = "#000000" }
        """)
        #expect(bridge.bars.map(\.style.material) == [.glass, .clear])
        #expect(bridge.bars.map(\.style.background) == [nil, Color(red: 0, green: 0, blue: 0)])
        #expect(bridge.bars.first?.start.first?.style.material == .clear)
        #expect(loadError("wm.bar { material = 'wood' }").contains("material"))
    }

    @Test func aBlurredBarIsSeeThroughUnlessItSetsABackground() throws {
        try load("""
        wm.bar { blur = 20 }
        wm.bar { blur = 20, background = "#000000" }
        wm.bar {}
        """)
        #expect(bridge.bars.map(\.blur) == [20, 20, 0])
        #expect(bridge.bars.map { $0.style.background?.alpha } == [0.6, 1, 1])
        #expect(loadError("wm.bar { blur = 101 }").contains("blur"))
        #expect(loadError("wm.bar { blur = 5, material = 'glass' }").contains("material"))
    }

    @Test func aConfigWithoutABarClearsTheBars() throws {
        try load("wm.bar {}")
        try load("")
        #expect(bridge.bars == [])
    }

    @Test func aBadPropNamesItselfAndItsLine() {
        let error = loadError("local bar = wm.bar {}\nbar:item('a', { colour = '#fff' })")
        #expect(error.contains("init.lua:2:"))
        #expect(error.contains("unknown key 'colour'"))
    }

    @Test func aBadColorAndABadPositionAreRefused() {
        #expect(loadError("wm.ui.text { color = 'red' }").contains("'color' must be a color"))
        #expect(loadError("wm.bar { position = 'middle' }").contains("'position' must be one of"))
    }

    @Test func twoNodesCannotShareAnId() {
        #expect(loadError("local b = wm.bar {} b:item('a') b:item('a')").contains("already a node with the id 'a'"))
    }

    @Test func theScriptOfAnItemRunsAtLoad() throws {
        try load("wm.bar {}:item('a', { script = function(self) self:set { label = 'ran' } end })")
        #expect(label == "ran")
    }

    @Test func theOutputOfACommandBecomesTheLabel() throws {
        try load("wm.bar {}:item('a', { command = 'uptime' })")
        #expect(bridge.spawned == ["uptime"])
        bridge.finishSpawn(0, output: "up 3 days\n", status: 0)
        host.flush()
        #expect(label == "up 3 days")
    }

    @Test func anEventOfAnItemRunsItsScript() throws {
        try load("wm.bar {}:item('a', { events = { 'front_app_changed' }, script = function(self, e) self:set { label = e and e.name or '' } end })")
        host.fire(event: "front_app_changed", payload: ["name": .string("Notes")])
        host.flush()
        #expect(label == "Notes")
    }

    @Test func aClickRunsTheHandlerAndShowsTheChange() throws {
        try load("wm.bar {}:item('a', { on_click = function(e, self) self:set { label = e.button } end })")
        let item = try #require(bridge.bars.first?.start.first)
        #expect(item.events == [.click])
        host.barEvent(generation: bridge.barGeneration, key: item.key, name: "click", payload: ["button": .string("left")])
        host.flush()
        #expect(label == "left")
    }

    @Test func setChangesANodeByItsId() throws {
        try load("wm.bar {}:item('a', { label = 'old' })")
        #expect(host.barSet(id: "a", props: ["label": .string("new")]) == nil)
        #expect(label == "new")
        #expect(host.barSet(id: "b", props: [:])?.contains("no bar node with the id 'b'") == true)
        #expect(host.barSet(id: "a", props: ["colour": .string("x")])?.contains("unknown key 'colour'") == true)
        #expect(label == "new")
    }

    @Test func theWordsOfBarSetBecomeValues() {
        #expect(barValues(["label=a=b", "hidden=true", "width=40", "text="]) == [
            "label": .string("a=b"), "hidden": .bool(true), "width": .number(40), "text": .string(""),
        ])
        #expect(barValues(["label"]) == nil)
        #expect(barValues(["=x"]) == nil)
    }

    @Test func everyWidgetLoads() throws {
        try load("""
        local bar = wm.bar {}
        for _, name in ipairs { "apple", "notifications", "workspaces", "indicator", "front_app", "clock", "battery", "volume", "wifi", "cpu", "memory", "now_playing" } do
          bar:right(function() bar:widget(name) end)
        end
        """)
        #expect(bridge.bars.first?.end.count == 12)
    }

    @Test func theIndicatorShowsThePiecesOfTheMenuBarAndFollowsThem() throws {
        func piece(_ text: String, _ current: Bool) -> LuaValue { .table(["text": .string(text), "current": .bool(current)]) }
        bridge.queryResults = ["menubar": .array([piece("T:1", true), piece(" ", false), piece("2", false)])]
        try load("wm.bar {}:widget('indicator', { active = { border_width = 2 } })")
        var pieces: [BarNode] { bridge.bars.first?.start.first?.children ?? [] }
        #expect(pieces.map(\.content) == ["T:1", " ", "2"])
        #expect(pieces.map(\.style.borderWidth) == [2, 0, 0])
        let box = try #require(bridge.bars.first?.start.first)
        host.barEvent(generation: bridge.barGeneration, key: box.key, name: "click", payload: [:])
        host.flush()
        #expect(bridge.dispatched == ["menu wm"])
        bridge.queryResults = ["menubar": .array([piece("resize", true)])]
        host.fire(event: "menubar_changed", payload: ["text": .string("resize")])
        host.flush()
        #expect(pieces.map(\.content) == ["resize"])
    }

    private func workspaceQueries() {
        func table(_ fields: [String: LuaValue]) -> LuaValue { .table(fields) }
        func window(_ id: Double, _ workspace: String, _ app: String, focused: Bool = false) -> LuaValue {
            table(["id": .number(id), "workspace": .string(workspace), "app": .string(app), "app_name": .string("Éditeur"), "focused": .bool(focused)])
        }
        bridge.queryResults = [
            "windows": .array([window(1, "10", "a.one"), window(2, "10", ""), window(3, "10", "a.three", focused: true), window(4, "special", "a.four")]),
            "monitor": table(["workspace": .string("web")]),
            "workspaces": .array([table(["name": .string("10"), "windows": .array([.number(3), .number(1)])])]),
        ]
    }

    /// The workspace groups of the first bar.
    private var groups: [BarNode] { bridge.bars.first?.start.first?.children ?? [] }

    @Test func theWorkspacesWidgetShowsTheOccupiedTheCurrentAndTheAlwaysOnes() throws {
        workspaceQueries()
        try load("wm.bar {}:widget('workspaces', { always = { 2 } })")
        #expect(groups.map { $0.children.first?.content } == ["2", "10", "web"])
    }

    @Test func aWorkspaceShowsTheIconsOfItsWindowsInLayoutOrder() throws {
        workspaceQueries()
        try load("wm.bar {}:widget('workspaces')")
        let icons = Array(try #require(groups.first).children.dropFirst())
        #expect(icons.map(\.app) == ["a.three", "a.one", nil])
        #expect(icons.last?.content == "É")
        #expect(icons.first?.style.background != nil)
        #expect(icons.last?.style.background == nil)
    }

    @Test func onlyTheWorkspaceInFocusHasABorder() throws {
        workspaceQueries()
        try load("wm.bar {}:widget('workspaces', { active = { border_width = 2 } })")
        #expect(groups.map(\.style.borderWidth) == [0, 2])
        #expect(groups.last?.style.borderColor != nil)
    }

    @Test func aClickOnAWorkspaceOrAnIconGoesThere() throws {
        workspaceQueries()
        try load("wm.bar {}:widget('workspaces')")
        let group = try #require(groups.first)
        let icon = try #require(group.children.dropFirst().first)
        for key in [group.key, icon.key] {
            host.barEvent(generation: bridge.barGeneration, key: key, name: "click", payload: [:])
        }
        host.flush()
        #expect(bridge.dispatched == ["workspace \"10\"", "focus window 3"])
    }

    @Test(arguments: [
        ("front_app", "menu"),
        ("notifications", "bar press com.apple.menuextra.clock --at 1200 --button left"),
        ("clock", "calendar"),
        ("battery", "bar press com.apple.menuextra.battery --at 1200 --button left x-apple.systempreferences:com.apple.Battery-Settings.extension"),
        ("wifi", "bar press com.apple.menuextra.wifi --at 1200 --button left x-apple.systempreferences:com.apple.wifi-settings-extension"),
        ("volume", "bar press com.apple.menuextra.sound com.apple.menuextra.controlcenter --at 1200 --button left"),
    ])
    func aClickOnTheWidgetRunsItsCommand(widget: String, command: String) throws {
        try load("wm.bar {}:widget('\(widget)')")
        let item = try #require(bridge.bars.first?.start.first)
        #expect(item.popup.isEmpty)
        host.barEvent(generation: bridge.barGeneration, key: item.key, name: "click", payload: ["button": .string("left"), "x": .number(1200.4)])
        host.flush()
        #expect(bridge.dispatched == [command])
    }

    @Test func aClickOnTheClockOpensTheCalendarUnderIt() throws {
        try load("wm.bar {}:widget('clock')")
        let item = try #require(bridge.bars.first?.start.first)
        let frame: [String: LuaValue] = ["button": .string("left"), "x": .number(600.6), "y": .number(0), "w": .number(80), "h": .number(32)]
        host.barEvent(generation: bridge.barGeneration, key: item.key, name: "click", payload: frame)
        host.flush()
        #expect(bridge.dispatched == ["calendar --at 600 0 80 32"])
    }

    @Test func aClockWithoutTheCalendarOpensNotificationCenter() throws {
        try load("wm.bar {}:widget('clock', { calendar = false })")
        let item = try #require(bridge.bars.first?.start.first)
        host.barEvent(generation: bridge.barGeneration, key: item.key, name: "click", payload: ["button": .string("left"), "x": .number(1200)])
        host.flush()
        #expect(bridge.dispatched == ["bar press com.apple.menuextra.clock --at 1200 --button left"])
    }

    @Test func theClockShowsTheDayAsItsIconAndItsFormatWithOtherZones() throws {
        try load("wm.bar {}:widget('clock', { format = \"HH:mm | HH:mm@GMT-5 'work'\" })")
        let item = try #require(bridge.bars.first?.start.first)
        #expect(item.children.first?.symbol?.hasSuffix(".square") == true)
        #expect(label?.range(of: #"^\d\d:\d\d \| \d\d:\d\d work$"#, options: .regularExpression) != nil)
    }

    @Test func theIconOfTheSpecStaysOnTheClock() throws {
        try load("wm.bar {}:widget('clock', { icon = 'sf:calendar' })")
        #expect(bridge.bars.first?.start.first?.children.first?.symbol == "calendar")
    }

    @Test func aClockWithAnUnknownZoneIsAnErrorOfTheConfig() {
        #expect(loadError("wm.bar {}:widget('clock', { format = 'HH:mm@Mars/Base' })").contains("no time zone 'Mars/Base'"))
    }

    @Test func wmDateFormatsATimeAsDateFns() throws {
        try load("wm.bar {}:item('a', { label = wm.date(\"yyyy-MM-dd'T'HH:mm@UTC\", 0) })")
        #expect(label == "1970-01-01T00:00")
    }

    @Test func theAppleWidgetOpensTheAppleMenu() throws {
        try load("wm.bar {}:widget('apple')")
        let item = try #require(bridge.bars.first?.start.first)
        #expect(item.children.first?.symbol == "apple.logo")
        host.barEvent(generation: bridge.barGeneration, key: item.key, name: "click", payload: [:])
        host.flush()
        #expect(bridge.dispatched == ["menu apple"])
    }

    @Test func theNativeMenuBarCanBeHidden() throws {
        let config = try host.load(configURL: dir.write("init.lua", "wm.config { menubar = { hide_native = true } }"))
        #expect(config.settings.menuBar.hideNative)
        #expect(config.settings.menuBar.compact == nil)
    }

    @Test func theBarsCanBeTurnedOffAndStayInTheConfig() throws {
        let config = try host.load(configURL: dir.write("init.lua", "wm.config { bar = { enabled = false } }; wm.bar {}"))
        #expect(!config.settings.bar.enabled)
        #expect(bridge.bars.count == 1)
        var settings = config.settings
        try applyRuntimeSetting(path: "bar.enabled", value: "true", to: &settings)
        #expect(settings.bar.enabled)
    }

    @Test func theRoomAroundTheMenuBarIconsCanBeMadeSmaller() throws {
        let config = try host.load(configURL: dir.write("init.lua", "wm.config { menubar = { compact = true } }"))
        #expect(config.settings.menuBar.compact == true)
    }

    @Test func theWordsOfBarPressGiveTheIdsThePlaceAndTheButton() {
        let press = BarPress(["com.apple.menuextra.sound", "--at", "1040", "--button", "right", "cc", "x-apple.systempreferences:a"])
        #expect(press?.ids == ["com.apple.menuextra.sound", "cc"])
        #expect(press?.at == 1040)
        #expect(press?.right == true)
        #expect(press?.fallback == URL(string: "x-apple.systempreferences:a"))
        #expect(BarPress(["a"])?.at == nil)
        #expect(BarPress(["--at", "5"]) == nil)
        #expect(BarPress(["a", "--at", "left"]) == nil)
        #expect(BarPress(["a", "--button", "middle"]) == nil)
    }

    @Test func theBatteryWidgetReadsPmset() throws {
        try load("wm.bar {}:widget('battery')")
        bridge.finishSpawn(0, output: "Now drawing from 'Battery Power'\n -InternalBattery-0\t76%; discharging;", status: 0)
        host.flush()
        let item = try #require(bridge.bars.first?.start.first)
        #expect(item.children.first?.symbol == "battery.75percent")
        #expect(item.children.last?.content == "76%")
    }

    @Test func theTrayShowsTheIconsThatTheConfigAsksFor() throws {
        func extra(_ id: String, _ app: String, _ name: String) -> LuaValue {
            .table(["id": .string(id), "app": .string(id), "app_name": .string(app), "name": .string(name)])
        }
        bridge.queryResults = ["tray": .array([extra("a", "Raycast", "x"), extra("b", "Control Center", "WiFi"), extra("c", "Control Center", "Clock")])]
        try load("wm.bar {}:tray { only = { 'raycast', 'Control Center' }, exclude = { 'Clock' }, \(orderLua) }")
        host.fire(event: "config_reloaded", payload: [:])
        host.flush()
        let bar = try #require(bridge.bars.first)
        #expect(bar.start.last?.children.map(\.content) == ["a", "b"])
        #expect(bar.aliases == ["a", "b"])
        let key = try #require(bar.start.last?.children.first?.key)
        host.barEvent(generation: bridge.barGeneration, key: key, name: "click", payload: ["button": .string("right"), "x": .number(900)])
        host.flush()
        #expect(bridge.dispatched == ["bar press 'a' --at 900 --button right"])
    }

    @Test(arguments: [
        ("cpu", "open -a 'Activity Monitor'"),
        ("memory", "open -a 'Activity Monitor'"),
    ])
    func aClickOnTheWidgetRunsItsProgram(widget: String, command: String) throws {
        try load("wm.bar {}:widget('\(widget)')")
        let item = try #require(bridge.bars.first?.start.first)
        host.barEvent(generation: bridge.barGeneration, key: item.key, name: "click", payload: ["button": .string("left")])
        host.flush()
        #expect(bridge.execs == [command])
    }

    @Test func aRightClickOnTheVolumeMutes() throws {
        try load("wm.bar {}:widget('volume')")
        let item = try #require(bridge.bars.first?.start.first)
        host.barEvent(generation: bridge.barGeneration, key: item.key, name: "click", payload: ["button": .string("right")])
        host.flush()
        #expect(bridge.dispatched == ["volume toggle"])
        #expect(bridge.execs == [])
    }

    /// The texts of the popup of the first node of the bar, without the empty ones.
    private var popupTexts: [String] {
        (bridge.bars.first?.start.first?.popup.first?.children ?? []).filter { !$0.style.hidden && !$0.content.isEmpty }.map(\.content)
    }

    @Test func theBatteryPopupShowsTheStateOfTheBattery() throws {
        try load("wm.bar {}:widget('battery', { native = false })")
        bridge.finishSpawn(0, output: "Now drawing from 'Battery Power'\n -InternalBattery-0 (id=1)\t76%; discharging; 3:12 remaining present: true\n lowpowermode         1\n", status: 0)
        host.flush()
        #expect(popupTexts == ["Battery", "76%, discharging", "Power Source: Battery", "3:12 remaining", "Low Power Mode: On", "Battery Settings…"])
        #expect(bridge.bars.first?.start.first?.popup.first?.children.last?.closesPopup == true)
    }

    @Test func theWifiPopupShowsTheNetworkAndTurnsWifiOff() throws {
        try load("wm.bar {}:widget('wifi', { native = false })")
        bridge.finishSpawn(0, output: "Wi-Fi Power (en0): On\n\n192.168.0.4\n\nHome\n", status: 0)
        host.flush()
        let item = try #require(bridge.bars.first?.start.first)
        #expect(item.children.first?.symbol == "wifi")
        #expect(popupTexts == ["Wi-Fi", "Home", "Turn Wi-Fi Off", "Wi-Fi Settings…"])
        let toggle = try #require(item.popup.first?.children[2])
        #expect(!toggle.closesPopup)
        host.barEvent(generation: bridge.barGeneration, key: toggle.key, name: "click", payload: [:])
        host.flush()
        #expect(bridge.spawned.last == "networksetup -setairportpower en0 off")
    }

    @Test func aWifiWithoutANameShowsItsAddress() throws {
        try load("wm.bar {}:widget('wifi', { native = false })")
        bridge.finishSpawn(0, output: "Wi-Fi Power (en0): On\n\n10.0.0.2\n\n<redacted>\n", status: 0)
        host.flush()
        #expect(popupTexts.dropFirst().first == "Connected, 10.0.0.2")
    }

    @Test func theVolumePopupHasASliderThatSetsTheVolume() throws {
        bridge.queryResults = ["volume": .table(["volume": .number(40), "muted": .bool(false)])]
        try load("wm.bar {}:widget('volume', { native = false })")
        let item = try #require(bridge.bars.first?.start.first)
        let slider = try #require(item.popup.first?.children[1])
        #expect(slider.kind == .slider)
        #expect(slider.content == "40")
        host.barEvent(generation: bridge.barGeneration, key: slider.key, name: "change", payload: ["value": .number(65)])
        host.flush()
        #expect(bridge.dispatched == ["volume 65"])
        // A left click opens the popup and runs nothing.
        host.barEvent(generation: bridge.barGeneration, key: item.key, name: "click", payload: ["button": .string("left")])
        host.flush()
        #expect(bridge.dispatched == ["volume 65"])
    }

    @Test func theIconsOfTheStatesOfAWidgetCanBeChanged() throws {
        bridge.queryResults = ["volume": .table(["volume": .number(0), "muted": .bool(true)])]
        try load("wm.bar {}:widget('volume', { icons = { muted = 'sf:bell.slash' } })")
        #expect(bridge.bars.first?.start.first?.children.first?.symbol == "bell.slash")
        #expect(loadError("wm.bar {}:widget('volume', { icons = { silent = 'x' } })").contains("there is no icon state 'silent'"))
    }

    @Test func aTrayIconCanHaveAnIconOfYourOwn() throws {
        _ = try tray("wm.bar {}:tray { icons = { B = 'sf:bolt', c = '★' }, limit = 7, \(orderLua) }")
        let nodes = try #require(bridge.bars.first?.start[1].children)
        #expect(nodes.map(\.kind) == [.alias, .icon, .icon, .alias, .alias, .alias, .alias])
        #expect(nodes[1].symbol == "bolt")
        #expect(nodes[2].content == "★")
        #expect(nodes[1].drag == "b")
        #expect(bridge.bars.first?.aliases == ["a", "d", "e", "f", "g"])
    }

    @Test func aSliderTakesAValueFrom0To100() {
        #expect(loadError("wm.ui.slider { value = 120 }").contains("'value' must be between 0 and 100"))
        #expect(loadError("wm.ui.text { closes = 1 }").contains("'closes' must be true or false"))
    }

    @Test func theGroupFunctionsPlaceWhatTheyAdd() throws {
        try load("""
        local bar = wm.bar {}
        bar:right(function()
          bar:item("r")
          bar:center(function() bar:item("c") end)
          bar:widget("clock")
        end)
        bar:item("l")
        """)
        let spec = try #require(bridge.bars.first)
        #expect(spec.start.count == 1)
        #expect(spec.center.count == 1)
        #expect(spec.end.count == 2)
    }

    @Test func theGroupKeyAndASecondArgumentOfAddAreGone() {
        #expect(loadError("wm.bar {}:item('a', { group = 'right' })").contains("unknown key 'group'"))
        #expect(loadError("wm.bar {}:add(wm.ui.row {}, 'right')").contains("choose the group with bar:left"))
    }

    @Test func anErrorInAGroupKeepsItsLine() {
        #expect(loadError("local bar = wm.bar {}\nbar:left(function()\n  bar:widget('weather')\nend)").contains("init.lua:3:"))
    }

    @Test func itemsHaveTheSameRoomAtTheirSides() throws {
        try load("local bar = wm.bar {} bar:item('a') bar:widget('apple')")
        #expect(bridge.bars.first?.start.map(\.style.padding) == Array(repeating: BarInsets(top: 0, right: 6, bottom: 0, left: 6), count: 2))
    }

    @Test func aNodeWithAPopupTakesClicksAndItsPopupGetsEvents() throws {
        try load("""
        local inside = wm.ui.text { id = "inside", text = "old", on_click = function(_, node) node:set { text = "new" } end }
        wm.bar {}:item("a", { popup = wm.ui.column { inside } })
        """)
        let item = try #require(bridge.bars.first?.start.first)
        #expect(item.events == [.click])
        let inside = try #require(item.popup.first?.children.first)
        host.barEvent(generation: bridge.barGeneration, key: inside.key, name: "click", payload: [:])
        host.flush()
        #expect(bridge.bars.first?.start.first?.popup.first?.children.map(\.content) == ["new"])
    }

    @Test func aDropGivesTheDataOfTheDraggedNode() throws {
        try load("""
        local bar = wm.bar {}
        bar:add(wm.ui.text { text = "a", drag = 7 })
        bar:add(wm.ui.row { on_drop = function(e) wm.log("dropped " .. e.data) end })
        """)
        let nodes = try #require(bridge.bars.first?.start)
        #expect(nodes.first?.drag == "7")
        #expect(nodes.last?.events == [.drop])
        host.barEvent(generation: bridge.barGeneration, key: try #require(nodes.last?.key), name: "drop", payload: ["data": .string("7")])
        host.flush()
        #expect(bridge.logs == ["dropped 7"])
    }

    @Test func aDroppedIconSendsItsWindowToTheWorkspace() throws {
        workspaceQueries()
        try load("wm.bar {}:widget('workspaces', { always = { 2 } })")
        let target = try #require(groups.first)
        let icon = try #require(groups[1].children.dropFirst().first)
        #expect(icon.drag == "3")
        host.barEvent(generation: bridge.barGeneration, key: target.key, name: "drop", payload: ["data": .string("3")])
        host.flush()
        #expect(bridge.dispatched == ["window send workspace \"2\" --stay"])
        #expect(bridge.dispatchedWindows == [3])
    }

    private func trayQuery() {
        func extra(_ id: String) -> LuaValue { .table(["id": .string(id), "app": .string(id), "app_name": .string(id.uppercased()), "name": .string("")]) }
        bridge.queryResults = ["tray": .array(["a", "b", "c", "d", "e", "f", "g"].map(extra))]
    }

    /// The ids in the bar, and those in the panel of the button, by row.
    private func tray(_ lua: String) throws -> (bar: [String], button: BarNode, panel: [[String]]) {
        trayQuery()
        try load(lua)
        host.fire(event: "config_reloaded", payload: [:])
        host.flush()
        return try trayNow()
    }

    private func trayNow() throws -> (bar: [String], button: BarNode, panel: [[String]]) {
        let nodes = try #require(bridge.bars.first?.start)
        let button = nodes[0]
        return (nodes[1].children.map(\.content), button, button.popup.first?.children.map { $0.children.map(\.content) } ?? [])
    }

    @Test func theCollapsedTrayPutsItsIconsInThePopupInRowsOfFive() throws {
        let found = try tray("wm.bar {}:tray { collapsed = true, \(orderLua) }")
        #expect(found.bar == [])
        #expect(found.button.children.first?.symbol == "chevron.down")
        #expect(!found.button.style.hidden)
        #expect(found.panel == [["a", "b", "c", "d", "e"], ["f", "g"]])
        #expect(bridge.bars.first?.aliases == ["a", "b", "c", "d", "e", "f", "g"])
    }

    @Test func theTrayShowsFiveIconsUnlessTheLimitSaysOtherwise() throws {
        var found = try tray("wm.bar {}:tray { \(orderLua) }")
        #expect(found.bar == ["a", "b", "c", "d", "e"])
        #expect(found.panel == [["f", "g"]])
        #expect(!found.button.style.hidden)
        found = try tray("wm.bar {}:tray { limit = 7, \(orderLua) }")
        #expect(found.bar == ["a", "b", "c", "d", "e", "f", "g"])
        #expect(found.button.style.hidden)
    }

    @Test func inlineAndLimitChooseTheIconsThatStayInTheBar() throws {
        let found = try tray("wm.bar {}:tray { inline = { 'B', 'd', 'e', 'f' }, limit = 2, exclude = { 'g' }, \(orderLua) }")
        #expect(found.bar == ["b", "d"])
        #expect(found.panel == [["a", "c", "e", "f"]])
        #expect(!found.button.style.hidden)
    }

    /// Drops the icon `dragged` on the node with the content `target` (or the key `key`).
    private func drop(_ dragged: String, on target: String, after: Bool = false) throws {
        let nodes = try #require(bridge.bars.first?.start)
        let all = nodes.flatMap { [$0] + $0.children + ($0.popup.first.map { [$0] + $0.children.flatMap(\.children) } ?? []) }
        let key = try #require(all.first { $0.content == target && $0.events.contains(.drop) }?.key)
        host.barEvent(generation: bridge.barGeneration, key: key, name: "drop", payload: ["data": .string(dragged), "after": .bool(after)])
        host.flush()
    }

    private var orderLua: String { "order_file = '\(dir.url.path)/order.txt'" }

    @Test func trayIconsMoveWithCmdOrAltAndADrag() throws {
        var found = try tray("wm.bar {}:tray { limit = 3, \(orderLua) }")
        #expect(found.bar == ["a", "b", "c"])
        let alias = try #require(bridge.bars.first?.start[1].children.first)
        #expect(alias.drag == "a")
        #expect(alias.dragModifiers == ["cmd", "alt"])

        try drop("a", on: "c", after: true)
        found = try trayNow()
        #expect(found.bar == ["b", "c", "a"])

        // The bar is full: the last icon makes room.
        try drop("e", on: "b")
        #expect(try trayNow().bar == ["e", "b", "c"])
        #expect(try trayNow().panel == [["a", "d", "f", "g"]])
    }

    @Test func aTrayIconGoesIntoAndOutOfThePanel() throws {
        _ = try tray("wm.bar {}:tray { limit = 2, \(orderLua) }")
        let button = try #require(bridge.bars.first?.start.first)
        host.barEvent(generation: bridge.barGeneration, key: button.key, name: "drop", payload: ["data": .string("a"), "after": .bool(false)])
        host.flush()
        var found = try trayNow()
        #expect(found.bar == ["b"])
        #expect(found.panel == [["c", "d", "e", "f", "g"], ["a"]])
        try drop("g", on: "b", after: true)
        found = try trayNow()
        #expect(found.bar == ["b", "g"])
        #expect(found.panel == [["c", "d", "e", "f", "a"]])
        // A drop on the bar itself, when it is full, takes the last place.
        let box = try #require(bridge.bars.first?.start[1])
        host.barEvent(generation: bridge.barGeneration, key: box.key, name: "drop", payload: ["data": .string("c"), "after": .bool(false)])
        host.flush()
        #expect(try trayNow().bar == ["b", "c"])
    }

    @Test func theOrderOfTheTrayStaysAfterAReload() throws {
        _ = try tray("wm.bar {}:tray { \(orderLua) }")
        try drop("g", on: "a")
        let saved = try String(contentsOf: dir.url.appendingPathComponent("order.txt"), encoding: .utf8)
        #expect(saved == "g\na\nb\nc\nd\n|\ne\nf\n")
        // New rules, same file: the saved places win.
        var found = try tray("wm.bar {}:tray { collapsed = true, limit = 7, \(orderLua) }")
        #expect(found.bar == ["g", "a", "b", "c", "d"])
        #expect(found.panel == [["e", "f"]])
        // The limit holds for saved places too.
        found = try tray("wm.bar {}:tray { limit = 2, \(orderLua) }")
        #expect(found.bar == ["g", "a"])
    }

    @Test func aDropOfSomethingElseChangesNothing() throws {
        _ = try tray("wm.bar {}:tray { limit = 7, \(orderLua) }")
        try drop("1570", on: "c")
        try drop("c", on: "c")
        #expect(try trayNow().bar == ["a", "b", "c", "d", "e", "f", "g"])
        #expect(!FileManager.default.fileExists(atPath: dir.url.appendingPathComponent("order.txt").path))
    }

    @Test func badDragModifiersAreRefused() {
        #expect(loadError("wm.ui.text { drag = 1, drag_mods = { 'meta' } }").contains("'drag_mods' must be a list of"))
    }

    @Test func aBadLimitIsRefused() {
        #expect(loadError("wm.bar {}:tray { limit = 1.5 }").contains("'limit' must be a whole number"))
    }

    @Test func anUnknownWidgetNamesItself() {
        #expect(loadError("wm.bar {}:widget('weather')").contains("there is no widget named 'weather'"))
    }

    @Test func clearedChildrenFreeTheirIds() throws {
        try load("""
        local bar = wm.bar {}
        local row = bar:add(wm.ui.row { id = "row" })
        row:add(wm.ui.text { id = "child", text = "1" })
        row:clear()
        row:add(wm.ui.text { id = "child", text = "2" })
        """)
        #expect(bridge.bars.first?.start.first?.children.map(\.content) == ["2"])
    }
}
