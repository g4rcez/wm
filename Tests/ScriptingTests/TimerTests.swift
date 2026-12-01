import Foundation
import Testing
@testable import Scripting

@Suite("LuaHost timers and commands", .serialized)
struct TimerTests {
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

    private func wait() async throws {
        try await Task.sleep(for: .milliseconds(450))
        host.flush()
    }

    @Test func aTimerRunsUntilItIsCancelled() async throws {
        try load("""
        local count, timer = 0
        timer = wm.every(0.1, function()
          count = count + 1
          wm.log("tick " .. count)
          if count == 2 then timer.cancel() end
        end)
        """)
        try await wait()
        #expect(bridge.logs == ["tick 1", "tick 2"])
    }

    @Test func aReloadStopsTheTimers() async throws {
        try load("wm.every(0.1, function() wm.log('old') end)")
        try load("")
        try await wait()
        #expect(bridge.logs == [])
    }

    @Test func aConfigThatFailsStartsNoTimer() async throws {
        #expect(throws: ConfigError.self) { try load("wm.every(0.1, function() wm.log('never') end) error('boom')") }
        try await wait()
        #expect(bridge.logs == [])
    }

    @Test func aShortIntervalIsRefused() {
        #expect(throws: ConfigError.self) { try load("wm.every(0.01, function() end)") }
    }

    @Test func spawnGivesTheOutputAndTheStatus() throws {
        try load("wm.spawn('uptime', function(output, status) wm.log(output, status) end)")
        #expect(bridge.spawned == ["uptime"])
        bridge.finishSpawn(0, output: "up", status: 3)
        host.flush()
        #expect(bridge.logs == ["up 3"])
    }

    @Test func theResultOfACommandFromAnOldConfigIsIgnored() throws {
        try load("wm.spawn('uptime', function() wm.log('old') end)")
        try load("")
        bridge.finishSpawn(0, output: "up", status: 0)
        host.flush()
        #expect(bridge.logs == [])
    }

    @Test func aCheckedConfigRunsNothing() throws {
        let file = try dir.write("init.lua", "wm.spawn('uptime', function() end) wm.every(1, function() end).cancel()")
        #expect(try checkConfig(at: file).get().binds == 0)
    }
}
