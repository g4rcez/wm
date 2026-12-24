import Core
import Foundation

/// Runs the user's Lua config. All Lua access happens on one private serial queue.
public final class LuaHost: @unchecked Sendable {
    public static let apiVersion = "0.1.0"

    private let bridge: HostBridge
    private let queue = DispatchQueue(label: "wm.lua")
    private static let queueKey = DispatchSpecificKey<Void>()
    // Only touched on `queue`.
    private var current: LuaState?
    private var lastGeneration = 0
    /// The timers of `wm.every`, by `generation << 32 | id`.
    private var timers: [Int: DispatchSourceTimer] = [:]

    public init(bridge: HostBridge) {
        self.bridge = bridge
        queue.setSpecific(key: Self.queueKey, value: ())
    }

    /// Runs the config file in a fresh Lua state and blocks until it ends. The new state replaces the old one
    /// only on success; on an error the old state (its handlers and function binds) keeps working.
    /// `theme` gives the defaults of the colors, and `wm.theme` in Lua.
    public func load(configURL: URL, theme: ColorTheme? = nil) throws -> LoadedConfig {
        if DispatchQueue.getSpecific(key: Self.queueKey) != nil {
            throw ConfigError(message: "the config cannot be reloaded from inside a Lua callback")
        }
        return try queue.sync {
            lastGeneration += 1
            let state = try LuaState(bridge: bridge, generation: lastGeneration, host: self, theme: theme)
            do {
                let config = try state.run(configURL: configURL)
                current = state
                cancelTimers { $0 >> 32 != state.generation }
                state.flushBars()
                return config
            } catch {
                cancelTimers { $0 >> 32 == state.generation }
                throw error
            }
        }
    }

    /// Runs a function bind later on the Lua thread. An id from an older state is ignored.
    public func call(function id: Int) {
        queue.async { [self] in
            guard let state = current, id >> 32 == state.generation else { return }
            state.call(ref: Int32(truncatingIfNeeded: id))
        }
    }

    /// Runs the function of a `wm.layout` later on the Lua thread, and gives its answer to `completion` on that thread. It returns
    /// at once: the main thread asks, and it must never wait for Lua, which may be waiting for the main thread. An id from an
    /// older state gets an answer too.
    public func layout(function id: Int, _ request: ScriptRequest, completion: @escaping @Sendable (ScriptAnswer) -> Void) {
        queue.async { [self] in
            guard let state = current, id >> 32 == state.generation else { return completion(.replaced) }
            completion(state.layout(ref: Int32(truncatingIfNeeded: id), request))
        }
    }

    /// Runs the function of a `wm.expand` later on the Lua thread, and gives what it returned to `completion` on that thread.
    public func expand(function id: Int, _ call: ExpandCall, completion: @escaping @Sendable (Result<ExpandContent?, ExpandError>) -> Void) {
        queue.async { [self] in
            guard let state = current, id >> 32 == state.generation else { return completion(.failure(ExpandError("the config was reloaded"))) }
            completion(state.expand(ref: Int32(truncatingIfNeeded: id), call))
        }
    }

    /// Calls the `wm.on` handlers of `event` later on the Lua thread.
    public func fire(event: String, payload: [String: LuaValue]) {
        queue.async { [self] in
            current?.fire(event: event, payload: payload)
        }
    }

    // MARK: Timers and commands. Called on `queue`.

    func startTimer(_ key: Int, interval: Double, ref: Int32) {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let period = DispatchTimeInterval.milliseconds(Int(interval * 1000))
        timer.schedule(deadline: .now() + period, repeating: period, leeway: .milliseconds(Int(interval * 100)))
        timer.setEventHandler { [weak self] in
            // A timer of a config that still loads, or that was replaced, does nothing.
            guard let state = self?.current, key >> 32 == state.generation else { return }
            state.tick(ref: ref)
        }
        timers[key] = timer
        timer.resume()
    }

    func cancelTimer(_ key: Int) {
        timers.removeValue(forKey: key)?.cancel()
    }

    private func cancelTimers(where stale: (Int) -> Bool) {
        for key in timers.keys.filter(stale) { cancelTimer(key) }
    }

    /// Runs `command` and gives its output to the Lua function `ref`, unless the config was reloaded meanwhile.
    func spawn(_ command: String, generation: Int, ref: Int32) {
        bridge.spawn(command) { [weak self] output, status in
            self?.queue.async { [weak self] in
                guard let state = self?.current, state.generation == generation else { return }
                state.finishSpawn(ref: ref, output: output, status: status)
            }
        }
    }

    deinit { for timer in timers.values { timer.cancel() } }

    /// Runs a mouse handler of a bar node later on the Lua thread. A key from an older state is ignored.
    public func barEvent(generation: Int, key: Int, name: String, payload: [String: LuaValue]) {
        queue.async { [self] in
            guard let state = current, state.generation == generation else { return }
            state.barEvent(key: key, name: name, payload: payload)
        }
    }

    /// `wm bar set`: changes the node with this id. Returns the error message, or `nil` on success.
    public func barSet(id: String, props: [String: LuaValue]) -> String? {
        // `wm.dispatch("bar set ...")` is already on the Lua thread.
        let set = { [self] in current.map { $0.barSet(id: id, props: props) } ?? "no config is loaded" }
        return DispatchQueue.getSpecific(key: Self.queueKey) != nil ? set() : queue.sync(execute: set)
    }

    /// Waits until the work queued so far has run. For tests.
    func flush() {
        queue.sync {}
    }
}
