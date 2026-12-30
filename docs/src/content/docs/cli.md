---
title: "Command line"
description: "The wm CLI: commands, output, choosing a window, scripting, logs and wm:// URLs."
group: Reference
order: 1
---
- `wm help` lists every command, with examples, global options, exit codes and environment variables. `wm help <command>` shows one command with its options and an example; `wm help window` lists a group.
- The same words work in `wm.bind`, in Lua (`wm.dispatch`) and in `wm://` URLs.

```
FOCUS AND MOVE   focus <dir> | focus back | focus next|prev | focus window <id> | focus monitor <monitor> | focus layer
                 focus app <name> [--launch] | focus urgent | focus urgent-or-last
                 focus column <first|last|n> | focus stack <first|last|n> | focus tab <next|prev|1-9> | focus strip <horizontal|vertical|other>
                 move <dir> [points] [--wrap] | swap <dir> [--wrap] | resize <width|height|smart|left|right|up|down> <+n|-n>
                 resize dir <left|right|up|down> <n>
WINDOWS          window close | kill | float [on|off] | center | fullscreen | native-fullscreen | maximize | pseudo | raise-floating | rescue | center-all
                 window snap <left|right|top|bottom|top-left|top-right|bottom-left|bottom-right|top-center|bottom-center|center> | sticky
                 window place <pattern> <n> | move-to <x> <y>
                 window minimize | swipe <left|right|up|down> | group <next|prev> | ungroup
                 window mark <name> | unmark [name] | remember [--title] | forget [--title]
                 window on-top [on|off|toggle] | layer <n|none>
                 window pip [on|off|toggle] [--corner=<corner>] [--all]
                 window private [on|off|toggle]
                 window send workspace <name> | monitor <monitor> | strip <horizontal|vertical>
                 window card [open|close|toggle]
                 window send-tab workspace <name> [--follow] | app send <app> workspace <name> [--follow] | app kill <app>
                 group new <name> | add <name> | remove | rename <old> <new> | delete <name> | focus <name|next|prev>
WORKSPACES       workspace <name|back|next|prev|empty> | workspace special [name] [--next|--prev] | workspace swap <name>
                 workspace move monitor <monitor> | workspace float-all [off|pattern]
                 workspace all <layout>
                 workspaces balance [count]
LAYOUT           layout set <scrolling|tiling|master|monocle|grid|floating|your own> | layout set toggle <layout> <layout> ... | balance | rotate | flip | tile | preselect <dir>
                 layout <undo|redo> [workspace]
                 layout split <toggle|swap|root|ratio> | column <width|match|expand|center|center-visible>
                 layout stack <join|leave|tabs|equalize|height> | column move <first|last|n>
                 layout master <promote|count|ratio|orientation> | layout strip <orientation|side>
PAUSE            pause [toggle] | resume
INTERFACE        settings [general|layout|appearance|animations|mouse|rules|workspaces|shortcuts] | sidebar [open|close|toggle] | switcher | overview [open|close|toggle|spread] | palette [windows|apps|tabs|commands|menu|clipboard|reset|clear] | choose [--prompt=<text>] | cheatsheet [tui|gui|cli] | menu [apple|wm] | mode <name|back> | pointer <window|monitor> | zen [on|off]
                 hints [all|window] [open|close|toggle] [--wait] | scroll [open|close|toggle] | select [open|close|toggle] | jump [open|close|toggle] [--swap] [--close]
                 exec [options] <command> | batch <commands> | set <key> <value> | animations [on|off] [kind] [--json] | expand [on|off|toggle] | expand list [--json] | expand search | expand run <trigger> | menubar set <text> | menubar reset | volume <0-100|mute|unmute|toggle> | theme [list | set <name|none> | pick] | bar set <id> <key=value> ... | bar press <id> ... [--at x] [url] | bar trigger <event> [key=value ...] | notify [--type=wm|native] [--seconds=n] <text> | key send <chord> | key press <chord>
INSPECT          doctor [--json] | doctor show | doctor fix [--dry-run] [--json] [--show] | pick [--json] | list [windows|workspaces|monitors|keyboards|memory|binds] | query [what] | subscribe [--snapshot] [event ...] | logs [-n count] [-f] [-o otel|json]
MEMORY           memory list | forget <app> [--title=<text>] [--all] | clear
SESSIONS         session save <name> | open <name> [--no-launch] | list [--json] | delete <name>
DAEMON           daemon start | stop | status | reload | version
EDITOR           lsp [--write] [--force]
CONFIG           init [template] [--mod=<alt|cmd|ctrl|hyper>] [--lua] [--force]
                 migrate espanso [folder] [--dry-run] [--force]
                 config check [path] | config show [--json] | config get <key> [--json] | config set <key> <value> | config reset <key> | config path
                 rules list [--json] | rules add --app <app> [--title <re>] [--workspace <w>] [--float] [--tile] ... | rules remove <number> | rules remove --app <app>
                 workspaces list [--json] | workspaces assign <name> <monitor> | workspaces launch <name> <app>... [--clear] | workspaces clear <name>
SHELL            completion <zsh|bash>
AGENTS           skills
```

Options for every command:

| Option | Effect |
|---|---|
| `--window <w>` | acts on that window (see [Choosing a window](#choosing-a-window)) |
| `--json` | prints JSON (`list`, `memory list`, `daemon status`, `animations`, `doctor`, `pick`) |
| `-v`, `--verbose` | prints the state after the command |
| `-h`, `--help` | shows help |

- `wm doctor` checks the config, `shortcuts.toml`, the daemon, Accessibility, the key tap, Screen Recording, the login item, the menu bar icon, the menu bar icons of other apps that macOS hides, other copies of wm.app and other window managers. It prints a hint for each check that is not ok and exits with 1 when one failed.
- `wm doctor show` opens the Doctor page of the [Settings window](/docs/config#the-settings-window), the same as `wm settings doctor`.
- `wm doctor fix` repairs what it can by itself, then prints what is left for you. `wm doctor fix --dry-run` says what it would do and changes nothing (`--json` for scripts). See [Troubleshooting](/docs/troubleshooting#wm-doctor-fix).
- `wm config check [path]` loads a config file in a new Lua state without applying it. It runs no program and changes no file (`os.execute`, `io.popen`, writes, native modules, compiled Lua and most of `debug` are off), so a config from someone else is safe to check. It can still read files and print to the terminal. It prints the first error with its line, and a `warn:` line for each bind that `init.lua` and `shortcuts.toml` both make. Inside it, `wm.exec` and `wm.dispatch` do nothing and `wm.query` finds nothing.
- `wm window send-tab workspace <name>` presses "Move Tab to New Window" in the menus of the app (Safari, Finder, Terminal, Ghostty, Chrome and other apps with native tabs), and the window that opens goes to the workspace; the view stays where it is, unless `--follow` shows the workspace and focuses the window. A window with one tab, or an app with no such menu item, goes whole, as `window send workspace` does. `wm app send <app> workspace <name>` sends every window of an app (its name or its bundle id) and keeps the view too; `layout undo` takes it back.
- `wm config show`, `get`, `set`, `reset` and `path` read and write [`settings.toml`](/docs/config#settingstoml). `set` checks the value like `init.lua` does and keeps the comments of the file; when `init.lua` sets the same key it says so, as `init.lua` wins. `show` lists every setting that a file sets, with the file; a setting that no file sets is at its default and is not listed. `get` exits with 1 for such a setting. A key is a path (`gaps.inner`); a value is `true`, a number, a list (`0.3,0.5` or `["a", "b"]`) or text.
- `wm rules add` saves a window rule in `settings.toml`: a match (`--app`, `--title`, `--role`, `--subrole`, `--identifier`) and an action (`--workspace`, `--float`, `--tile`, `--layout`, `--monitor`, `--center`, `--maximize`, `--focus`, `--no-focus`, `--width`, `--size`). A rule with the same match changes in place. `rules list` numbers the rules of the file, and `rules remove` takes that number, or `--app`. The rules of `init.lua` are not listed.
- `wm workspaces assign <name> <monitor>` saves the monitor of a workspace, `launch` the apps that start with it, and `clear` removes the workspace from `settings.toml`. `wm workspaces balance` is another command: it moves windows.
- `wm skills` prints a `SKILL.md` that teaches an AI agent to use wm, built from the same table as `wm help`: `mkdir -p ~/.claude/skills/wm && wm skills > ~/.claude/skills/wm/SKILL.md`.
- `wm daemon reload` loads the config again. When the running wm is another build than this `wm`, it stops it and starts the new one instead, then prints `wm restarted: <old> -> <new>`. Versions after 1.2.5 do this by themselves after `brew upgrade wm`: the daemon sees that its files were replaced and restarts from the new build, so the command is only for loading the config. The upgrade from 1.2.5 or older stops the old wm instead (it cannot restart itself): `wm daemon start` once. The release is signed with the same certificate, so the permissions stay. `wm daemon start` on a stale wm says so and points to `reload`.
- `wm daemon stop` returns when wm has quit, after it has put the windows back, so `wm daemon stop && wm daemon start` restarts it. It fails when wm does not quit within 10 seconds. `wm daemon start` tries again for a few seconds when macOS cannot open wm yet.
- `wm migrate espanso` makes `expand.lua` from the YAML files of Espanso. See [Text expansion](/docs/expand#move-from-espanso).
- `doctor`, `config`, `migrate`, `rules`, `workspaces list|assign|launch|clear`, `lsp`, `init`, `skills` and `completion` need no daemon.

## Output

- A command that works prints nothing. Errors go to stderr with up to three lines: what went wrong, a `usage:` line and a `hint:`.
- Exit code 2: the command was used wrongly. Exit code 1: it could not run now (`wm daemon status || wm daemon start`).
- Commands that take `on` and `off` (`window float on`, `zen off`) set a state, so running them again changes nothing.
- Colors appear only on a terminal. `NO_COLOR` or `TERM=dumb` turns them off; `CLICOLOR_FORCE=1` turns them on in a pipe.

`wm subscribe` prints one JSON event per line until you stop it:

```sh
wm subscribe                                          # every event
wm subscribe --snapshot window_focus workspace_changed # the first line is the state of wm now
wm subscribe | jq -c 'select(.event == "window_focus") | .app'
```

Every line has an `event` field plus the fields that `wm.on` handlers get. With `--snapshot`, the first line is `{"event":"snapshot","mode":"main","state":<wm list --json>}`. An unknown event name is an error that lists the names.

**The socket.** `wm` is a client of a unix socket (mode 0600) named `wm.sock` in the temporary folder of your user (`getconf DARWIN_USER_TEMP_DIR`; `/tmp/wm.sock` when that fails). A message is a 4-byte big-endian length, then that many bytes of JSON. The request is `{"args":["focus","left"],"windowId":null,"windowSelector":null}` and the answer `{"exitCode":0,"stdout":"","stderr":""}`. After a `subscribe` request the connection stays open and the daemon writes one frame per event.

## Logs

The daemon writes `$XDG_STATE_HOME/wm/wm.log` (`~/.local/state/wm/wm.log` by default), one JSON record per line, and its stderr. `WM_LOG_LEVEL` (`debug`, `info`, `warn`, `error`) sets the lowest level that goes to the file; the default is `debug`. Window titles stay out of the log (it says how long a title is) unless `WM_LOG_LEVEL=debug` is set on purpose. At 5 MB the file becomes `wm.log.1`.

`wm logs` reads the file, so it works when the daemon is stopped.

| Option | Effect |
|---|---|
| `-n`, `--lines <count>` | the last records (default 100; `0` shows all) |
| `-f`, `--follow` | wait for new records |
| `-o`, `--output otel\|json` | text in the OpenTelemetry log model (default), or one JSON object per line (`time`, `level`, `message`, `source`) |

`source` is `lua`, `bar`, `permissions`, `config`, `exec`, `url`, `state`, `memory`, `login`, `daemon` or `window`. A `window` record says what wm did with a window that opened: workspace, floating or tiled, and which rule matched.

## Choosing a window

`--window` takes a window id or a selector:

| Selector | The window |
|---|---|
| `focused` | the focused one |
| `app:<name>` | of that app: bundle id or app name, case does not matter |
| `title:<regex>` | whose title matches the regular expression |
| `mark:<name>` | that has this mark (`window mark`) |
| `pid:<n>` | of that process |

With several matches the focused window wins, then the most recently used one on the focused workspace, then the lowest id. No match is an error. In Lua: `wm.dispatch("window close", { window = "app:Notes" })`.

## Scripting

- `wm batch 'workspace 2; layout set tiling'` runs commands in order and stops at the first error.
- `wm set gaps.inner 4` changes one config value until the next reload; lists are comma-separated (`wm set scrolling.presets 0.3,0.5,1`). `workspaces` and `url` only change in the config file.
- `wm key send cmd-shift-r --window app:OBS` types a key into an app in the background. Bind a chord to it for a global hotkey for that app.
- `wm exec --float --center --size 0.5,0.5 -- /path/to/program` makes a rule for the window the program opens. Options: `--float`, `--tile`, `--center`, `--maximize`, `--focus`, `--no-focus`, `--workspace`, `--monitor`, `--width`, `--size`, `--layout`. For `open -a Notes`, or an app that hands the work to a copy that already runs, add `--app Notes`. The options apply to the first window that opens within 15 seconds, or `--timeout <seconds>` (1 to 600). In Lua: `wm.exec(command, { float = true, app = "Notes" })`.

### Show a message

`wm notify <text>` shows a message of wm on the screen for 2 seconds, or for `--seconds=n`. `--type native` (`-t native`) sends a notification of macOS, which stays in Notification Center. The first one asks for permission; when it is refused, wm shows a message that says so. It needs `wm.app`: a `wmd` that you built and run by hand sends nothing. `--seconds` is only for the message of wm.

```sh
make && wm notify 'build done'
make || wm notify -t native 'build failed'
```

### Volume

`wm volume <0-100>`, `mute`, `unmute` and `toggle` show the volume panel of macOS, as the volume keys do. macOS shows that panel for its volume keys only, so wm presses one, and then sets the level that you asked for.

### Choose from a list

`wm choose` is a list picker for scripts, as `dmenu` is. It reads lines, shows them in the panel of the palette, and prints the one that you choose.

```sh
git branch --format='%(refname:short)' | wm choose --prompt='Switch to' | xargs git switch
```

- Typing filters the lines; the letters in order are enough (`fl` finds `feature/login`). Up, Down and Tab move, `Return` or a click chooses, `Escape` closes.
- When no line matches, `Return` prints the text that you typed, so a script can also take a new name.
- A tab in a line starts a dimmer detail. The whole line is printed, with the tab.
- The exit code is 1, with no output, when you close the panel without a choice.
- It takes up to 10,000 lines and 1 MB, and shows the first 1,000 that match. Blank lines are left out. A second `wm choose` closes the first.

To open it with a key, bind a script. This one connects to a host of your SSH config:

```sh
#!/bin/sh
# ~/.config/wm/ssh.sh
PATH="$PATH:/opt/homebrew/bin:$HOME/.local/bin"   # where `wm` is
host=$(awk '$1 == "Host" { print $2 }' ~/.ssh/config | wm choose --prompt='SSH to') || exit
open "ssh://$host"
```

```lua
wm.bind("alt-space>c", "exec sh ~/.config/wm/ssh.sh", { description = "SSH" })
```

A script that a bind starts has the short `PATH` of macOS, so it must add the folder of `wm`. Use `exec`, not `wm.spawn`, which stops a command after 10 seconds.

### End an app that does not answer

`wm window kill` ends the process of the focused window at once, as `kill -9` does. `wm app kill <app>` ends every process of an app by its name or bundle id, as `killall -9` does, also one without a window.

```lua
wm.bind("alt-ctrl-shift-q", "window kill", { description = "Force quit" })
```

The app is not asked and wm does not ask you: what was not saved is lost. All windows of the app close. Use `window close` for an app that answers.

## URL scheme

Format: `wm://<command>/<arg>...` or `wm://<command>?args=<url-encoded arguments>`.

```sh
open "wm://workspace/2"
open "wm://window/send/workspace/3?args=--stay"
open "wm://focus/app/Safari"
```

Any app or web page can open a `wm://` URL, so a URL may only run commands that act on wm itself.

- A URL runs only the commands that move the view, the focus and the layout: `focus`, `workspace`, `workspaces`, `layout`, `move`, `swap`, `resize`, `window`, `zen`, `overview`, `switcher`, `palette`, `menu`, `hints`, `scroll`, `jump`, `mode`, `cheatsheet`, `pointer`, `list`, `query`, `version`, `noop` and `settings` (it only opens the Settings window: `wm://settings/rules`). `window close`, `window kill`, `window send-tab` and `focus app ... --launch` are blocked too, because they close, end, start or press a menu of another app.
- Everything else is blocked, also inside a `batch`: `exec`, `key`, `daemon`, `session`, `set`, `config`, `rules`, `pause`, `resume`, `app`, `memory`, `notify`, `select`, `choose` and any command that a later version adds. To allow one on purpose: `url = { allow = { "exec", "window close" } }`.
- `?window=` takes an id, `focused`, `app:`, `mark:` or `pid:`. It does not take `title:`: that selector is a regular expression that runs on the main thread. Use `wm --window title:<regex>` on the command line.
