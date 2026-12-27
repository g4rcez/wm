---
title: "Bar"
description: "A status bar on any edge of the screen, made in Lua with wm.bar."
group: Reference
order: 3
---
`wm.bar` makes a bar. There is no bar until the config calls it. The [Playground](/playground) draws one as you change it and writes its `bar.lua`. A config can make several, for example a top bar and a side bar.

```lua
local bar = wm.bar { position = "top", size = 32, margin = 6, radius = 8, background = "#1e1e2ecc" }

bar:left(function()
  bar:item("app", { events = { "front_app_changed" },
    script = function(self, e) if e then self:set { label = e.name } end end })
end)

bar:right(function()
  bar:item("load", { icon = "sf:cpu", update = 5, command = "sysctl -n vm.loadavg" })
  bar:item("clock", { icon = "sf:clock", update = 1,
    script = function(self) self:set { label = os.date("%H:%M") } end })
end)
```

## Groups

A bar has three groups: `bar:left(fn)`, `bar:center(fn)` and `bar:right(fn)`. On a vertical bar, `bar:top(fn)` and `bar:bottom(fn)` are the same as `left` and `right`. What `fn` adds, with `bar:item`, `bar:widget`, `bar:add` or `bar:tray`, goes to that group, in the order of the calls. Outside these functions, it goes to the left.

## Turn the bar off

```lua
wm.config { bar = { enabled = false } }
```

No bar of `wm.bar` shows, and your `wm.bar` code stays as it is. The windows take the room of the bars, and the menu bar of macOS shows, even with [`menubar.hide_native`](#hide-the-menu-bar-of-macos). `wm set bar.enabled false` and `wm set bar.enabled true` turn them off and on until the next reload.

The scripts and commands of the items still run, so a bar that you turn on again is up to date.

## The notch

On a display with a notch, nothing of a top bar that reaches it goes under it, so every item stays in sight and takes clicks. There is nothing to set.

- The notch takes the middle, so the center group joins the right group: it goes before it, at the right of the notch. Other displays keep it in the middle.
- The right group stays right of the notch too. What does not fit there with the center group goes on at the left of the notch, in the same order: whole items, and one icon at a time for the [tray](#tray).
- When the room runs out, the left group cuts its texts, and many icons in it can still reach under the notch. A lower `limit` of the [tray](#tray), such as `bar:tray { limit = 3 }`, frees room.

A bar below the menu bar, at the bottom or at a side does not reach the notch.

## The bar

| Key | Default | Meaning |
| --- | --- | --- |
| `position` | `"top"` | `top`, `bottom`, `left` or `right` |
| `size` | `32` | the height of a horizontal bar, the width of a vertical one |
| `margin` | `0` | the space to the edges of the screen |
| `displays` | `"all"` | `all`, or a monitor selector as in `wm.rule` |
| `reserve` | `true` | windows stay out of the bar |
| `spacing`, `padding` | `4`, 8 at the two ends | between the items, and around the groups |
| `background`, `color`, `radius`, `border_color`, `border_width` | | the look |
| `material` | none (solid) | `glass` or `clear`: see [Glass](#glass) |
| `blur` | `0` | the radius of the blur behind the background, 0 to 100: see [Blur](#blur) |
| `font`, `font_size`, `font_weight` | system, `13`, `medium` | the text of every node |

A bar sits inside the area that macOS leaves free, so it does not cover the menu bar or the Dock. To put a top bar at the top of the screen, [hide the menu bar](#hide-the-menu-bar-of-macos). A native fullscreen space has no bar.

## Glass

`material = "glass"` makes the bar of Liquid Glass; `"clear"` is the more transparent one.

```lua
wm.bar { material = "glass", margin = 6, radius = 12 }
```

A node takes `material` too. A bar with no background and glass on its groups gives separate islands:

```lua
local bar = wm.bar { background = "#00000000", margin = 6 }
bar:left(function() bar:widget("workspaces", { material = "glass", radius = 10 }) end)
bar:right(function() bar:widget("clock", { material = "glass", radius = 10 }) end)
```

- `background` with a `material` is a color over the glass, which tints it; use one with some transparency, such as `"#1e1e2e80"` (an opaque color hides the glass).
- Text and symbols with no `color` take the label color of macOS, so they follow light and dark.
- A glass bar does not take the `background` and `color` of the [theme](#themes). Other theme colors, such as those of `workspaces`, still apply. Without a theme, the highlight of the focused window in `workspaces` is white and hard to see on light glass; set a theme.
- A popup of a glass bar is glass too. All its corners are round.
- Before macOS 26 the glass is the blur of the menu bar.
- Glass on a glass bar is hard to see: put `material` on the bar or on its nodes.

## Blur

`blur` blurs what is behind the bar, by the radius that you choose: `5` is a light frost, `30` hides the shapes. Save the config to see another level.

```lua
wm.bar { blur = 20, background = "#1e1e2e80" }
```

- The blur shows through the see-through parts of `background`. The two last digits of `"#rrggbbaa"` are the opacity.
- Without a `background`, a bar with `blur` takes the dark color, or that of the [theme](#themes), at 60% opacity. An opaque `background` hides the blur.
- Only what the bar paints is blurred: on a bar with `background = "#00000000"`, the blur is behind the nodes that have a background.
- Popups have the same blur.
- [Glass](#glass) has its own blur, so `blur` and `material` on the bar are an error. On a bar with `blur`, leave `material` off the nodes too.
- It uses a function of macOS that Apple does not document, so a new macOS can break it. The bar then shows with no blur.

## Hide the menu bar of macOS

```lua
wm.config { menubar = { hide_native = true } }
```

wm covers the menu bar of each display with the wallpaper under it, and the bars may start at the top of the screen. Add `bar:widget("apple")` for the Apple menu, `bar:widget("indicator")` for the [workspace indicator](#workspace-indicator) and `bar:tray()` for the icons, the icon of wm among them. `wm set menubar.hide_native false` shows the menu bar again, and so does quitting wm.

- The wallpaper in the cover needs **Screen Recording**; without it the strip is black. The cover reads it again every 5 seconds and when the space changes.
- macOS still keeps windows out of the strip. A bar thinner than the menu bar leaves a gap above the windows.
- The menus of the focused app are not on screen. A click on the `front_app` widget shows them, as `wm menu` does.
- A native fullscreen space keeps the menu bar of macOS.
- macOS hides the icons at the left of the menu bar when the menus of the front app need the room, covered or not. `wm doctor` names them. `menubar = { compact = true }` makes macOS put less room around each icon (about 120 points for 15 icons); it takes effect after you log out. `compact = false` gives the room back. An analog clock (System Settings > Control Center > Clock Options) frees about 110 points more.

## Items

`bar:item(id, spec)` adds an item: a box with an icon and a label.

- An item has `padding = { 0, 6 }` unless the spec says otherwise, so neighbours are 16 points apart.
- `icon` is `"sf:<name>"` for an SF Symbol, or any text, such as an emoji. `label` is text.
- `icon_color`, `label_color`, `color`, `background`, `padding`, `radius` and the other [node keys](#nodes) set the look.
- `script(item, payload)` runs when the config loads, every `update` seconds and on each of `events`. `payload` is the event, or `nil`.
- `command` is a shell command, run at the same times. Its output, without the last newline, is `item.output` and the label. With a `script` too, the script is `script(item, output, status)`. A run does not start while the one before is going. A command that takes more than 10 seconds is stopped.
- `item:set { label = "ok", color = "#a6e3a1" }` changes it.

## Widgets

`bar:widget(name [, spec])` adds a built-in widget. The spec takes the keys of an item (`color`, `padding`, `update` and so on), which replace those of the widget.

```lua
bar:left(function() bar:widget("workspaces", { always = { 1, 2, 3 } }) end)
bar:center(function() bar:widget("front_app") end)
bar:right(function() bar:widget("clock", { format = "%H:%M" }) end)
```

| Widget | Shows | Extra keys | Mouse |
| --- | --- | --- | --- |
| `apple` | the Apple logo | | click: the Apple menu |
| `workspaces` | each workspace with the icons of its windows: those with windows, the one in focus (in a bordered pill) and those of `always` | `always = { 1, 2 }`, `active = { background, color, border_color, border_width }` | click on a workspace: go to it; click on an icon: focus that window; drag an icon onto a workspace: send the window there |
| `indicator` | the text of the menu bar icon of wm, as `T:1 2 5`: see [Workspace indicator](#workspace-indicator) | `active = { background, color, border_color, border_width }` | click: the menu of that icon (`wm menu wm`) |
| `front_app` | the app of the focused window | | click: all the menus of the app |
| `theme` | a palette button | | click: the theme picker (`wm theme pick`) |
| `notifications` | a clock button | | click: Notification Center, through the clock of the menu bar (Accessibility) |
| `clock` | the day of the month as the icon, and the time | `format` as in date-fns, with other zones as in Calendr (default `HH:mm`; see `wm.date` in the [Lua API](/docs/lua-api)), like `HH:mm \| HH:mm@GMT-5 'work'`; a format with `%` is one of `os.date`; `icon` in place of the day; `calendar = false` | click: a month of Calendar with your events, holidays in red (`wm calendar`); with `calendar = false`, Notification Center |
| `battery` | the charge; hidden without a battery | `icons`: charging, full, high, half, low, empty | click: the Battery menu of macOS; `native = false`: a popup of wm |
| `volume` | the volume of the output device | `icons`: muted, low, medium, high | click: the Sound menu of macOS (or Control Center); `native = false`: a popup with a slider and Mute; right click: mute; scroll: louder or quieter |
| `wifi` | whether Wi-Fi is on and has an address | `interface` (`en0`); `icons`: connected, disconnected, off | click: the Wi-Fi menu of macOS; `native = false`: a popup with the network and Turn Wi-Fi On or Off |
| `cpu`, `memory` | the use, in percent | | click: Activity Monitor |
| `now_playing` | the track that Spotify or Music plays; macOS asks for permission once | | click: play or pause |

**Icons.** `icon = "sf:<name>"` replaces the icon of any widget. A widget whose icon changes with its state takes `icons`, one icon for each state:

```lua
bar:widget("battery", { icons = { charging = "sf:bolt.fill", low = "sf:exclamationmark.triangle" } })
bar:widget("clock", { icon = "sf:calendar" })
bar:tray { icons = { Raycast = "sf:command", wifi = "sf:antenna.radiowaves.left.and.right" } }
```

The tray shows such an icon in place of the picture of the real one; the click and the drag stay the same. Your editor completes the names of the SF Symbols (`wm lsp` sets it up): the list comes from the macOS that built wm, made by `scripts/sf-symbols.sh`.

To change what a click does, give `on_click` in the spec:

```lua
bar:widget("volume", { on_click = function() wm.press("mute") end })
```

Each widget is a Lua function in `wm.ui.widgets`, written with this API. Add your own there, or replace one.

The `workspaces` and `front_app` widgets show the same on every display of the bar.

### Calendar

A click on the `clock` widget opens a month under it. `wm calendar` opens the month at the top of the screen, at the position of the pointer from left to right. A second click or command, or a click outside, closes it. Dots in the colors of the calendars mark the days with events, holidays are red (the events of a calendar whose name says holiday, feriado, festivo, Feiertag, férié or festività) and today has the accent color. The events of the selected day are below the month; a click on one opens Calendar.

| Key | Does |
| --- | --- |
| ←, →, ↑, ↓ | select another day |
| Page Up, Page Down | the month before or after |
| `t` | today |
| Escape | close |

The first time, macOS asks for access to **Calendar**. Without it the panel shows **Open Privacy Settings…** (System Settings > Privacy & Security > Calendars).

## Workspace indicator

`bar:widget("indicator")` shows what the menu bar icon of wm shows, so you keep it when a bar [covers the menu bar](#hide-the-menu-bar-of-macos).

```lua
wm.config { menubar = { workspaces = "current", current = "{mode}:{name}" } }   -- T:1
bar:left(function() bar:widget("indicator") end)
```

- The text follows [`wm.config { menubar }`](/docs/features#menu-bar) and `wm menubar set`. The workspace in focus is in a bordered pill; `active` changes its look.
- A click opens the menu of the wm icon at the pointer: Tile Windows, Reload Config, Setup, Shortcuts, Doctor, Open Config Folder and Quit, with the workspace, config errors and Secure Input at the top. `on_click` in the spec replaces it.
- As the icon does, it shows `...` while a key sequence waits, the name of a binding mode, and a lock while macOS Secure Input is on.
- `wm.query("menubar")` gives the pieces, and the `menubar_changed` event tells when they change.

## Themes

`wm theme pick`, or a click on the `theme` widget, opens the theme picker: type to search, ←/→ or Tab to move, Enter to apply, Esc to close. `wm theme set <name>` does the same from a script, `wm theme list` lists the themes and `wm theme set none` goes back to the colors of the config alone. The choice is kept in `$XDG_STATE_HOME/wm/theme` (else `~/.local/state/wm/theme`) and survives a restart.

The themes: catppuccin-mocha, catppuccin-macchiato, catppuccin-frappe, catppuccin-latte, tokyo-night, tokyo-night-storm, tokyo-night-day, gruvbox-dark, gruvbox-light, nord, dracula, rose-pine, rose-pine-moon, rose-pine-dawn, one-dark, solarized-dark, solarized-light, everforest, everforest-light, kanagawa, monokai, github-dark, ayu-mirage and nightfox.

A theme gives the colors that the config does not set: a color that you write still wins.

- The bar: `background` and `color`, the look of the active workspace in `workspaces` and `indicator`, and of the focused window in `workspaces`.
- The overlays (`appearance`): `theme` (dark or light), `accent`, `background`, `foreground`, `secondary`, `selection` and `border`.
- The border of the focused window, the tab indicator, and the hints.

The config reads the colors of the theme in `wm.theme` (nil without one): `background`, `surface`, `foreground`, `muted`, `accent`, `red`, `orange`, `yellow`, `green`, `cyan`, `blue`, `purple`, plus `name` and `dark`.

```lua
bar:item("build", { label = "ok", color = wm.theme and wm.theme.green or "#a6e3a1" })
```

The pictures of the tray are those of the menu bar of macOS, so they keep its colors: with a light theme, turn macOS to light too.

### Colors for other apps

wm can give the colors of the theme to your terminal and your editor. Name the apps, and each `wm theme pick` or `wm theme set` changes them too.

```lua
wm.config { theme = { apps = { "ghostty", "kitty", "tmux", "neovim" } } }
```

wm writes one file for each app in `~/.local/state/wm/themes/` (`$XDG_STATE_HOME/wm/themes/`) and never edits the config of the app. Include
the file there once, at the end:

| App | In its config | Open windows change |
| --- | --- | --- |
| `ghostty` | `config-file = ?/Users/<you>/.local/state/wm/themes/ghostty` | at once |
| `kitty` | `include ${HOME}/.local/state/wm/themes/kitty.conf` | at once |
| `tmux` | `source-file -q ~/.local/state/wm/themes/tmux.conf` | at once |
| `neovim` | `pcall(dofile, vim.fn.expand("~/.local/state/wm/themes/neovim.lua"))` | at once (Neovim 0.10 or later) |

`wm theme set none` empties these files. The app shows its own colors after a restart.

**Your own templates.** For any other app, write a file with placeholders:

```lua
wm.config { theme = { templates = {
  { input = "~/.config/wm/templates/sketchybar.sh", output = "~/.config/sketchybar/colors.sh", run = "/opt/homebrew/bin/sketchybar --reload" },
} } }
```

```sh
BAR_COLOR=0xff{{background.strip}}
LABEL_COLOR=0xff{{foreground.strip}}
ACCENT_COLOR=0xff{{accent.strip}}
```

- Placeholders: `background`, `surface`, `foreground`, `muted`, `accent`, `red`, `orange`, `yellow`, `green`, `cyan`, `blue`, `purple`, the terminal
  colors `color0` to `color15`, `name` and `mode` (`dark` or `light`). `{{accent.strip}}` is the color without `#`.
- `run` is a shell command. It runs only when the output changed.
- A file of yours that is at `output` already is kept next to it as `<name>.before-wm`. A link stays a link.
- A placeholder that does not exist, or an input that is missing, shows a message and leaves the output as it is.
- Without a theme, wm does not touch the output.

## Tray

`bar:tray([spec])` shows the icons of the menu bar of the main display, those of other apps and those of macOS. A click is a real click on the real icon, so apps that ignore Accessibility (Tauri apps, Calendr) open too. With [`menubar.hide_native`](#hide-the-menu-bar-of-macos), the menu opens under the icon of the bar: see [Menus under the icons](#menus-under-the-icons).

```lua
bar:right(function()
  bar:tray { exclude = { "clock", "wm" } }                 -- 5 icons in the bar, the others behind a button
  bar:tray { inline = { "Raycast", "wifi" } }              -- these in the bar, the others behind a button
  bar:tray { limit = 8 }                                   -- the first 8 in the bar, the others behind a button
  bar:tray { collapsed = true }                            -- all of them behind a button
end)
```

At most `limit` icons stay in the bar, 5 unless you set another number; the others are in a dropdown that the button opens. `limit = 0` puts all of them there, and a large number such as `limit = 100` keeps them all in the bar.

The button (a chevron) is at the left of the icons and shows only when some icons are behind it.

**Move an icon** as in the menu bar of macOS: hold Cmd or Alt and drag it to another place in the bar, onto the chevron or into the open panel (to hide it there), or from the panel onto the bar. When all the icons are in the panel, drop one just right of the chevron: a line shows where it goes. A drop on the left half of an icon puts it before that icon, on the right half after it. The order is kept in `~/.local/state/wm/tray-order.txt` (`order_file` changes the path) and wins over `inline`; icons that no drag has placed follow `inline` and `limit`. The bar never has more than `limit` icons: an icon that you drag into a full bar sends the last one to the panel. Delete the file to start over. This changes the bar of wm, not the menu bar of macOS. A click on it opens a panel with them, five in a row.

`only`, `exclude` and `inline` take app names, bundle ids or icon names (`wifi`, `battery` and `clock` for those of macOS). To see them: `wm.on("config_reloaded", function() for _, e in ipairs(wm.query("tray")) do wm.log(e.id, e.app_name, e.name) end end)`.

- macOS hides the icons at the left of the menu bar when the menus of the front app need the room. An icon that the bar showed before stays, with its last picture. A click on it first makes wm's own icon narrower, which can give it the room back. See `menubar.compact` [above](#hide-the-menu-bar-of-macos).
- macOS has no way to move the icons, so the bar shows a picture of each one, taken every 2 seconds. This needs **Screen Recording**; when it is missing, wm opens its pane of System Settings once after each start, and macOS applies it after a restart of wm. Without it the bar shows the icon of the app, or a symbol for an icon of macOS, which does not change with the state (the battery level, for one).
- Finding and pressing the icons needs **Accessibility**. `wm doctor` shows both permissions.
- The pictures keep the colors that they have in the menu bar, so pick a `background` that they show on.
- To hide the real menu bar, use [`menubar.hide_native`](#hide-the-menu-bar-of-macos). An icon that does not fit in the menu bar (behind the notch, for one) is not shown.
- The pictures use windows of macOS that Apple does not document, so a new macOS can break them.

A click on `wifi`, `battery` or `volume` opens the menu of macOS, under the widget. `volume` opens the Sound menu when the menu bar has the Sound icon (System Settings > Menu Bar > Sound), else Control Center. With `native = false` they open popups of wm instead: the level, the power source, the time left and Low Power Mode; a volume slider and Mute; the network and Turn Wi-Fi On or Off. The Wi-Fi popup shows the name of the network only when macOS gives it to wm (it needs the Location permission); otherwise it shows the address.

### Menus under the icons

macOS opens the menu of an icon under the real icon, and has no API to move a menu or an icon. While the menu bar is covered, a click on an icon of the bar therefore moves the real icon first: wm widens or narrows its own icon, which moves every real icon left of it, until the real one is under the icon you clicked. Then it clicks. When the menu closes, wm's icon gets its width back. The real icons are under the cover, so you do not see them move.

wm never moves the pointer. It clicks where the pointer is when the real icon is under it; else it sends the click to the app alone, and when no menu opens, it presses the icon through Accessibility.

- The width of wm's icon only moves icons to the left. A real icon that is left of the icon you clicked (often one that you dragged out of the panel) stays where it is, and its menu opens there. To have it open under the bar, put the real icon further right in the menu bar of macOS: hold Cmd and drag it, with `hide_native` off for a moment.
- macOS shows no icon left of the [notch](#the-notch), so the menu of an icon that the bar draws there opens right of it.
- An icon cannot go right of Control Center and the clock. A widget further right gets the nearest place; a wide menu (Wi-Fi, Sound) is pushed in from the edge of the screen in both cases.
- wm needs its own icon in the menu bar for this (System Settings > Menu Bar). Without it, menus open where the real icon is.
- `wm bar press <id> --at <x>` does the same from a script.

## Nodes

For other shapes, build a tree with `wm.ui` and add it with `bar:add(node)`.

```lua
bar:center(function()
  bar:add(wm.ui.row { id = "music", spacing = 6, padding = { 4, 8 }, background = "#313244", radius = 6,
    wm.ui.icon { symbol = "music.note" },
    wm.ui.text { id = "song", text = "nothing", max_width = 200 },
    on_click = function(e) wm.press("play") end,
  })
end)

wm.ui.find("song"):set { text = "a song" }
```

- Kinds: `row`, `column`, `box` (a row, or a column on a vertical bar), `text` (`text`), `icon` (`symbol`, `app` (a bundle id, for its icon) or `text`), `image` (`path`), `alias` (`item`, a [tray](#tray) icon), `slider` (`value`, 0 to 100, and `on_change(e)` with `e.value`) and `spacer`.
- Keys of every node: `id`, `spacing`, `padding`, `align` (`start`, `center`, `end`, `stretch`), `grow`, `width`, `height`, `min_width`, `max_width`, `min_height`, `max_height`, `color`, `background`, `material` ([Glass](#glass)), `radius`, `border_color`, `border_width`, `font`, `font_size`, `font_weight`, `hidden`, `drag` and `popup`.
- `color` and the font keys pass to the children.
- When the left and right groups do not both fit, the right one stays whole and the left one cuts its last texts. Icons keep their size, so a bar that is much too full still overlaps. The center group does not give way. On a display with a [notch](#the-notch) it is at the right.
- A `spacer`, or a node with `grow`, takes the free room of its container. The container needs a size of its own (`width`, or `grow`), because a group is only as large as its content.
- A node has `set`, `add`, `clear` and `remove`.

## Mouse

- `on_click(e, node)`: `e.button` is `left`, `right` or `middle`.
- `on_scroll(e, node)`: `e.delta` is `1` (up or left) or `-1`.
- `on_hover(e, node)`: `e.inside` is `true` when the pointer enters and `false` when it leaves.

The deepest node under the pointer that has the handler gets the event.

### Drag and drop

A node with `drag = <text or number>` can be dragged with the left button. With `drag_mods = { "cmd", "alt" }`, one of those keys must be held, so that a plain drag stays a click. The node under the pointer that has `on_drop(e, node)` gets an outline, and `e.data` is the `drag` value when the button comes up there. `e.after` is `true` when the pointer was in the second half of the node. A movement of a few points is still a click.

```lua
bar:add(wm.ui.text { text = "file", drag = "report.pdf" })
bar:add(wm.ui.text { text = "trash", on_drop = function(e) wm.log("drop " .. e.data) end })
```

### Popups

A node with `popup = <node>` opens that tree in a panel that grows out of the bar, under the node, when it is clicked. Its corners on the side of the bar are square, so it reads as part of the bar. A second click, a click outside the panel, a click on a menu bar icon in it, or a click on a node with `closes = true` closes it. The panel takes the background, the `material` and the `blur` of the bar when its node has none. With Reduce Motion on, it opens without the animation. Change what is in it with the usual `add`, `clear` and `set`; the `popup` key itself is set only when the node is made.

```lua
bar:item("power", { icon = "sf:power", popup = wm.ui.column { padding = 8, spacing = 6, radius = 8,
  wm.ui.text { text = "Sleep", on_click = function() wm.exec("pmset sleepnow") end },
} })
```

## From a script

```sh
wm bar set load label=high color='#f38ba8'   # change a node by its id
wm bar trigger mail unread=3                 # run wm.on("mail") and the items with events = { "mail" }
```

The bar is made again on each config reload, so `wm bar set` lasts until then.
