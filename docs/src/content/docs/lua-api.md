---
title: "Lua API"
description: "wm.config, wm.bind, wm.on, wm.dispatch, wm.query and the rest, with editor support."
group: Reference
order: 2
---
`wm.config`, `wm.bind`, `wm.remap`, `wm.shortcuts`, `wm.mode`, `wm.gesture`, `wm.rule`, `wm.workspace`, `wm.layout`, `wm.profile`, `wm.expand`, `wm.on`, `wm.dispatch`, `wm.query`,
`wm.exec`, `wm.spawn`, `wm.every`, `wm.press`, `wm.date`, `wm.log` and `wm.version`. `wm.bar` and `wm.ui` are in [Bar](/docs/bar); `wm.theme` is in [Themes](/docs/bar#themes).

- `wm.dispatch(command [, { window = id or selector }])` runs a command. It returns stdout, or `nil, stderr` when the command failed.
- `wm.query(kind)` returns a Lua table.
  - Kinds: `windows`, `focused`, `workspaces`, `monitors`, `monitor` (the focused monitor), `memory`, `keyboards`,
    `volume`, `tray` (the [menu bar icons](/docs/bar#tray)) and `menubar` (the [workspace indicator](/docs/bar#workspace-indicator)).
  - A monitor has `id`, `name`, `index` (1 is the leftmost), `role` (`main`, `secondary`, `tertiary`), `main`, `workspace`, `special`, `focused`, `frame` and `work_area`.
  - `wm list monitors` shows the same. `wm list monitors --focused` shows only the focused monitor. Add `--json` for scripts.
  - The `monitor_changed` event has the `monitor` id, its `name` and its `workspace`. A config can react to the monitor in use:

  ```lua
  wm.on("monitor_changed", function(e)
    if e.name:find("LG") then wm.dispatch("layout set scrolling") else wm.dispatch("layout set tiling") end
  end)
  local here = wm.query("monitor")   -- the focused monitor: here.name, here.index, here.role
  ```
- Events: `window_open`, `window_close`, `window_focus`, `window_title`, `window_floating`, `window_fullscreen`,
  `window_moved`, `window_swallow`, `window_unswallow`, `window_urgent`, `group_changed`, `workspace_changed`, `special_changed`, `monitor_changed`, `displays_changed`, `layout_changed`, `mode_changed`, `menubar_changed`,
  `session_open`, `session_done`, `app_launched`, `app_terminated`, `front_app_changed`, `system_woke`, `volume_changed`, `tiling_paused`, `tiling_resumed` and `config_reloaded`. `wm.on(event, [filter,] handler)` takes an optional table of fields that must match.
- `menubar_changed` has `text`, the text of the menu bar icon. `wm.query("menubar")` gives it in pieces of `{ text, current }`: see [Workspace indicator](/docs/bar#workspace-indicator).
- `app_launched`, `app_terminated` and `front_app_changed` are about apps with a Dock icon. Their fields are `app` (the bundle id), `name` and `pid`. `system_woke`, `tiling_paused` and `tiling_resumed` have no fields. `volume_changed` has `volume` (0 to 100) and `muted`; `wm.query("volume")` gives the same, or `nil` for a device without a volume.
- `idle` and `resume` follow the keyboard and the mouse, as hypridle does.
  - `wm.on("idle", { seconds = 300 }, handler)` runs once when there has been no input for 300 seconds.
  - `wm.on("resume", handler)` runs when input comes back after an `idle`.
  - `idle` needs the `seconds` filter, from 1 to 604800. A config can have several.
  - The events are `{ seconds }` and `{ idle }` (the idle seconds at the last reading before the input).
  - wm reads the idle time every few seconds, so an event can be late by that much.
  - Input that a program posts as an event (`wm key send`, a keyboard remapper) may count as activity like a real key.
  - Nothing is read while the Mac sleeps or is locked.

  ```lua
  wm.on("idle", { seconds = 600 }, function() wm.exec("pmset displaysleepnow") end)
  wm.on("resume", function() wm.exec("open -g raycast://extensions/raycast/confetti") end)
  ```
- `wm.exec(command [, options])` runs a shell command and returns nothing. It does not wait for the command and it drops its output.
  - wm runs it as `/bin/zsh -c "<command>"`, which does not read `.zshrc`. Use absolute paths (`/opt/homebrew/bin/htop`). `$HOME` and `$(...)` work.
  - A folder such as `/Applications/Foo.app` is not a command. Use `open -a Foo`, or the program inside it (`/Applications/Foo.app/Contents/MacOS/foo`).
  - A command that cannot start is in `wm logs` (source `exec`).

  ```lua
  wm.bind("alt-t", function() wm.exec("open -a Terminal") end)
  wm.bind("alt-shift-t", "exec open -a Terminal")      -- the same, as a command string
  ```

  `options` make a one-shot rule for the window that the command opens: `float`, `workspace`, `layout`, `size`, `center`,
  `maximize`, `width`, `monitor`, `focus` and `run`, as in [`wm.rule`](/docs/config). Two more keys say how to find the window:
  - `timeout`: seconds to wait, 1 to 600, default 15.
  - `app`: a bundle id or name.

  A window is found by process first, so the options reach a program that the command starts itself. For `open -a Notes`, or an app that gives the work to a copy that already runs, add `app`. The first new window of that app within the timeout takes the options.

  ```lua
  wm.bind("alt-n", function()
    wm.exec("open -a Notes", { app = "Notes", float = true, center = true, size = { 0.5, 0.6 } })
  end)
  ```

  - An option that does not exist is an error in the log. So is `timeout` or `app` without an action.
  - Options that nothing used expire after the timeout. `wm logs` says so (source `exec`, at debug level).

  To give the new window options (a workspace, a size, floating), use the `exec` command of wm through `wm.dispatch`.
  The options are `--float`, `--tile`, `--center`, `--maximize`, `--no-focus`, `--workspace <n>`, `--monitor <m>`,
  `--width <fraction>`, `--size <w>,<h>` and `--layout <name>`. They go before `--`. They add to the `wm.rule` rules.

  ```lua
  wm.dispatch("exec --float --center --size 0.5,0.5 -- /Applications/kitty.app/Contents/MacOS/kitty -e htop")
  ```
- `wm.spawn(command, handler)` runs a shell command like `wm.exec` does, and calls `handler(output, status)` when it ends.
  A command that runs longer than 10 seconds is stopped.
- `wm.date(format, time)` gives a time (seconds, as `os.time()` gives them; default now) as text, in a format of
  [date-fns](https://date-fns.org/docs/format): all its tokens, as `EEE d MMM HH:mm`, `do MMMM`, `PPpp` or `'week' I`.
  As in Calendr, `HH:mm@GMT-5` (or `@UTC+5:30`, or `@America/New_York`, which follows its daylight saving time) shows the
  text before the `@`, up to a space, at that zone: `wm.date("HH:mm | HH:mm@GMT-5 'work'")` gives `14:59 | 12:59 work`.
  An unknown zone is an error. Names of days and months are in the language of macOS.
- `wm.every(seconds, handler)` runs `handler` every 0.1 to 86400 seconds. It returns a timer; `timer.cancel()` stops it.
  A config reload stops all timers.

  ```lua
  wm.every(60, function()
    wm.spawn("pmset -g batt", function(output) wm.log(output) end)
  end)
  ```
- `wm.layout(name, fn)` makes a layout: `fn(ctx)` returns one cell `{ x, y, width, height }` for each window. See
  [Your own layout](/docs/layouts#your-own-layout).
- `wm.expand(trigger, replace [, options])` puts `replace` in the place of a trigger that you type. `replace` is text or a
  function. See [Text expansion](/docs/expand).
- `wm.bind(keys, action [, options])` takes a chord (`"alt-h"`), a [sequence](/docs/config#sequences) (`"ctrl-p>h"`) or a
  [double tap](/docs/config#double-tap) of a modifier (`"alt-alt"`).
- `wm.shortcuts()` binds the `[[shortcut]]` entries of `shortcuts.toml`, the file that the Shortcuts page of the Settings window writes. See
  [shortcuts.toml](/docs/config#shortcutstoml). A `wm.bind` for the same keys after the call replaces the shortcut.
- `wm.press(key)` types a key now (`"play"`, `"cmd-shift-4"`). `wm.remap(chord, key)` makes a chord type another key. See
  [The hyper key, remaps and typing keys](/docs/config).
- Where each function works:
  - Only while the config file loads (not inside a bind or an event handler): `wm.config`, `wm.bind`, `wm.remap`, `wm.shortcuts`, `wm.mode`, `wm.gesture`, `wm.rule`, `wm.workspace`, `wm.layout`, `wm.profile`, `wm.expand` and `wm.bar`.
  - Everywhere: `wm.dispatch`, `wm.exec`, `wm.spawn`, `wm.every`, `wm.press`, `wm.date`, `wm.query`, `wm.log` and `wm.on`. In the function of a `wm.layout`, only `wm.date` and `wm.log`.
- A function bind or handler runs on its own thread, so a slow one never blocks the keyboard. One that runs longer than 2 seconds is stopped. The function of a `wm.layout` has 50 milliseconds.
- `wm.log` writes to `wm logs`. A script that fails writes there too (source `lua`).
- The config folder is on Lua's `package.path`, so a long config can be split in files. `require("hyper")` loads `hyper.lua` that sits next to `init.lua`.
- A change to `init.lua` reloads the config. After a change in a module, run `wm daemon reload`.

## Editor support

`init.lua` gets completion, hover help and warnings in any editor that runs
[lua-language-server](https://luals.github.io/) (LuaLS): VS Code with the Lua extension, Neovim with `lua_ls`, Helix, Zed
and others.

- The server reads the type stubs in `types/wm.lua`.
- They describe the whole API: config keys with defaults and ranges, enum values, command strings, bind options, rule fields, event fields and the tables that `wm.query` returns.
- wm never loads this file. It exists for the editor.

`build-app.sh` puts the stubs inside the app, so you do not need this repository to use them. One command sets everything up:

```sh
wm lsp            # shows the folder of the stubs and the .luarc.json that LuaLS needs
wm lsp --write    # saves it next to your config, as ~/.config/wm/.luarc.json
```

- `--write` stops if a `.luarc.json` is already there.
- Use `--force` to replace it, or add the printed folder to the `workspace.library` list of your file by hand.

This is what the file looks like:

```json
{
  "diagnostics.neededFileStatus": { "missing-fields": "Any", "undefined-field": "Any" },
  "runtime.version": "Lua 5.4",
  "workspace.library": ["/Applications/wm.app/Contents/Resources/types"]
}
```

Open `init.lua` and the editor does the rest. LuaLS finds the file because it sits in the folder of `init.lua`.

- If you move `wm.app`, run `wm lsp --write --force` again. The path of the stubs changes.
- If you work on wm itself, you can point `workspace.library` at the `types` folder of the repository instead.

`wm lsp --write` also writes a `.taplo.toml` next to your config. It points [Taplo](https://taplo.tamasfe.dev/) (the
TOML server of the "Even Better TOML" extension) at `types/shortcuts.schema.json`. Then `shortcuts.toml` gets completion, hover help and a warning for:

- an unknown key;
- a missing `keys`;
- a shortcut that has both `action` and `remap` (or neither).

If a `.taplo.toml` is already there, the command prints the rule to add instead of replacing the file, unless you use `--force`. `--force` replaces both `.luarc.json` and `.taplo.toml`. See [shortcuts.toml](/docs/config).

`wm.shortcuts()` has a stub too, so LuaLS completes it and shows its help.

Examples of what you get:

- Completion for `wm.config { ... }` keys and values (`layout = "` offers `scrolling` and `tiling`).
- Completion for the command strings of `wm.bind`, the fields of `wm.rule`, and the event names of `wm.on` with the fields of each event.
- A warning for a wrong value (`tab_indicator = { position = "middle" }`) or a wrong event name.
- No warning for an unknown key inside a table (`gaps = { outr = 1 }`). wm still rejects it when the config loads.

A test keeps the stubs in step with the API. It fails when a `wm` function or a top-level config key has no stub.
