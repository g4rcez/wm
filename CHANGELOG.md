# Changelog

What changed for users in each release. `scripts/release.sh` publishes the section of a version as its release notes, and
refuses to release while `Unreleased` is empty.

## Unreleased

### Added

- **Double tap a modifier to run a command:** `wm.bind("alt-alt", "palette")`, or `shift-shift`, `ctrl-ctrl` and `cmd-cmd`. It can also start a
  sequence. See [Double tap](https://wm.garcez.dev/docs/config#double-tap).
- **Layers that stay open.** `wm.commands = { mode = "persistent", timeout = 0 }`, for all layers or for one in `layers`, keeps the keys
  after a prefix active until Escape or the prefix again. See [Sequences](https://wm.garcez.dev/docs/config#sequences).
- **Hold a key to repeat its command in a persistent layer.** `repeating = false` on the bind runs it once per press.
  See [Sequences](https://wm.garcez.dev/docs/config#sequences).
- **Workspaces as pills in the menu bar of macOS.** `menubar = { style = "pills" }` shows each workspace with the icons of its apps, moves
  when you change the workspace, and goes to the one that you click. See [Menu bar](https://wm.garcez.dev/docs/features#menu-bar).
- **A palette with favorites, filters and actions.** It also finds the apps that do not run, and remembers what you use. Cmd-K lists what
  a row can do, Shift-Cmd-F makes a favorite and Cmd-1 to Cmd-9 run them. New command: `palette forget`.
  See [Palette](https://wm.garcez.dev/docs/features#palette).
- **An editor for text expansions** in the Settings window, which saves in `match/wm.yml`.
  See [In the Settings window](https://wm.garcez.dev/docs/expand#in-the-settings-window).
- **An editor for shortcuts and layers** in the Settings window, which also lists the binds of `init.lua` and every command.
  See [The Settings window](https://wm.garcez.dev/docs/config#the-settings-window).
- **Go from emulated to native workspaces with one line.** Set `workspaces = "native"`: wm makes the desktops, moves the windows of each
  workspace to its desktop and shows the workspace that you were on. It works back to `"emulated"` too, and after a restart.
  See [Change from emulated to native](https://wm.garcez.dev/docs/config#change-from-emulated-to-native).
- **Native workspaces with a name need no `space` rule.** wm gives each one a desktop and remembers it.
  See [Native workspaces](https://wm.garcez.dev/docs/config#native-workspaces).

### Changed

- Setup and Doctor are pages of the Settings window, and Shortcuts is edited there. The wm menu has only **Settings…** for them.
- The palette is always dark, with the accent color of macOS. A click selects a row and a double click runs it; the pointer alone no longer
  selects.

### Fixed

- **Native workspaces make their desktops on macOS 26 and older**, with the + button of Mission Control. Before, a workspace without a
  desktop was an error there.
- Native workspaces keep their desktops when macOS rearranges them by recent use.
- A switch between native workspaces is one slide. Going from workspace 1 to 8 no longer shows workspaces 2 to 7 on the way.
  The columns that wait past the edge in the scrolling layout stay out of the slide, also when you swipe on the trackpad. When an app
  (such as a remote desktop) turns the shortcuts of macOS off, the screen goes dark until the switch arrives.
- After a restart in native mode, wm knows the windows of every desktop at once, with their layout, floating state and marks. Before, it
  knew a window only after you went to its desktop.
- A second display no longer takes a workspace of another desktop when *Displays have separate Spaces* is off.
- A switch between native workspaces is no longer dropped now and then, which left the focus behind or skipped the last of several quick
  switches.
- `window center` centers a window that you or its app moved or resized since wm last placed it, and one whose app keeps its own size.
  The other commands that move a floating window (`snap`, `place`, `move-to`, `move`, `resize`) start from its real place too.
- An imported match file outside the config folder is loaded again when you save it.
- `wm config check` and `wm doctor` say how many text expansions the config has, so a YAML file that wm does not read is easy to see.
- `wm config show` and the Settings window know the values that `wm.commands = ...` sets.

## 1.7.0 - 2026-12-29

### Added

- **Text expansion in YAML.** wm reads the match files of Espanso from `~/.config/wm/match/`, with `matches`, `global_vars`, `imports` and
  packages, next to the matches of `wm.expand`. See [YAML files](https://wm.garcez.dev/docs/expand#yaml-files).
- **Placeholders of Raycast and VS Code in text expansion**, in Lua and in YAML: `{clipboard | trim}`, `{date offset=+1d}`,
  `{argument name="tone"}`, `$CLIPBOARD`, `${1:name}`. `prefix` and `body` take a whole VS Code snippet, with `$1` and `$0`. A known
  name such as `{date}` in the text of a match is a placeholder now: write `\{date}` for the text itself.
  See [Placeholders](https://wm.garcez.dev/docs/expand#placeholders).
- **`wm notify --type native`** (`-t native`) sends a notification of macOS in place of the message on the screen.
  See [Show a message](https://wm.garcez.dev/docs/cli#show-a-message).
- **A new Settings window.** A search field finds a setting of any page, Back and Forward go through the pages, and the Shortcuts page lists
  the binds of `shortcuts.toml`. See [The Settings window](https://wm.garcez.dev/docs/config#the-settings-window).
- **`wm volume` shows the volume panel of macOS**, as the volume keys do. See [Volume](https://wm.garcez.dev/docs/cli#volume).
- **`wm choose`, a list picker for scripts.** `git branch | wm choose` shows the lines in the panel of the palette, and prints the one that
  you choose, as `dmenu` does. See [Choose from a list](https://wm.garcez.dev/docs/cli#choose-from-a-list).
- **The overview opens apps.** Type the name of an app without a window, choose the workspace with Up and Down, and Return opens it there.
  The overview now also opens when there are no windows. See [Switcher](https://wm.garcez.dev/docs/features#switcher).
- **`window kill` and `app kill <app>`** end an app that does not answer, as `kill -9` and `killall -9` do. What was not saved is lost.
  See [End an app that does not answer](https://wm.garcez.dev/docs/cli#end-an-app-that-does-not-answer).
- **Colors for other apps.** `theme = { apps = { "ghostty", "kitty", "tmux", "neovim" } }` gives them the colors of `wm theme`, and
  `theme.templates` does it for any other app with a file of yours. See [Colors for other apps](https://wm.garcez.dev/docs/bar#colors-for-other-apps).
- **Apps that take every key.** No bind or remap runs while an app of `passthrough.apps` is in front, such as a virtual machine, except the
  chords of `passthrough.keep`. See [Apps that take every key](https://wm.garcez.dev/docs/config#apps-that-take-every-key).
- **The palette finds copied texts (`;`), and does sums.** The clipboard history is off until you set
  `palette = { clipboard_history = true }`. New commands: `palette clipboard` and `palette clear`.
  See [Palette](https://wm.garcez.dev/docs/features#palette).
- **Private windows.** `window private` hides a window while you share or record your display: you still see it and use it, and the others
  see what is behind it, as if the window did not exist.
  See [Private windows](https://wm.garcez.dev/docs/features#private-windows).
- **`overview spread`** shows every window of every workspace in one grid, with a label to type for each.
  See [Switcher](https://wm.garcez.dev/docs/features#switcher).
- **`workspace special <name> --next`** and `--prev` show the windows of a special workspace one at a time.
  See [One window at a time](https://wm.garcez.dev/docs/layouts#one-window-at-a-time).
- **Windows on top.** `window on-top` keeps a window above all others, on every workspace and at the same place. `window layer <n>`
  stacks several: 0 is the front. See [Windows on top](https://wm.garcez.dev/docs/layouts#windows-on-top).
- **`workspace swap <name>`** exchanges the windows of two workspaces, with their layouts.
  See [Swap two workspaces](https://wm.garcez.dev/docs/layouts#swap-two-workspaces).
- **`layout set toggle <layout> <layout> ...`** goes through the layouts that you name.
  See [Choosing a layout](https://wm.garcez.dev/docs/layouts#choosing-a-layout).

### Removed

- **The calendar.** `wm calendar` is gone, and wm does not ask for access to Calendar. A click on the clock of the bar opens Notification
  Center. A `clock` with `calendar = false` still loads.

### Fixed

- **Binds and remaps work in `wm menu`.** They stopped 2 seconds after the menu opened.
- **`%z` in a date of text expansion follows `tz`.** It gave the offset of the time zone of the Mac.
- **An app opens on the workspace that you ask for.** `wm exec --workspace` and `window send-tab` lost to the workspace where the app
  had been open less than 5 minutes before, and to `window remember`.
- **A floating window keeps the size from the mouse.** Without a window border, the next `move` or `resize` command used the size from
  before the mouse resized it.

## 1.6.0 - 2026-12-24

### Added

- **Text expansion.** Type a trigger and wm puts text in its place, in any app. `wm.expand(";mail", "me@example.com")` in Lua takes
  text or a function. A trigger can be a regular expression, and a match can run shell commands and scripts, ask with a form or a
  list, and use dates and the clipboard. New commands: `wm expand`, `expand list`, `expand search` and `expand run`.
  See [Text expansion](https://wm.garcez.dev/docs/expand).
- **`wm migrate espanso`** turns the YAML files of Espanso into `expand.lua`, with packages, imports, global variables and options.
  See [Text expansion](https://wm.garcez.dev/docs/expand#move-from-espanso).

### Changed

- **`layout stack tabs` makes tabs from two columns in the scrolling layout.** On a column with one window it takes in the column
  before it, or the next one. Before, nothing showed until another window joined the column.
  See [Tab groups](https://wm.garcez.dev/docs/layouts#tab-groups).

### Fixed

- **Maximized windows can be grouped.** They stay maximized as tabs, in scrolling and in tiling, and maximize is for the whole group.
  Before, `focus tab` and the tab indicator did not work in a maximized column, and grouping ended the maximize in tiling.
  See [Tab groups](https://wm.garcez.dev/docs/layouts#tab-groups).
- **The first window of an app that has just started is always seen.** An app that was slow to answer at its start was asked only
  once, so its windows stayed out of the layout until something else changed.

## 1.5.0 - 2026-12-22

### Added

- **Tab groups in the tiling layout**: several windows share one tile, and one shows. `layout stack join <side>` makes the window a
  tab of the tile on that side, `layout stack leave <side>` gives it its own tile again, and `layout stack tabs` groups a tile with
  the tiles that share its split, or splits the group. `tab_indicator` shows the tabs. Moving, resizing, rotating, balancing and
  tile patterns see a group as one tile. See [Tab groups](https://wm.garcez.dev/docs/layouts#tab-groups).
- **`focus tab <next|prev|1-9>`** goes to another tab, in a tab group of tiling and in a tabbed column of scrolling.
  See [Tab groups](https://wm.garcez.dev/docs/layouts#tab-groups).
- **Layouts written in Lua**: `wm.layout("columns", function(ctx) ... end)` returns one cell for each window, and the name works in
  `wm.config`, `wm.workspace`, `wm.rule`, `layout set` and `exec --layout`. `layout master count` and `ratio` change two numbers that the
  function gets. It runs in the background with a limit of 50 milliseconds, so it never blocks wm. An older wm cannot read a saved
  state that has such a layout: it keeps a copy and starts with a fresh layout.
  See [Your own layout](https://wm.garcez.dev/docs/layouts#your-own-layout).

### Changed

- **`layout stack` says when it cannot work.** In a layout without stacks or tabs (master, monocle, grid) it now fails with a
  message; before, it answered ok and did nothing. In tiling, `equalize` and `height` fail
  too, and `join`, `leave` and `tabs` fail when there is nothing to join, leave or group.
- The `omarchy` template binds the group keys with a number to `focus tab`, so they work in its tiling layout.

### Fixed

- **`wm config check` keeps its promise for a config from someone else.** A config could still write files during the check, with
  `io.output` or through `debug`, and load a native module with its own `package.cpath`. All of it is off now, and so is compiled
  Lua. If you checked a config that you do not trust with an earlier version, look at what it does.
- **`wm.date` with a number that is no date is an error.** `0/0` or a very large number stopped wm.
- **A config that breaks the `wm` table no longer stops wm**, as `wm.ui = nil` did.
- **A damaged state file no longer stops wm at its start** when it names a window twice.

## 1.4.0 - 2026-12-22

### Added

- **`hints.scroll_border_width`** sets the width of the border in scroll mode, 1 to 20 points (default 3).
  See [Hints](https://wm.garcez.dev/docs/features#hints).

### Changed

- **The border of scroll mode has your accent color**: `appearance.accent`, else the accent of the theme. Before, it took the blue
  of the theme. `hints.area` still sets another color. See [Hints](https://wm.garcez.dev/docs/features#hints).
- **Scroll mode shows only a border around the active area.** The blue tint over its content is gone, so the text stays easy to
  read.

### Fixed

- **`wm select` no longer starts a word on the last letter of the word before it**, in a window that it reads from a picture.

## 1.3.1 - 2026-12-20

### Fixed

- **The window card keeps its side padding.** The row of workspace buttons touched the left and right edges of the card.

## 1.3.0 - 2026-12-20

### Added

- **`settings.toml`: settings, window rules and workspaces saved as data.** wm loads the file from the config folder with no
  line in `init.lua`, and again when you save it. It holds the keys of `wm.config`, `[[rule]]` (a `wm.rule`) and
  `[[workspace]]` (a `wm.workspace`). `init.lua` wins over the file: its `wm.config` keys replace the ones of the file, its
  rules come first and its workspaces are not changed. An error names the file and the line.
  See [settings.toml](https://wm.garcez.dev/docs/config#settingstoml).
- **Settings window** (**Settings…** in the wm menu, ⌘, or `wm settings [page]`, `wm://settings/<page>`). It changes the
  settings of `wm.config` with switches, sliders and pickers (General, Layout, Appearance, Animations, Mouse & Trackpad), the
  rules on cards (drag an app onto a workspace or onto Floating), and the monitor, layout and `launch` apps of each workspace.
  Each change is saved at once in `settings.toml`. A setting that `init.lua` sets has a lock.
  See [The Settings window](https://wm.garcez.dev/docs/config#the-settings-window).
- **`wm config show|get|set|reset|path`** read and write that file, and check the value like `init.lua` does. They keep the
  comments, and say when `init.lua` sets the same key. `wm set` still lasts until the next reload only.
  See [settings.toml](https://wm.garcez.dev/docs/config#settingstoml).
- **`wm rules list|add|remove`** and **`wm workspaces list|assign|launch|clear`** edit the rules and workspaces of the file.
  See [settings.toml](https://wm.garcez.dev/docs/config#settingstoml).
- **`wm window card`** dims the window under the pointer and shows a card with the keys that act on it: a digit sends it to a
  workspace, `+` to an empty one, `f` floats it, `s` makes it sticky, `m` maximizes it, `p` shows it as a picture and an arrow
  swaps it. `card = { hold = "alt-shift" }` opens it when you hold those modifiers alone.
  See [Window card](https://wm.garcez.dev/docs/features#window-card).
- **Workspace HUD (`hud`).** A card on the monitor that changes workspace, with the name of the workspace and the icons of its
  apps, or a small picture of the layout (`style = "layout"`). Off by default. A right click on an icon floats or tiles the app,
  or makes it always open on that workspace, as a rule in `settings.toml`.
  See [Workspace HUD](https://wm.garcez.dev/docs/features#workspace-hud).
- **`wm window send-tab workspace <name>`** moves the active tab of a window (Safari, Finder, Terminal, Ghostty, Chrome and
  other apps with native tabs) to a workspace, as a window of its own. **`wm app send <app> workspace <name>`** moves every
  window of an app. Both keep the view where it is; `--follow` shows the workspace.
  See [Command line](https://wm.garcez.dev/docs/cli).
- **`wm pause` and `wm resume`** stop and start tiling. The windows stay where they are, the windows that wm hid come back on
  screen, and `wm resume` puts everything back. The menu bar icon shows `paused`, and its menu has Pause Tiling and Resume
  Tiling. **`pause_on_builtin_display`** pauses wm by itself while only the laptop screen is connected. New events:
  `tiling_paused` and `tiling_resumed`. See [Pause](https://wm.garcez.dev/docs/features#pause).
- **`launch` for a workspace** (`wm.workspace("3", { launch = { "Slack" } })`): the apps that do not run start when wm starts, and
  their first window opens on that workspace without taking the focus.
  See [Workspace rules](https://wm.garcez.dev/docs/config#workspace-rules).

## 1.2.7 - 2026-12-15

### Fixed

- **Fullscreen in a browser (a video, `requestFullscreen`) no longer gets pulled back under the menu bar.** An app that goes
  fullscreen sets its window to the whole display a moment before it says that it is fullscreen. wm took that window for a tile
  that had moved and wrote its tile frame back, in the middle of the animation. wm now leaves a window alone while it covers a
  whole display and wm did not put it there, looks again a few times, and keeps managing the window as before once it is not
  fullscreen. A window that stays over the whole display without going fullscreen is left as its app has it.
- **A new window no longer floats for good because of the first title it had.** An app often draws a window before it sets the
  final title, and a rule that looks at the title (the default rules for browser popups, for one) was matched once, on that first
  title. A rule that looks at the title is now matched again when the title changes in the first 2 seconds: a window that floated
  on a first title tiles when the title settles, and a popup that opened with no title floats. A window that you floated or tiled
  yourself in between is left alone.
- **A window that comes back after its app restarts no longer floats because another window did.** It took the workspace and the
  floating state of any closed window of the app, a popup included. It now takes the workspace of that window, and its floating
  state and frame only when the title is the same.
- **`make publish` no longer stops when `CHANGELOG.md` has no entry for the release.** It drafts the entries from the commits
  since the latest tag, commits them and goes on. `make publish DRY_RUN=1` shows the draft and writes nothing.

## 1.2.6 - 2026-12-15

### Added

- **`wm select` takes `Cmd+V` in the search.** The text of the clipboard goes to the end of the search and the screen is searched for
  it, at once. New lines, tabs and runs of spaces in the pasted text become one space, so a text that was copied from a few lines
  is found across them, and the search is cut at 200 characters. Before, `Cmd+V` ended the mode.
  See [Hints](https://wm.garcez.dev/docs/features#hints).

### Fixed

- **`brew upgrade` no longer freezes the keyboard and the mouse clicks.** wm listens with event taps, and macOS holds every key and
  click for them. `brew upgrade` replaced the files of wm while the old wm still ran, and on a Mac where wm ran from Homebrew, keys
  and clicks stopped (the pointer still moved) until wm was killed. Now the upgrade stops a running wm of an older version before it
  touches any file, so nothing has to be done before the upgrade. Homebrew cannot start an app, so run `wm daemon start` once
  after that upgrade. From then on wm looks at its own program once a second: when an upgrade or a reinstall replaces it or
  removes it, wm lets go of the keys at once and starts the new version by itself.
- **A stuck wm can no longer hold the keyboard and the mouse of the Mac for long.** A thread of its own now checks the main thread
  of wm twice a second. When the main thread does not answer for two seconds, or the Accessibility permission is gone, it switches
  the event taps off, so the keys and clicks reach the apps again, and it switches them on when wm answers. The log says
  `the event taps went off` when it happens.

## 1.2.5 - 2026-12-14

### Fixed

- **A menu bar item under one of wm's own bars no longer makes wm run the bar's view code off the main thread.** Such an item is
  now listed without the check for whether the menu bar hides it.
- **`layout balance` leaves every window on screen.** In the scrolling layout, more than ten columns ran off the screen,
  `center = "always"` slid the fitted columns away, and only the strip of the focused window was fitted. Floating windows were not
  touched at all, and an app with a minimum size stuck out past the edge of the screen. Balance now fits every column of both
  strips, pulls floating windows inside the screen, and moves a window that refuses its share inside it.
- **`select` no longer starts a word on the blank space before it.** Words read by OCR (terminals) started up to half a letter
  early, invisible characters in web pages and apps were highlighted and copied, and the word of a button or tab covered its
  padding. The cursor also follows the width of each letter now, instead of taking them all to be as wide.

## 1.2.4 - 2026-12-08

### Fixed

- **`make publish` no longer fails at the end because of a broken Homebrew tap.** `brew update` exits with an error when any tap
  on the Mac is gone (a deleted repository, say), and that stopped `make publish` after the release was already published, before
  it upgraded this Mac. A failed `brew update` is now a warning: the upgrade and the check of the installed version still run.

## 1.2.3 - 2026-12-08

### Added

- **Directional focus reaches floating windows.** `wm focus left|right|up|down` used to walk only the tiled windows, so a dialog
  or a palette could not be reached with the keyboard. Floating windows now come after every tiled window, in a fixed order (by
  window id, because floating windows overlap and move). `right` and `down` go from the last tiled window to the first floating
  one, `left` and `up` go back, and `--wrap` goes around at the ends. See [Floating](https://wm.garcez.dev/docs/layouts#floating).

### Fixed

- **A context menu drawn in a plain window no longer takes part in the layout.** Some apps (Telegram Desktop, for one) draw their
  context menu in a window that reports itself as a standard window, so wm tiled it and split the screen between the app and its
  menu. A standard window with no title bar buttons that cannot be resized, or that holds only a menu, is now left alone like any
  other popup. A window with title bar buttons, a borderless window that can be resized and a titled window of fixed size are
  still tiled. The `window skipped` line in `wm logs` shows the reason (`subrole`, `buttons`, `resizable`, `menu-only`).

## 1.2.2 - 2026-12-07

### Added

- **`wm version` shows the commit it was built from.** A release prints `wm 1.2.2 (commit 3b1c9ad04f2e)`, and the commit is the
  one that the tag points to, so you can check that an installed wm is the release you meant (`git rev-parse v1.2.2`). A build with
  changes that are not committed says `-dirty`. `wm daemon status` shows the commit of the running daemon too, so you can tell an
  old daemon from the new build before `wm daemon reload`. A release now stops unless the packed app and the Homebrew formula
  name exactly the new version. See [Releases and signing](https://wm.garcez.dev/docs/development#releases-and-signing).

- **`wm window center-all` brings every window back to the middle of the screen.** Every window of every workspace comes to the
  workspace of the focused monitor, floats, keeps its size and goes to the middle of that monitor. It works with no window in
  focus, so it is the way back when windows went missing. `wm workspace float-all off` tiles them again.
  See [Floating](https://wm.garcez.dev/docs/layouts#floating).

### Fixed

- **A window that wm hid no longer stays hidden on a workspace that is shown.** wm hides the windows of a workspace that is not
  shown by moving them to the bottom right corner, and macOS moves a window that sticks out at the bottom up, so wm did not
  recognise it as hidden. When the write that brought a floating window back was lost, wm took the corner for the place of the
  window, kept it there and saved it, so the window stayed out of sight, also after a restart. wm now recognises a hidden window
  by its place at the right edge, puts such a floating window back where it was (or in the middle of the screen), and does the
  same for a window that was saved at the corner.
- **Quitting wm no longer freezes the keyboard and the mouse.** wm listens for keys and clicks with event taps that run on its
  main thread. On quit it put the windows back first, and that waits for other apps, up to 3 seconds, while macOS held every key
  and click of the Mac for the busy tap. The taps are now removed before anything else on quit.
- **Windows no longer vanish when the displays change.** When a display went away and another arrived in the same moment (a dock
  or a KVM, a lid closed with an external monitor, a wake that gives the displays new ids), the new display showed an empty
  workspace and no monitor showed the old one: all its windows stayed parked off screen, seen only in App Exposé. The new display
  now takes over the workspace of the display that left. Clicking such a window in Exposé, the Dock or Cmd-Tab also brings its
  workspace back, which it did not when wm still counted the window as focused.

## 1.2.1 - 2026-12-07

### Fixed

- **A window no longer jumps to the workspace on screen by itself.** Some apps, Chromium browsers such as Helium most of all,
  leave a window out of the list that macOS gives wm for a moment or longer while the window is still open. wm took that for a
  close and, when the window came back, placed it as a new window on the workspace that was showing. wm now waits 2 seconds
  before it counts such a window as closed, and a window that comes back with the same id goes to its old workspace.
- **A window sent to an empty workspace no longer stays over the windows that open there later.** It arrives maximized because it
  is alone, and that maximize never ended: the next window tiled underneath it, so the workspace looked as if it had lost its
  tiling. The arrival maximize now ends when a second window is tiled there, and a saved state with a lone maximized window gets
  the same treatment when wm starts. A `window maximize` that you ask for stays until you toggle it.

## 1.2.0 - 2026-12-03

### Changed

- **Trackpad swipes that macOS uses are off in wm.** wm reads the trackpad next to macOS and cannot hide a swipe from it, so a
  3 or 4 finger swipe that macOS also uses (Mission Control, App Exposé, switching Spaces) does nothing in wm now, instead of
  both acting on it. On a Mac with the default settings that is every built-in swipe. Turn the macOS gesture off in System
  Settings > Trackpad > More Gestures to use it in wm. `wm doctor` and `wm list binds` show which swipes are off.
  See [Swipes that macOS uses](https://wm.garcez.dev/docs/config#swipes-that-macos-uses).
- **`wm://` URLs run only the commands that move the view, the focus and the layout.** Any other command, `window close` and
  `focus app --launch` need `url = { allow = { ... } }` in the config. See [URL scheme](https://wm.garcez.dev/docs/cli#url-scheme).
- **`layout balance` in the scrolling layout** also gives the windows of a stack the same height and puts the vertical zone
  back to its configured width.
- **Window titles stay out of the log** unless `WM_LOG_LEVEL=debug` is set on purpose; the log says how long a title is.
  See [Logs](https://wm.garcez.dev/docs/cli#logs).
- **`wm config check` runs no program and changes no file**: `os.execute`, `io.popen`, file writes and native modules are
  off while a config is only checked.
- Tiling a sticky window ends sticky. Minimizing a window ends its fullscreen.
- A Lua C module loads only from the config folder unless the config sets `package.cpath`.
- The default `animations.rate` is 22 (it was 16), closer to the pace of macOS.
- The prefix and mode label waits 1 second before it shows, so a quick chord does not flash it. `prefix = { label = { delay = 0 } }`
  shows it at once.

### Added

- **A status bar on any screen edge**, configured in Lua with `wm.bar`: widgets for workspaces, the front app, clock,
  battery, volume, Wi-Fi, the menu bar icons and more, plus your own. `menubar.hide_native` covers the menu bar of macOS.
  See [Bar](https://wm.garcez.dev/docs/bar).
- **The bar keeps clear of the notch.** Nothing of a top bar goes under it: the center group joins the right one, and
  what does not fit right of the notch goes on at its left. See [The notch](https://wm.garcez.dev/docs/bar#the-notch).
- **The tray of the bar shows 5 icons**, and the others are in a dropdown. `bar:tray { limit = n }` sets the number.
  See [Tray](https://wm.garcez.dev/docs/bar#tray).
- **`bar = { enabled = false }`** turns the bar off and keeps its config. `wm set bar.enabled` switches it until the next
  reload. See [Turn the bar off](https://wm.garcez.dev/docs/bar#turn-the-bar-off).
- **A month calendar** under the clock of the bar (`wm calendar`), with your events and the holidays. Needs Calendar access.
- **Color themes** with a picker: `wm theme pick|list|set`. Colors that your config sets still win.
  See [Themes](https://wm.garcez.dev/docs/bar#themes).
- **A sidebar** (`wm sidebar`) with the workspaces and the windows of the focused one, sorted into **named groups**
  (`wm group`). Drag windows onto it to group them or to send them to a workspace.
  See [Sidebar and window groups](https://wm.garcez.dev/docs/sidebar).
- **Grid layout**: every window gets the same size, in rows (`wm layout set grid`).
  See [Grid](https://wm.garcez.dev/docs/layouts#grid).
- **Scrolling layout strips:** `wm layout strip orientation|side` and `wm focus strip`.
  See [Two strips](https://wm.garcez.dev/docs/layouts#two-strips).
- **Native window animations** (`animations.windows.native`, off by default): each app draws its own moves.
  See [Native moves](https://wm.garcez.dev/docs/config#native-moves).
- **Lua:** `wm.every`, `wm.cancel`, `wm.spawn`, `wm.date`, `wm.theme`, the `volume` and `tray` queries, and events for apps,
  wake, volume, the menu bar and window groups. See [Lua API](https://wm.garcez.dev/docs/lua-api).
- `wm menu apple` and `wm menu wm` show the Apple menu and the menu of wm.
  See [Menu anywhere](https://wm.garcez.dev/docs/features#menu-anywhere).
- The palette groups its rows into sections and shows the selected action in a bottom bar.
  See [Palette](https://wm.garcez.dev/docs/features#palette).
- **Smooth window moves with pictures** (`animations.windows.pictures`, off by default): wm slides pictures of the windows at the
  rate of the display and moves the real windows once, underneath. Needs Screen Recording.
  See [Smooth moves with pictures](https://wm.garcez.dev/docs/config#smooth-moves-with-pictures).
- `WM_DEBUG=1` makes `wm daemon status` show how long wm's own work and the relayouts took during the last animation.
  See [Common problems](https://wm.garcez.dev/docs/troubleshooting#common-problems).
- **A space opens while a window is dragged.** Drag a tiled window by its title bar (or with `mouse.move_modifier`): its
  neighbours move aside live and a placeholder shows the slot. Near a side of another window it goes beside it, on its middle
  the two swap, at a screen edge it takes that side. Tiling, scrolling and master. `mouse = { move_preview = false }` turns it
  off. See [Mouse](https://wm.garcez.dev/docs/features#mouse).
- **A dragged window shrinks to a picture** with `mouse.move_modifier`, and springs into its slot on the drop
  (`mouse.drag_picture`). See [Mouse](https://wm.garcez.dev/docs/features#mouse).
- **Floating windows:** a drop beside another floating window lines it up; Cmd on the middle of one makes a group of tabs
  (`wm window group next|prev`, `wm window ungroup`); with the move modifier, screen edges and corners snap it.
  See [Mouse](https://wm.garcez.dev/docs/features#mouse).

### Fixed

- **Smoother window animations**, most visible with Chromium and Electron apps: each frame asks less of the app, so fewer
  frames are dropped.
- Hiding an app (Cmd-H) no longer moves its windows to the workspace on screen when it shows again.
- An app that restarts (an update, a crash, a quit and an open within 5 minutes) gets its windows back on their workspaces,
  instead of on the workspace on screen.
- wm crashed when a window of a tile block in the scrolling layout was sent to the other strip.
- wm could stop following windows until a restart when an app quit while wm read its windows.
- `nan` or `inf` as a size, ratio or step was accepted and left a window stuck off screen, broke `--json` output and state
  saving. Numbers are checked now; a split or master ratio is 0.1 to 0.9, a width or height fraction 0 to 1.
- `layout set floating` from monocle (or with columns scrolled away) floated hidden windows in a corner of the screen.
- `layout set tiling` on a tiling workspace reset its splits. `window pseudo` sizes stayed after a switch to another layout.
- `workspace ''`, `workspace 0` (with a `workspaces` limit) and `workspaces balance` with a huge count are refused.
- `window send workspace` to the window's own workspace rebalanced it; `window unmark <name>` removed another window's mark.
- `wm daemon reload` from an older copy of `wm` replaced a newer daemon with the old version; it refuses now, and `wm doctor`
  says which copy is old.
- The state folder and files are readable by your user only.
- `focus <dir>` no longer stops on the empty cell of an app that a restore still waits for.
- A swap by the mouse or jump mode ends maximize and fullscreen on the workspace, as `wm swap` does.
- A terminal swallowed by the program it started stays swallowed across `wm daemon reload`.
- With focus-follows-mouse, the window in front gets the focus where windows overlap (a floating window over a tile).
- The floating windows of a hidden workspace move along when it shows on another monitor, and a workspace switch that moves
  them is no step of `layout undo`.

## 1.1.0 - 2026-11-25

### Added

- **`wm doctor fix` repairs known problems.** It starts or restarts wm, sets the login item, ejects a disk image that holds a wm with
  another signature and removes a stale Accessibility entry before it asks again. `--dry-run` only says what it would do. It never
  edits your config. See [wm doctor fix](https://wm.garcez.dev/docs/troubleshooting#wm-doctor-fix).
- **Doctor in a window**, for use without a terminal: **Doctor…** in the wm menu or `wm doctor show` shows the same checks, with a
  Fix Problems button. See [Without a terminal](https://wm.garcez.dev/docs/troubleshooting#without-a-terminal).
- `wm doctor` also warns about a hidden menu bar icon, another copy of wm.app with another signature and another window manager.
  See [Troubleshooting](https://wm.garcez.dev/docs/troubleshooting).

### Fixed

- **`wm daemon stop` waits until wm has quit.** A start or a reload right after it could fail and leave wm stopped.

## 1.0.0 - 2026-11-25

### Added

- **wm starts to listen for keys as soon as you grant Accessibility**, without a restart, and stops when you remove the permission.
  See [Permissions](https://wm.garcez.dev/docs/getting-started#permissions).

### Changed

- **Releases are signed with a Developer ID and notarized by Apple.** An upgrade from 0.5.1 or older asks for the permissions once
  more. See [Signing](https://wm.garcez.dev/docs/getting-started#signing).

### Fixed

- **`layout balance` writes the size and the position of every tiled window again**, also when the layout was balanced already, so
  a window that you or its app resized goes back in its place.
