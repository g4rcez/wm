import Foundation

/// One command line, as typed after `wm` (or taken from a `wm://` URL or a Lua `wm.dispatch` call).
public struct ClientRequest: Codable, Sendable, Equatable {
    public var args: [String]
    /// The window the command is about (`wm --window <id> <command>`). Without it the focused window is used.
    public var windowId: UInt32?
    /// The window as a selector instead of an id: `focused`, `app:<name>`, `title:<regex>` or `pid:<n>`. The daemon
    /// turns it into an id. Not used together with `windowId`.
    public var windowSelector: String?
    /// The lines that `wm choose` read from its standard input.
    public var lines: [String]?

    public init(args: [String], windowId: UInt32? = nil, windowSelector: String? = nil, lines: [String]? = nil) {
        self.args = args
        self.windowId = windowId
        self.windowSelector = windowSelector
        self.lines = lines
    }
}

public struct ServerAnswer: Codable, Sendable, Equatable {
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String

    public init(exitCode: Int32, stdout: String = "", stderr: String = "") {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

/// The lines of a text that `wm choose` lists, without the blank ones.
public func choiceLines(_ data: Data) -> [String] {
    String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
        .filter { !$0.allSatisfy(\.isWhitespace) }
}

/// The socket lives in the per-user temporary directory (mode 0700), so other users cannot reach or squat it.
public func defaultSocketPath() -> String {
    var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
    let length = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
    let directory = length > 0
        ? String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        : "/tmp/"
    return directory + "wm.sock"
}

/// The events that `wm subscribe` and `wm.on` can name, as they appear in the `event` field of a line.
public let subscribableEvents = [
    "window_open", "window_close", "window_focus", "window_title", "window_floating", "window_fullscreen", "window_moved",
    "workspace_changed", "special_changed", "monitor_changed", "displays_changed", "layout_changed", "mode_changed", "menubar_changed", "config_reloaded",
    "group_changed",
    "window_swallow", "window_unswallow", "window_urgent", "idle", "resume", "session_open", "session_done",
    "app_launched", "app_terminated", "front_app_changed", "system_woke", "volume_changed", "tiling_paused", "tiling_resumed",
]
