---
title: "Features"
description: "The switcher, palette, hints, jump, scroll and select modes, cheatsheet, window memory, menu bar, status bar and more."
group: Features
order: 1
---
Every feature is a command. Bind it in your config, or run it with `wm <command>`. `wm help <command>` lists the flags. See [Configuration](/docs/config) for binds and the `appearance` table (the look shared by all overlays), and [CLI](/docs/cli) for the command line.

## Switcher

A miniature of the focused workspace with a picture of each window, and an overview of all workspaces.

```lua
wm.bind("alt-tab", "switcher")
wm.bind("alt-o", "overview")
```

Hold Alt and press Tab. `switcher --all` lists the windows of every workspace as a row of tiles, most recent first.

Tab and Shift+Tab or the arrow keys move the selection. Letting go of Alt, or Return, focuses the window. Escape cancels. Cmd+W closes the selected window.

The pictures need the Screen Recording permission.

**Overview.** `overview` darkens the screen and shows every workspace as a small copy of its screen, one under the other. `overview open` and `overview close` do only one of the two. Type to dim the cards that do not match. Arrows and `Tab` move the selection (`Ctrl` with `h` `j` `k` `l` or `a` `s` `w` `d` too). `Return` focuses, `Cmd+W` closes the window, `Escape` closes the overview. Drag a card onto another workspace to move the window there.

**Open an app from the overview.** The search also finds the installed apps that have no window, in a strip under the search field. When no window matches, the first app is selected; else `Tab` goes to the apps after the windows. `Left` and `Right` go to another app, `Up` and `Down` choose the workspace where it opens (the last one is a new workspace), and `Return` opens it there. A click on an app opens it on the workspace that has the focus. wm looks in `/Applications`, `/System/Applications`, `~/Applications` and the folders in them.

**Spread.** `overview spread` shows every window of every workspace in one grid, in the order of the workspaces. Each window has a label:
type it to focus the window. `h` `j` `k` `l`, the arrows and Tab move the selection, `Return` or a click focuses, `Cmd+W` closes the
window and `Escape` closes the grid.

```lua
wm.bind("alt-shift-o", "overview spread")
```

| Config key | Default | Meaning |
| --- | --- | --- |
| `switcher.thumbnails` | `true` | pictures of the windows |
| `overview.zoom` | `0.5` | a workspace is its screen times this (0.2 to 0.75) |
| `overview.gap` | `48` | points between two workspaces |
| `appearance.background` | | the dim layer behind the overview |

## Palette

One text field above a list, to find windows, the apps of the Mac, browser tabs, wm commands and menu items. The panel is always dark, with the accent color of macOS.

```lua
wm.bind("alt-p", "palette")
```

| Input | Effect |
| --- | --- |
| nothing typed | your favorites, what ran last, and the running apps, each followed by its windows |
| text | finds windows (title, app, workspace, mark), apps (also those that do not run), tabs and commands; a fuzzy match is enough (`ffx` finds Firefox) |
| `>` | finds wm commands; Tab puts one in the field, then the list shows what can follow it |
| `/` | the menu items of the app that was in front |
| `;` | the texts that you copied, see [Clipboard history](#clipboard-history); Return pastes the text |
| a sum | `12*1.5`, `(3+4)/2`, `2^10` or `200*10%` shows the result; Return copies it. With a decimal comma in the region of macOS, `1,5*2` works too |
| `Up`, `Down`, `Ctrl-K`, `Ctrl-J` | move (in the app and window lists, Tab and Shift-Tab too) |
| `Option-Left`, `Option-Right` | the filter before or after; without text, `Left` and `Right` do it too |
| `Return`, `Escape` | run the row, close |
| `Cmd-K` | what else the row can do: close the window, quit the app, show it in Finder, copy, record a shortcut |
| `Shift-Cmd-F` | make the app or the command a favorite, or remove it |
| `Cmd-1` to `Cmd-9` | run a favorite |
| `Cmd-,` | open the [Settings window](/docs/config#the-settings-window) |
| `Cmd-0` | forget the moved spot |

- The filters under the field (All, Apps, Windows, Tabs, Commands, Menu, Clipboard) show one kind of row.
- The palette remembers what you run and what you typed to find it: it comes first the next time. `palette forget` forgets that, and keeps the favorites.
- `palette commands` and `palette clipboard` start in those lists. `palette tabs` lists all tabs. `palette reset` forgets a moved spot.
- With `switcher.thumbnails` on and Screen Recording given, the lists show a preview.
- Rows are in sections; the list of tabs has one section for each app, and shows the host of a page. A line under the field moves while the tabs load. A click selects a row, and a double click runs it.
- `appearance.animation` sets how long the panel takes to open and close; `0` turns it off. With Reduce Motion the panel only fades.

**Tabs.** An app with tabs (a browser, Rex) shows its tabs, and Return focuses the tab and its window. wm reads tabs from Chromium browsers and Safari through Apple events, from Rex, and from tmux. Firefox is not read.

### Clipboard history

```lua
wm.config { palette = { clipboard_history = true } }
wm.bind("alt-v", "palette clipboard")
```

wm then keeps the last 100 texts that you copy, and `;` in the palette finds them. It is off until you turn it on.

- The texts are in memory only: they are gone when wm stops, and are never written to a file or to the log. `wm palette clear` forgets
  them now, and so does turning the setting off.
- What a password manager marks as concealed or temporary is not kept. An app that does not mark its secrets has them in the history.
- Pictures, files and texts above 100,000 characters are not kept.
- macOS can ask whether wm may paste from other apps. Allow it in System Settings > Privacy & Security > Paste from Other Apps.

### Cmd+Tab

`palette --cmdtab` works like the app switcher of macOS: it lists the running apps, most recent first, and selects the previous one. Tab, Shift+Tab or the arrows move while you hold Cmd. Letting go of Cmd, or Return, switches. Escape cancels.

```lua
wm.bind("cmd-tab", "palette --cmdtab")
wm.bind("cmd-shift-tab", "palette --cmdtab --reverse")
```

## Hints

Click, scroll and select text from the keyboard, as in Homerow. wm has no default keys for these modes. Each lists its keys in the key panel.

```lua
wm.bind("cmd-shift-space", "hints")
wm.bind("cmd-alt-space", "hints --wait")
wm.bind("cmd-shift-j", "scroll")
wm.bind("cmd-shift-y", "select")
```

`hints` puts a label of two letters on every clickable element of every window that shows on the screen (a part under another window gets none), the menu bar (and its extras) and the Dock. `hints window` labels only the focused window, the menu bar and the Dock. With more than 676 elements, labels have three letters. Type the letters and wm clicks the element with a real mouse click.

| Key | Effect |
| --- | --- |
| two letters | click that element |
| second letter with `Shift` | right click |
| second letter with `Cmd` | Cmd-click |
| `/` | search: words in any order, letters in order, case ignored (`sv as` finds "Save As") |
| `Backspace` | undo a letter, then the search |
| `Tab`, `Down`, `Ctrl-N` / `Shift-Tab`, `Up`, `Ctrl-P` | next, previous match |
| `Return` | click the focused element or the only match (`Shift`: right click); again within 300 ms: double click |
| `Esc`, a mouse click | close |

**`hints --wait`** starts the search at once, with no `/`. A label highlights its element instead of clicking. `Return` clicks it, `Shift-Return` right-clicks it. The key panel shows both.

**Scroll mode.** `scroll` numbers the scroll areas of the focused window (up to ten) and scrolls the active one, the largest first. The active area has a thicker border; its content is not tinted. Set the color with `hints.area` and the width with `hints.scroll_border_width`.

| Key | Effect |
| --- | --- |
| `h` `j` `k` `l` | scroll left, down, up, right by 60 points |
| `Shift` + `h` `j` `k` `l` | five times as far |
| `d`, `u` | half a page down, up |
| `gg`, `G` | top, bottom |
| `Tab`, `Shift-Tab` | next, previous area |
| `0`-`9` | the area of that number |
| `Esc`, a mouse click | close |

**Select mode.** `select` reads the text of the windows on the focused display. Type text to search, or paste the clipboard with `Cmd+V` (new lines and runs of spaces become one space, up to 200 characters), then `Return` to select the focused place. Each place then has a two-letter label. A word starts at its first letter that shows: blank space before it and invisible characters are neither highlighted nor copied.

| Select key | Effect |
| --- | --- |
| a label | select that place; a second label extends the selection |
| `h` `l`, `w` `b` `e`, `j` `k`, `0` `$` | move by character, word, line, line edge |
| `v`, `Space` | extend; grow by words |
| `y`, `Cmd-C`, `Return` | copy |
| `Shift-Return` | right-click on the first word of the selection |
| `/`, `Backspace` | back to the search |
| `Esc`, a mouse click | close |

A window that gives fewer than 8 words is read from a picture of the display, which needs Screen Recording. Password fields are not read.

| Config key | Default | Meaning |
| --- | --- | --- |
| `hints.background` | `"#ffd60af5"` | background of a label |
| `hints.text` | `"#141414"` | letters of a label |
| `hints.focus` | `"#30d158"` | label and ring of the focused element |
| `hints.area` | the accent | borders and numbers of the scroll areas. The accent is `appearance.accent`, else the one of the [theme](/docs/bar#themes) or of the `hud` style, else `"#0a84ff"` |
| `hints.letters` | the whole alphabet, home row first | letters of the labels: 4 to 26 different lowercase letters |
| `hints.scroll_step` | `60` | points that `h j k l` scroll (10 to 500) |
| `hints.scroll_dash_factor` | `5` | what Shift multiplies the step by (1 to 20) |
| `hints.scroll_border_width` | `3` | border of the active scroll area, in points (1 to 20). The other areas have half of it |
| `select.keys.<action>` | see below | chords of a select action |

Colors are `"#rrggbb"` or `"#rrggbbaa"`. The select mode keeps its own letters. `jump` uses the same colors.

`select.keys` actions: `copy`, `right_click`, `extend`, `search`, `expand`, `left`, `right`, `down`, `up`, `next_word`, `previous_word`, `word_end`, `line_start`, `line_end`. An action that you set replaces its keys. The others keep theirs. A chord can belong to one action only, and `hyper` cannot be used.

```lua
wm.config { select = { keys = { copy = { "y", "cmd-c" }, line_end = { "4", "shift-4", "cmd-right" } } } }
```

Hints and scroll show what the app gives through Accessibility, at most 6000 elements. In a web page, a plain element or image with a click handler has a label too, when the browser reports that it can be pressed. wm asks a browser or an Electron app for the content of its page the first time it reads it; that first time can take up to 3 seconds.

## Jump

`jump` puts a big number in the middle of every visible window. Type the number to pick the window.

```lua
wm.bind("alt-j", "jump")               -- focus the window
wm.bind("alt-shift-j", "jump --swap")  -- swap it with the focused window
wm.bind("alt-ctrl-j", "jump --close")  -- close it
```

Every tiled and floating window of the workspace that each monitor shows gets a number. Numbers start at 1, left to right over the displays, then top to bottom inside a display. The focused window uses the `hints.focus` color, the others `hints.background` and `hints.text`.

| Key | Effect |
| --- | --- |
| `1`-`9` | pick the window of that number |
| a second digit | with ten windows or more, `1` waits for the next digit |
| `Return` | pick the digits typed so far |
| `Backspace` | undo a digit |
| `Esc`, a mouse click | close |

`wm jump [open|close|toggle] [--swap] [--close]`. The default is `toggle`. `--swap` works for two tiled windows of the same workspace. For any other pair, the window is only focused. `--swap` and `--close` do not go together.

## Cheatsheet

Every key bind of your config on one sheet, grouped by what it does, with a filter.

```lua
wm.bind("hyper-k", "cheatsheet")
```

```
wm cheatsheet [tui|gui|cli]   # tui: in the terminal; gui: the panel (run it again to close it); cli: the keys as plain text, one per line
```

- `wm cheatsheet cli` prints every bind on one line (`alt+shift+H  # Swap left  [focus swap left]`; a chord is `hyper+W > H`), in plain text with no colors, columns or paging, so `wm cheatsheet cli | grep workspace`, `less` and `more` work. Like `tui`, it reads the config file when wm does not run.
- Typing filters the rows. `release` binds, `noop` and binds with `hidden = true` are left out. `main` and every other mode have a page each.

Type to filter. `←` `→` or Tab change the mode, `↑` `↓` scroll, `Escape` clears the filter, then closes (`Cmd-W` or a click elsewhere closes the panel).

With no terminal on stdout (a pipe), it prints plain text. `NO_COLOR` turns the colors off. When wm does not run, it reads the config file. It has no config key.

## Menu anywhere

Shows the menus of the focused app as a pop-up at the mouse pointer. Choosing an item runs it in that app.

```lua
wm.bind("ctrl-alt-m", "menu")
```

`wm menu apple` shows the Apple menu, as the `apple` widget of the [bar](/docs/bar#widgets) does. `wm menu wm` shows the menu of the [wm icon](#menu-bar) (Tile Windows, Reload Config, Setup, Shortcuts, Doctor, Open Config Folder, Quit), as the `indicator` widget does.

`wm --window app:Notes menu` shows the menus of another app. wm reads the menus through the Accessibility API, four levels deep and at most 3000 items. Items that an app adds only when you open its menu can be missing. It has no config key.

## Mouse

- Drag an edge or corner of a tiled window. The dividers you moved follow, and the neighbours with them.
- Drag a tiled window by its title bar, and a space opens for it while you drag. Its neighbours move aside, and a translucent placeholder shows where it lands (tiling, scrolling and master):
  - **Near a side of another window** (its outer third): beside that window. In scrolling, left and right make a new column; above and below join the window's stack.
  - **The middle of another window:** the two swap.
  - **An edge of the screen:** the window takes that whole side (tiling), becomes the first or last column (scrolling), or becomes the master (master).
  - **Anywhere else:** it goes back to its tile.

  `wm swap <dir>` does the swap from the keyboard. Monocle keeps the plain swap.
- Drag a **floating** window:
  - against a side of another floating window, and it lines up beside it;
  - with **Cmd** held over the middle of another floating window, and the two become a **group**: they share one frame, one tab shows, and the tab indicator shows the others. `wm window group next|prev` changes the tab, and `wm window ungroup` (or dragging the shown tab out) takes a window out. Groups last until wm restarts.
  - With `move_modifier`, a screen edge also snaps it: a side takes half, the top all of it, a corner a quarter. A drag by the title bar leaves the edges to macOS when its own tiling is on (System Settings > Desktop & Dock > Drag windows to screen edges to tile).

With the [sidebar](/docs/sidebar) open, a window dragged either way and released on it joins a window group or goes to another workspace.

**Modifier drag.** Hold the modifier and drag anywhere in a window. The left button moves it. A tiled window shrinks to a small picture that follows the pointer (live with Screen Recording, else its app's icon), while its neighbours make room; on the drop it springs into its slot. The right button resizes a window from the corner nearest to the pointer. wm swallows these clicks.

```lua
wm.config { mouse = { move_modifier = "alt", resize_modifier = "alt" } }
```

| Config key | Default | Meaning |
| --- | --- | --- |
| `mouse.move_modifier` | off | chord text: `alt`, `alt+shift`, `ctrl+alt`, ... |
| `mouse.resize_modifier` | off | the same |
| `mouse.move_preview` | `true` | the open space, the placeholder and the floating drop places, by the title bar or with `move_modifier` |
| `mouse.drag_picture` | `true` | the small picture of a tiled window dragged with `move_modifier` |

Both are off until you set them, because Option-click means something in Finder and in many editors.

## Picture in picture

`window pip` shows a small live copy of a window in a corner, on every workspace. Watch a build, a log or a call while you work
somewhere else.

```lua
wm.bind("alt-space>p", "window pip", { description = "Picture in picture" })
wm.bind("alt-space>shift-p", "window pip off --all")
```

`wm window pip [on|off|toggle] [--corner=<corner>]` acts on the focused window, or on `--window`. `off --all` closes every picture.

| Mouse | Effect |
| --- | --- |
| click | focus the window |
| drag | move the picture to the nearest corner, also on another monitor |
| right click | close the picture |

| Config key | Default | Meaning |
| --- | --- | --- |
| `pip.corner` | `"bottom-right"` | `top-left`, `top-right`, `bottom-left` or `bottom-right` |
| `pip.size` | `0.25` | width of a picture, as a fraction of the work area (0.1 to 0.6) |
| `pip.fps` | `30` | frames per second (5 to 60); a change applies to new pictures and resizes |
| `pip.hide_when_visible` | `true` | hide a picture while its window is on screen |

- It needs the Screen Recording permission. macOS shows its own sign that the screen is recorded while a picture is open.
- Up to 4 pictures at once. Pictures in one corner stack. A picture closes with its window, and all end when wm stops.
- wm hides the windows of other workspaces at the edge of the screen, and their pictures stay live. Some apps stop drawing a
  window that cannot be seen; its picture then holds the last frame.
- A minimized window has no picture to show.

## Private windows

`window private` hides a window from screen sharing and recordings. You still see it and work in it. The others see what is behind it,
as if the window did not exist. Use it for notes, a chat or a password manager while you share your display.

```lua
wm.bind("alt-space>h", "window private", { description = "Hide from screen sharing" })
```

`wm window private [on|off|toggle]` acts on the focused window, or on `--window`. Turn it on before you share. It stays on until you
turn it off or the window closes, also when wm restarts.

macOS lets an app hide only its own windows. So wm moves the real window out of sight and shows a live picture of it at its place, which
macOS leaves out of recordings. Clicks and scrolling on the picture go to the real window. Its menus and popups are hidden too, and
so is the [focus border](/docs/bar) around it.

- **Share the whole display.** When you share that one window, or its app, the others see it.
- **What is not the window still shows:** the name of the app in the menu bar, its title in the bar, the sidebar and the switcher, and a
  second window of the same app. Make that one private too.
- **When wm is not running, nothing is hidden.** After a crash of wm the window shows until wm is back.
- **You cannot drop a file on a private window.** Turn it off for that.
- **macOS puts its sharing button over the window buttons**, because wm captures the window. The same shows in the menu bar.
- A private window cannot have a [layer](/docs/layouts#windows-on-top), and `window pip` refuses it. The switcher, the overview and the
  palette show its icon in place of a picture.
- wm draws the picture up to 60 times a second, so a private window uses some more power.

It needs the Screen Recording permission. When macOS stops the picture, the last one stays and wm tells you: `window private on` starts
it again.

Before an important call, record a few seconds of your display and look at the result.

## Dim

Darkens every window that does not have the focus, so the one you work in stands out. It is off until you turn it on.

```lua
wm.config { dim = { enabled = true, amount = 0.25 } }
wm.workspace("media", { dim = false })              -- a workspace where nothing is dimmed
wm.rule { app = "org.videolan.vlc", dim = false }   -- a window that stays bright
```

| Config key | Default | Meaning |
| --- | --- | --- |
| `dim.enabled` | `false` | turn dimming on |
| `dim.amount` | `0.25` | how dark, 0 to 0.9 |
| `dim.color` | `"#000000"` | the color laid over the windows (its alpha is not used) |

`wm set dim.enabled true` turns it on until the next reload. It needs no new permission.

- wm lays a click-through layer directly over each dimmed window. A window in front of it, floating or fullscreen, stays bright.
- Not dimmed: the focused window, windows that wm does not manage, special workspaces, a workspace in zen, and the desktop.
- The corners of the layer use `border.radius`. Screenshots of the whole screen and screen recordings show the dimming.
- A window that an app raises on its own can stay bright for a moment.

## Run or raise

One key: focus the app if it runs, start it if it does not.

```lua
wm.bind("alt-b", "focus app Safari --launch", { description = "Browser" })
wm.bind("alt-return", "focus app net.kovidgoyal.kitty --launch", { description = "Terminal" })
```

`<name>` is the app name or the bundle id. The command focuses the most recent window of the app. If the app already has the focus, it goes to the next window, so one key walks through the windows. With `--launch`, an app that has no window starts.

## Window memory

`wm window remember` keeps how the focused window is now. The next window of the same app that opens gets the same state and the focus.

```lua
wm.bind("alt-space>r", "window remember", { description = "Remember this window" })
wm.bind("alt-space>shift-r", "window forget", { description = "Forget this window" })
```

- **Kept:** workspace and monitor, floating or tiled, the place and size of a floating window, maximized, pseudotiled size, scrolling column width and strip, and the marks.
- **Matching:** by the app (bundle id). `window remember --title` also keeps the exact title. A window with that title uses its entry. Any other window of the app uses the entry without a title. Remembering again replaces the entry.
- **When it applies:** only to windows that open while wm runs. It wins over `wm.rule` for the same window, but not over a workspace that you ask for when you start the app (`wm exec --workspace`, the overview).
- **Managed windows only:** standard windows and dialogs, not one that is in native fullscreen. `wm logs` has a `window skipped` line for each new window that wm left alone.
- The entries are in `~/.local/state/wm/memory.json` (`$XDG_STATE_HOME/wm/memory.json`). `wm list memory` (`--json`) shows them. `wm.query("memory")` returns them to the config.

**Manage the entries.** `wm memory list`, `wm memory forget <app> [--title=<text>|--all]` and `wm memory clear` (see `wm help memory`). They need the daemon, which owns the file: editing `memory.json` by hand while wm runs is overwritten. Windows that are open stay where they are.

**Floating windows remember their place.** When a floating window closes, wm keeps where it was and how big. The next window that a rule floats opens there. A window with the same app and exactly the same title gets its own place. Any other window of the app gets the place of the last one that closed.

It does not touch a window that `window remember` knows, a window whose rule gives a `size`, a tiled window, or dialogs. The last 200 places are in `float-memory.json` next to `memory.json`. Delete the file to forget them all.

| Config key | Default | Meaning |
| --- | --- | --- |
| `floating.remember_position` | `true` | floating windows keep their place |

## Sessions

A session is the windows and layouts of one task, saved under a name. Save it once, and one command brings it back.

```lua
wm.bind("alt-space>s", "session save dev")
wm.bind("alt-space>o", "session open dev")
```

```sh
wm session save dev
wm session open dev [--no-launch]
wm session list [--json]
wm session delete dev
```

- **Saved:** for every window its app, title, workspace, floating state and place, marks and sticky state; the layout and the [window groups](/docs/sidebar) of each of
  those workspaces; and which workspace each monitor shows. Not saved: zen, pseudotiled sizes, and windows that are
  minimized, hidden with their app, in native fullscreen or swallowed.
- **Open windows** take the saved places first: same app and same title, else same app in saved order. Windows that are not in the
  session stay where they are, after the saved ones on a shared workspace.
- **Apps with no window** are started, unless you pass `--no-launch`. Their windows are placed as they open, with no rules and no
  `window_open`, for 60 seconds. wm keeps their room in the layout meanwhile. An app that already has a window is not asked to open
  more, and wm cannot reopen a document or a tab: that is up to the app.
- **Events:** `session_open` (`name`, `matched`, `waiting`) and, when every window is placed or the 60 seconds end, `session_done`
  (`name`, `missing`: the bundle ids still without a window).
- A session saved with other `workspaces` mode (emulated or native) does not open. The files are in
  `~/.local/state/wm/sessions/` (`$XDG_STATE_HOME/wm/sessions/`).

## Swallowing

A program that you start in a terminal (`mpv movie.mkv`) takes the tile of the terminal window. The terminal comes back in the same place when the program's window closes. It is off until you turn it on.

```lua
wm.config {
  swallow = {
    enabled = true,
    terminals = { "com.mitchellh.ghostty", "com.apple.Terminal" },
    exceptions = { "us.zoom.xos" },
  },
}
```

| Config key | Default | Meaning |
| --- | --- | --- |
| `swallow.enabled` | `false` | turn swallowing on |
| `swallow.terminals` | Ghostty, Terminal, iTerm2, kitty, Alacritty, WezTerm | terminal apps (bundle ids or names, any case) |
| `swallow.exceptions` | none | apps that never swallow a terminal |

- A new window swallows when its program was started from that terminal app (wm reads the parent processes), the window is not a dialog, and its app is not a terminal and not in `exceptions`.
- It takes the slot of the terminal. The terminal is parked in a corner of the screens and `wm list` shows `swallowed`. If you go to the terminal while it is swallowed, it comes back at once. A restart of wm (`wm daemon reload`) keeps it swallowed; a reboot does not.
- Events: `window_swallow` (`id`, `terminal`, `workspace`) and `window_unswallow` (`id` of the terminal, `program`, `workspace`).
- A window is not swallowed when a rule sets `workspace` or `monitor` for it, or when `window remember` knows it.

Limits: wm picks the terminal window that had the focus when the program's window opened. It cannot work for `open -a Foo`, `code .` and other apps that hand the work to a running copy.

## Window card

`wm window card` dims the window under the pointer and shows a card over it with the keys that act on that window. Bind it, or let a held modifier open it:

```lua
wm.bind("alt-shift-space", "window card")
wm.config { card = { hold = "alt-shift", delay = 300 } }   -- hold alt and shift alone for 300 ms
```

| Key | Action |
|---|---|
| `1` to `9`, `0` | Send the window to that workspace (the view stays where it is). |
| `+` | Send it to the first empty workspace. |
| `f` | Float the window, or tile it again. |
| `s` | Make it sticky. |
| `m` | Maximize it. |
| `p` | Show it as a [picture in picture](#picture-in-picture). |
| Arrows | Swap it with its neighbor. |
| Any other key, a click outside, or letting go of the held modifiers | Close the card. |

- The card follows the pointer, not the focus, so you can act on a window without focusing it. Its buttons do the same as the keys.
- While the card is open it takes every key, so nothing reaches the app. A key with Command or Control closes the card and goes on as a shortcut.
- With `card.hold`, a key that goes down before the delay is a chord (`alt-shift-x` still works), and holding on after a chord does not open the card until the modifiers have gone and come back.

## Workspace HUD

`wm.config { hud = { enabled = true } }` shows a card on the monitor each time it changes workspace: the name of the workspace and the apps that are on it, then it fades. It is off by default.

```lua
wm.config {
  hud = {
    enabled = true,
    style = "layout",     -- "icons" (default): the icons of the apps; "layout": a small picture of the monitor, with an icon in each window
    position = "top",     -- "bottom" (default, above the Dock) or "top" (under the menu bar)
    duration = 1.2,       -- seconds; the card stays while the pointer is over it
  },
}
```

- The card never takes the focus. It follows `appearance` (theme, material, font) and `animations.overlays`: with the overlay animations off, it appears and goes at once.
- **Right-click an icon** to make a rule for that app: **Float** or **Tile** it, or **Always open on workspace N**. The rule is saved in [`settings.toml`](/docs/config#settingstoml) (the same as `wm rules add --app <bundle id> --workspace N`), and wm loads it at once. A rule of the same app changes in place.
- It shows nothing while wm is [paused](#pause), for a special workspace, or for a workspace that you left before the card could show.

## Pause

`wm pause` stops tiling: the windows stay where they are, the windows that wm hid (the other workspaces) come back on screen, and the commands that change windows, layouts and workspaces answer `wm is paused`. The layouts stay in memory, so `wm resume` puts every window back where it was. The menu bar icon shows `paused`, and the menu has **Pause Tiling** and **Resume Tiling**. `wm pause toggle` does both with one key: `wm.bind("alt-p", "pause toggle")`.

`wm.config { pause_on_builtin_display = true }` pauses wm by itself while only the laptop screen is connected, and resumes it when an external display comes. A pause with `wm pause` is never ended by a display; `wm resume` while only the laptop screen is connected ends the pause until an external display has come and gone, so saving the config does not pause wm again. `wm.on("tiling_paused", ...)` and `wm.on("tiling_resumed", ...)` run a function when it changes.

## Menu bar

While the daemon runs, the menu bar icon shows the workspaces that have windows, lowest first. The workspace in focus is written as `<mode>:<name>`.

`T:1 2 5` means workspace 1 is in focus (tiling) and 2 and 5 have windows. `F:9` means the focused window floats, on workspace 9.

- **Mode:** `T` is tiling, `S` scrolling, `M` master, `O` monocle and `G` grid. [Your own layout](/docs/layouts#your-own-layout) has the first letter of its name. `F` replaces it while the focused window floats.
- **Order:** numbers first, from the lowest (`2` before `10`), then other names in ASCII order. The workspace in focus is always listed.
- **Lock:** a small lock next to the icon means macOS Secure Event Input is on, usually because a password field has focus. macOS then hides the keys from every other app, so no wm bind runs until it ends. The tooltip and the menu say which app holds it, and `wm doctor` shows it. When it starts and when it ends, wm forgets held keys and half-typed key sequences, so the binds work again at once.
- **Pills:** with `menubar.style = "pills"` each workspace is a pill with its name and the icons of its apps (4 at most, then `+2`). The pill in focus has the accent color, and the pills move when you change the workspace or open an app. A click goes to the workspace; a right click opens the wm menu. `animations.enabled = false` and Reduce Motion stop the movement.
- Minimized windows and windows of hidden apps count. A sticky window belongs to no workspace. A special workspace is not listed.

| Config key | Default | Meaning |
| --- | --- | --- |
| `menubar.style` | `"text"` | `"text"`: the text above. `"pills"`: a pill for each workspace, without `current`, `other`, `separator` and `modes` |
| `menubar.workspaces` | `"occupied"` | `"occupied"`: every workspace with windows and the one in focus. `"current"`: only the one in focus |
| `menubar.current` | `"{mode}:{name}"` | text of the workspace in focus |
| `menubar.other` | `"{name}"` | text of every other workspace |
| `menubar.separator` | `" "` | between workspaces |
| `menubar.modes` | the letters above | text of `{mode}` by layout, also your own; all optional; any text, even empty |
| `menubar.hide_native` | `false` | cover the menu bar of macOS. See [Bar](/docs/bar) |
| `menubar.compact` | not set | `true`: less room around the menu bar icons, after a logout; `false`: the room of macOS again. See [Bar](/docs/bar) |

`current` and `other` take `{mode}`, `{name}` (cut at 7 characters), `{count}` (how many windows) and `{layout}` (`tiling`, `scrolling`, `master`, `monocle`, `grid`, `floating` or the name of your own). Any other word in braces is a config error.

**In a bar.** `bar:widget("indicator")` shows the same text in a bar of wm. See [Bar](/docs/bar#workspace-indicator).

**With Lua.** `wm menubar set <text>` puts a text in the icon in place of the workspaces, also of the pills. `wm menubar reset` goes back to the automatic text. A config reload does not clear it. Build the text in a `wm.on` handler: see [Lua API](/docs/lua-api).

## Status bar

wm makes its own bar with [`wm.bar`](/docs/bar): a solid, [blurred](/docs/bar#blur) or [glass](/docs/bar#glass) bar with [widgets](/docs/bar#widgets), the [icons of the menu bar](/docs/bar#tray), the [workspace indicator](/docs/bar#workspace-indicator) and [themes](/docs/bar#themes).

wm also gives any other bar or widget that can run a script two things: the state now (`wm list --json`) and a stream of events (`wm subscribe`). Run a script on each event, and it asks for the whole state, so it cannot drift:

```sh
wm subscribe workspace_changed window_focus window_open window_close | while read -r _; do wm list --json | jq -r '[.workspaces[] | select(.visible) | .name] | first'; done
```

`wm subscribe --snapshot` adds a first `snapshot` line with the state. For a bar that polls, read once: `wm list workspaces --json`.

Events to follow: `workspace_changed` (`workspace`, `previous`, `monitor`), `window_open`, `window_close`, `window_moved`, `window_focus` (`id`, `app`, `title`), `window_title`, `mode_changed` (`mode`), `menubar_changed` (`text`), `special_changed`, `layout_changed` (`workspace`, `layout`), `displays_changed` (`count`, `monitors`), `window_urgent` (`id`, `app`, `badge`), `window_swallow`, `window_unswallow`, `session_open` (`name`, `matched`, `waiting`),
`session_done` (`name`, `missing`), `group_changed` (`workspace`), `app_launched`, `app_terminated` and `front_app_changed` (`app`, `name`, `pid`), `system_woke`, `volume_changed` (`volume`, `muted`), `tiling_paused`, `tiling_resumed` and `config_reloaded`.

`displays_changed` also fires once when wm starts. The same events reach `wm.on` in your config. A Lua handler that takes more than 2 seconds is stopped. See [CLI](/docs/cli) for the socket protocol.

## Saved state

wm saves its layouts to `$XDG_STATE_HOME/wm/state.json`, or `~/.local/state/wm/state.json`, half a second after a change and when it quits. Delete the file to start fresh. Next to it are the [theme](/docs/bar#themes) that you picked (`theme`) and the order of the [tray](/docs/bar#tray) icons (`tray-order.txt`). A layout that you change in the config while wm is stopped wins over the saved one.

**After a daemon restart** (a rebuild, a crash, `wm daemon stop` then `start`), windows that are still open go back to their workspace, layout, stacks, scroll position, floating frame and monitor. A restored window runs no rules and fires no `window_open`.

**After a reboot:** window ids are new and the apps open one by one. The saved layouts come back at once, with a place for every saved window. Each window that opens takes the place of a saved window of the same app (the one with the same title, else the first). It gets that window's workspace, floating state, marks, place, size, stack and tabs. Displays are found by name. No rule and no `window_open` hook runs for it. After 2 minutes, or when every saved window is back, unclaimed places are given up. wm saves nothing during that time.

**Sleep and lock.** wm does not read or move windows while the Mac sleeps or is locked, and for two seconds after.
