import Foundation

/// One option of a command, with what it does.
public struct CommandOption: Sendable, Equatable {
    /// The option as typed, with its short form and value: `-n, --lines=<n>`.
    public let flag: String
    public let text: String

    public init(_ flag: String, _ text: String) {
        self.flag = flag
        self.text = text
    }
}

/// What the options of each command do, by the words of the command. `wm help <command>` prints them under `Options`. The
/// spec table names the options of a command in `flags`; a test checks that every one of them is explained here.
public let commandOptions: [String: [CommandOption]] = [
    "focus": [CommandOption("--wrap", "Go around to the other side instead of stopping at the edge.")],
    "move": [CommandOption("--wrap", "At the edge of the workspace, go around to the other end (a tiled window).")],
    "swap": [CommandOption("--wrap", "At the edge of the workspace, trade places with the window at the other end.")],
    "focus next": [CommandOption("--wrap", "Go from the last window to the first.")],
    "focus prev": [CommandOption("--wrap", "Go from the first window to the last.")],
    "focus app": [CommandOption("--launch", "Start the app when it has no window.")],
    "window remember": [CommandOption("--title", "Match only a window with this exact title, not every window of the app.")],
    "window forget": [CommandOption("--title", "Forget the entry that has this window's exact title.")],
    "window send workspace": [
        CommandOption("--stay", "Keep the view where it is; do not follow the window."),
        CommandOption("--tile", "Only join the layout; on an empty workspace the window does not arrive maximized."),
        CommandOption("--column", "Send the whole column with its stack, width and tabs (scrolling)."),
    ],
    "window send monitor": [
        CommandOption("--tile", "Only join the layout of the other monitor."),
        CommandOption("--column", "Send the whole column (scrolling)."),
    ],
    "switcher": [CommandOption("--all", "List the windows of every workspace, not only of this one.")],
    "palette": [
        CommandOption("--cmdtab", "Work like Cmd+Tab: list the apps, and switch when you let go of the modifier."),
        CommandOption("--reverse", "With --cmdtab, start from the last app (bind it to cmd-shift-tab)."),
    ],
    "choose": [CommandOption("--prompt=<text>", "The text in the empty field (default \"Choose…\").")],
    "workspace special": [
        CommandOption("--next", "Show only the next window of it."),
        CommandOption("--prev", "Show only the window before it."),
    ],
    "hints": [CommandOption("--wait", "Start in search mode; a label only highlights, and Return clicks.")],
    "jump": [
        CommandOption("--swap", "Swap the picked window with the focused one (tiled windows of one workspace), instead of focusing it."),
        CommandOption("--close", "Close the picked window instead of focusing it."),
    ],
    "notify": [
        CommandOption("-t, --type=<wm|native>", "A message of wm on the screen (default), or a notification of macOS."),
        CommandOption("--seconds=<n>", "How long the message of wm stays (default 2)."),
    ],
    "list": [
        CommandOption("--focused", "Only the focused window (with `monitors`: the focused monitor)."),
        CommandOption("--json", "Print JSON for scripts."),
    ],
    "query": [
        CommandOption("--focused", "Only the focused window (with `monitors`: the focused monitor)."),
        CommandOption("--json", "Print JSON for scripts."),
    ],
    "memory list": [CommandOption("--json", "Print JSON for scripts.")],
    "memory forget": [
        CommandOption("--title=<text>", "Remove the entry that has this exact title, not the entry of the whole app."),
        CommandOption("--all", "Remove every entry of the app, whatever its title."),
    ],
    "window pip": [
        CommandOption("--corner=<corner>", "The corner of the picture: top-left, top-right, bottom-left or bottom-right."),
        CommandOption("--all", "With off, close every picture."),
    ],
    "session open": [CommandOption("--no-launch", "Do not start the apps that have no window.")],
    "session list": [CommandOption("--json", "Print JSON for scripts.")],
    "pick": [CommandOption("--json", "Print one JSON object.")],
    "subscribe": [CommandOption("--snapshot", "Start with one line that holds the state of wm now.")],
    "logs": [
        CommandOption("-n, --lines=<n>", "How many records to show (default 100; 0 shows all)."),
        CommandOption("-f, --follow", "Wait for new records."),
        CommandOption("-o, --output=<otel|json>", "Text in the OpenTelemetry log model (default), or one JSON object per line."),
    ],
    "daemon status": [CommandOption("--json", "Print JSON for scripts.")],
    "migrate espanso": [
        CommandOption("--dry-run", "Print the Lua, and change nothing."),
        CommandOption("--force", "Replace an expand.lua that is there already."),
    ],
    "expand list": [CommandOption("--json", "Print the matches as JSON for scripts.")],
    "animations": [CommandOption("--json", "Print the animations and their state as JSON for scripts.")],
    "doctor": [CommandOption("--json", "Print the checks as JSON for scripts.")],
    "doctor fix": [
        CommandOption("--dry-run", "Say what it would repair, and change nothing."),
        CommandOption("--json", "With --dry-run, print the checks and the repairs as JSON."),
        CommandOption("--show", "Open the Doctor window when done, unless a permission was reset (the window uses it)."),
    ],
    "lsp": [
        CommandOption("--write", "Save .luarc.json next to the config file."),
        CommandOption("--force", "Replace a .luarc.json that is there already."),
    ],
    "init": [
        CommandOption("--mod=<key>", "The main modifier of the binds: alt, cmd, ctrl or hyper (CapsLock). Without it wm asks."),
        CommandOption("--lua", "Write all of it to init.lua, as Lua, and no shortcuts.toml."),
        CommandOption("--force", "Replace the config files that are there already."),
    ],
    "window send-tab": [CommandOption("--follow", "Show the workspace and focus the window, instead of staying where you are.")],
    "app send": [CommandOption("--follow", "Show the workspace and focus the app, instead of staying where you are.")],
    "config show": [CommandOption("--json", "Print the settings as JSON for scripts.")],
    "config get": [CommandOption("--json", "Print the setting as JSON for scripts.")],
    "rules list": [CommandOption("--json", "Print the rules as JSON for scripts.")],
    "workspaces list": [CommandOption("--json", "Print the workspaces as JSON for scripts.")],
    "workspaces launch": [CommandOption("--clear", "Remove the list of apps of the workspace.")],
    "rules add": [
        CommandOption("--app <app>", "Match the windows of this app (its name or its bundle id)."),
        CommandOption("--title <re>", "Match the windows whose title matches this regular expression."),
        CommandOption("--workspace <w>", "Send the window to this workspace."),
        CommandOption("--float, --tile", "The window floats, or is tiled."),
    ],
    "rules remove": [CommandOption("--app <app>", "Remove every rule of the file for this app.")],
    "exec": [
        CommandOption("--float, --tile", "The window opens floating, or tiled."),
        CommandOption("--center, --maximize", "The window opens centered, or maximized."),
        CommandOption("--no-focus", "The window does not take the focus when it opens."),
        CommandOption("--workspace <w>, --monitor <m>", "The window opens on that workspace or monitor."),
        CommandOption("--width <f>, --size <w>,<h>", "A column width, or a size (fractions of the work area)."),
        CommandOption("--layout <kind>", "The layout kind of the rule."),
    ],
]
