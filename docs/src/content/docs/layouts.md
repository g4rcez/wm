---
title: "Layouts"
description: "Scrolling, tiling, master, monocle, grid and floating layouts, layouts in Lua, templates, special workspaces, sticky windows, windows on top and zen."
group: Layouts
order: 1
---
## Choosing a layout

Set `layout = "<layout>"` in `wm.config`, or per workspace with `wm.workspace`. Switch the focused workspace with
`wm layout set <layout>`. Run `wm help <command>` for flags.

`wm layout set toggle scrolling master` goes to the next layout of the list each time, and around. A workspace with another
layout takes the first one. Your own layouts work in the list too.

```lua
wm.bind("alt-t", "layout set toggle scrolling tiling master")
```

| Layout | What it does | Switch | Config key |
|---|---|---|---|
| Scrolling | Columns on a strip that moves sideways. | `wm layout set scrolling` | `scrolling` |
| Tiling | A new window splits the focused one. | `wm layout set tiling` | `tiling` |
| Master | A master area and a stack. | `wm layout set master` | `master` |
| Monocle | One window fills the workspace. | `wm layout set monocle` | none |
| Grid | Every window has the same size. | `wm layout set grid` | none |
| Floating | Windows float by default. | `wm layout set floating` | none |
| [Your own](#your-own-layout) | A Lua function places the windows. | `wm layout set <name>` | none |

`layout rotate cw` and `layout rotate ccw` move every window one slot around the layout, in every layout. The slots keep their
sizes.

## Scrolling

Columns sit on a strip. A column can hold a stack of windows or tabs.

| Command | What it does |
|---|---|
| `layout column width <fraction\|cycle>` | Sets the column width. `cycle` walks `scrolling.presets`. |
| `layout column match`, `layout balance` | Set column widths. `balance` fits every column of both strips on screen, however many there are (the smallest width of a resize does not apply), takes a maximized column back to its share, gives the windows of a stack the same size, puts the vertical zone back to its configured width and scrolls both strips to their start. They stay there until the focus moves, also with `center = "always"`. |
| `layout column expand` | Grows the column into the free room. |
| `layout column move <first\|last\|n>` | Moves the column. `n` counts from 1; too large means last. |
| `layout column center`, `center-visible` | Scroll the strip. |
| `focus column <first\|last\|n>`, `focus stack <first\|last\|n>` | Focus a column, or a window of the current column. |
| `focus next`, `focus prev` | Walk all windows in layout order, also in tiling. |
| `layout stack join [side]`, `leave [side]` | Put the window in the column on its left, or take it out. `join right` goes to the bottom of the right column; `leave left` makes a new column on the left. |
| `layout stack tabs`, `equalize` | Show the column as tabs, or as a stack again; even out the heights. A column with one window makes tabs with the column before it, or the next one. |
| `focus tab <next\|prev\|1-9>` | Focus another tab of a tabbed column. `next` and `prev` go around. |
| `layout stack height <fraction\|cycle>` | Gives the window a share of the column. |
| `window maximize` | Grows the column to the whole zone. Again to restore. A stack shows as tabs while it is maximized, and maximized windows that you group stay maximized. |
| `window send workspace <name> --column` | Sends the whole column (also `window send monitor <monitor> --column`). |
| `window send-tab workspace <name>` | Sends only the active tab of an app with native tabs (it presses "Move Tab to New Window"). `app send <app> workspace <name>` sends every window of an app. Neither changes the view, unless you add `--follow`. |
| `layout strip orientation <horizontal\|vertical\|auto\|toggle>` | Turns the strip of this workspace. |
| `layout strip side <left\|right\|toggle>`, `focus strip <horizontal\|vertical\|other>` | Move or focus the [second strip](#two-strips). |

| Config key | Effect |
|---|---|
| `scrolling.visible_columns = 3` | With 2 or more columns but fewer than 3, columns grow to fill the screen. 0 is off (default). |
| `scrolling.single_window_fit` | `"fill"` (default): a lone column fills the screen until you set its width. `"keep"` keeps its width. |
| `scrolling.orientation` | `"horizontal"` (default), `"vertical"` (rows scroll up and down) or `"auto"` (vertical on a monitor taller than wide). Also in a workspace's `layout_options`. |
| `wrap_focus = true` | `focus`, `move` and `swap` go around at the edge, like `--wrap`. Default false. |
| `tab_indicator.enabled = false` | Turns off the bar with one segment per tab. |

The strip does not loop unless `wrap_focus` or `--wrap` is set.

`layout strip orientation` wins over `scrolling.orientation` on its workspace. It stays through a config reload and goes away when the workspace takes another layout.

```lua
wm.bind("alt-o", "layout strip orientation toggle")
```

### Two strips

A workspace can have two sections that scroll on their own: the main strip of columns, and a second strip of rows in a zone at one side. The zone shows while it has a window; with only one strip in use, that strip fills the screen.

```lua
wm.config { scrolling = { vertical = { side = "right", width = 0.3, row_height = 0.5 } } }
wm.bind("alt-v", "window send strip vertical")
wm.bind("alt-shift-v", "window send strip horizontal")
wm.bind("alt-tab", "focus strip other")
wm.bind("alt-ctrl-v", "layout strip side toggle")
```

- `window send strip vertical` opens the second section; `horizontal` brings a window back.
- `focus strip` goes to the window of that strip that had the focus last. `focus` and `move` toward the other zone cross over too.
- `resize width` on a row sets the width of the zone; `layout balance` takes it back to `width`. `layout strip side` moves the zone for this workspace.
- The names `horizontal` and `vertical` mean the main strip and the second strip. When the main strip runs vertically (`orientation`), the whole picture is turned: the second strip is at the bottom (`side = "right"`) or the top (`"left"`), it scrolls sideways, `width` is its share of the screen height and `resize height` sets it.

## Tiling

| Command | What it does |
|---|---|
| `layout preselect <left\|right\|up\|down>` | The next window splits the focused one on that side, once. |
| `layout split ratio 0.7` | Gives the focused window 70% of its split. Use 0.1 to 0.9, or `+0.1`. |
| `layout split root` | Makes the window a child of the root split (half the screen). |
| `layout split toggle`, `layout split swap` | Flip the split; swap its two sides. |
| `layout flip` | Turns every split from side by side to stacked, and back. |
| `window pseudo` | Keeps the window at its size, centered in its tile (tiling layout). Again to tile it. Another layout ends it. |

`move <dir>` already swaps a window with its neighbour.

| Config key | Effect |
|---|---|
| `tiling.smart_split = true` | A new window splits the tile under the pointer, on the side nearest to the pointer. |
| `tiling.split_under_pointer = true` | A new window splits the tile under the pointer, not the focused one. Needs no `smart_split`. |
| `tiling.force_split = "first"` | New windows go on the left or top. |
| `tiling.split_width_multiplier = 2` | Keeps columns on an ultrawide screen before the first stacked split. |

### Tab groups

Several windows can share one tile. One of them shows, and the others wait under it.

| Command | What it does |
|---|---|
| `layout stack join <left\|right\|up\|down>` | The window becomes a tab of the tile on that side (left without a side). |
| `layout stack leave <left\|right\|up\|down>` | The tab gets its own tile on that side of the group (right without a side). |
| `layout stack tabs` | The tile and the tiles that share its split become one group. On a group, it makes tiles again, in tab order. |
| `focus tab <next\|prev\|1-9>` | Focuses another tab. `next` and `prev` go around. |

```lua
wm.bind("alt-g", "layout stack tabs")
wm.bind("alt-tab", "focus tab next")
```

- `focus`, `move`, `swap`, `resize`, `layout rotate`, `layout balance` and the tile patterns see a group as one tile. `focus` enters a group at the tab that showed last. `focus next` and `focus prev` also walk the tabs.
- A new window opens beside the group. It does not become a tab.
- A window that you drop on the middle of a group trades places with the tab that shows. Dragging a tab moves that tab only, not the group.
- When the tab that shows closes, the tab that you used before it shows and gets the focus. With one window left, the group is a normal tile again.
- A tab that is minimized, hidden with its app or in native fullscreen leaves its group, and comes back as a tile of its own.
- `window send workspace` sends one tab. Another layout ends the groups of the workspace; `layout undo` brings them back.
- `window maximize` is for the whole group, and maximized windows that you group stay maximized. `layout stack leave` and splitting the group end it.
- With `window pseudo`, all tabs of the group take the size of the tab that shows.
- The [`tab_indicator`](/docs/config) shows the tabs of the focused group. A click on it does nothing. The switcher and the overview show the tabs side by side, and `jump` gives a group one number.
- `layout stack equalize` and `layout stack height` need the scrolling layout.

## Master

A master area and a stack beside it, like dwm and xmonad. A lone window fills the screen.

| Command | What it does |
|---|---|
| `layout master promote` | Swaps the focused window with the master. |
| `layout master count <n\|+n\|-n>` | How many windows are masters. |
| `layout master ratio <ratio\|+n\|-n>` | The ratio. |
| `layout master orientation [place\|next]` | Where the master area is. |

| `master` key | Effect |
|---|---|
| `orientation` | `left` (default), `right`, `top`, `bottom` or `center` (master in the middle, stack on both sides). |
| `ratio` | Share of the screen along the split, 0.1 to 0.9. Default 0.55. |
| `count` | Number of masters. Default 1. They share the area equally. |
| `new_window` | `"stack"` (default): top of the stack. `"master"`: becomes the master. |

`resize width` (or `height`) and the mouse move the divider; `layout balance` sets the ratio to 0.5. `layout master count`, `ratio` and `orientation` act on the workspace and need no window in focus. A changed config wins when it reloads.

## Monocle

One window at a time fills the workspace inside the gaps; the others wait out of sight. Nothing is configurable. `focus next|prev` (or `left|up`, `right|down`) bring the next or previous window into view, `move`, `swap` and `layout rotate` change the order, and floating windows stay above it. With `gaps = { smart = true }` the window has no gaps. The menu bar letter is `O`.

## Grid

Every window has the same size, in rows from the top left. wm picks the columns and rows whose windows have the shape closest to that of the screen, so a monitor taller than wide gets more rows. A last row that is not full sits in the middle.

| Windows | Wide screen (columns × rows) | Tall screen |
|---|---|---|
| 2 | 2 × 1 | 1 × 2 |
| 3, 4 | 2 × 2 | 2 × 2 |
| 5, 6 | 3 × 2 | 2 × 3 |
| 7, 8, 9 | 3 × 3 | 3 × 3 |

Nothing is configurable. `focus`, `move`, `swap` and `layout rotate` work as in the other layouts; `resize` does nothing, and `layout balance` puts a window that you resized back in its cell. A dragged window changes places with the one it is dropped on. The menu bar letter is `G`.

```lua
wm.workspace("chat", { layout = "grid" })
```

## Floating

`wm layout set floating` floats every window of the workspace where it is, and new windows float in the frame that tiling would give them. A window that the old layout kept out of sight (monocle, a column scrolled off the screen) floats on the screen. `layout set` with the layout that the workspace already has changes nothing. A rule or `window remember` keeps the place of a window. Switching to another layout leaves windows floating; only later windows tile. `workspace float-all off` tiles them all. The menu bar letter is `F`.

Floating windows are part of the focus order of every layout, and they are always at its end, after the tiled windows. `focus right` and `focus down` go on from the last tiled window to the first floating one, then through the floating windows (by window id). `focus left` and `focus up` go back, and from the first floating window to the last tiled one. At the end of the order the focus stops, or goes around with `--wrap` (`wrap_focus`). Without `--wrap` it moves to the monitor next to it, if there is one. `focus next` and `focus prev` use the same order.

| Command | What it does |
|---|---|
| `window float [on\|off]` | No argument: floats the window in the middle of its screen at its size (a full-area window gets 60%). `on` and `off` never toggle, so a bind repeats safely. `off` tiles it. |
| `window center` | Floats (a tiled window first) and centers. |
| `window snap <place>` | Places: `left`, `right`, `top`, `bottom`, the four corners, `top-center`, `bottom-center`, `center`. The same place again goes to the next size: half, a third, two thirds (`center`: 60%, 80%, 40%). A tiled window is not floated: it moves one slot toward that side (`center` does nothing). |
| `window move-to <x> <y>` | Top left corner at a point, in points or percent (`50% 10%`). |
| `window place <pattern> <n>` | Floats into cell n of a tile template, from 1 in reading order. A tiled window stays tiled and swaps places with the window at position n. |
| `window rescue` | Moves a mostly off-screen window back into the work area. |
| `window center-all` | For windows that went missing: every window of every workspace comes to the workspace of the focused monitor, floats, keeps its size and piles up in the middle of that monitor. Needs no focused window. Minimized, hidden-app and macOS fullscreen windows are left alone. `workspace float-all off` tiles them again. |
| `move <dir> [points]` | Moves by `points` (40 by default). Stops at the monitor edge. |
| `resize <width\|height\|smart> <+n\|-n>` | Changes size by n points. `smart` changes both sides around the center. |
| `resize <left\|right\|up\|down> <+n\|-n>` | Moves one edge: `+n` outward, `-n` inward. On a tiled window it moves the divider. |
| `resize dir <left\|right\|up\|down> <n>` | Grows for right and down, shrinks for left and up. |
| `workspace float-all [off\|<pattern>]` | Floats every window of the workspace in place. `off` tiles them. With a tile template (`2+1`, `2/3`, `corner-tl`, your own) they float into its cells. Minimized and macOS fullscreen windows are left alone. |
| `window mark <name>`, `window unmark [name]` | Name a window (one window per name), or remove the name. `focus mark <name>` focuses it and `--window mark:<name>` acts on it. Marks last until the window closes. |

`window maximize` keeps a scrolling window in its place in the strip and elsewhere fills the work area inside the outer gaps. `window fullscreen` fills the work area with no gaps and no border. `window native-fullscreen` enters or leaves macOS fullscreen; wm leaves that window out of the layout until it leaves fullscreen. Fullscreen that the app starts itself (the green button, a video player) works the same way: wm keeps managing the window, and it joins the layout again on its workspace. While an app takes a window over a whole display (the start of a fullscreen, before it says so), wm does not write the tile frame back: that would pull the window out of the animation. A window that stays over the whole display without going fullscreen is left as the app has it. A window that is on no Space for up to 2 seconds, as during that animation, is not treated as closed. The same goes for a window that the system still shows but that its app leaves out of its window list (Chromium browsers do this now and then). If the app lists that window again, even much later, it is the same window and returns to its workspace. The windows of a hidden app (Cmd-H) keep their workspace and marks: they leave the layout while the app is hidden (`wm list` marks them `(hidden)`) and join it again on the same workspace when it shows. An app that quits and comes back within 5 minutes (an update, a crash, a quit and an open) gets its windows back on the workspaces where they were: a new window takes the place of the closed window with its title, else of the first one; it floats only when the closed window with the same title floated, so a main window does not inherit the float of a closed popup. A new window of an app that kept running (Cmd-N) opens where you are. A workspace or special workspace that holds only such windows counts as empty for `on_empty` and for hiding the special workspace. A window sent to an empty workspace arrives maximized until another window is tiled there, which ends that maximize (a `window maximize` that you ask for stays); otherwise it joins the layout and `balance` runs (`--tile` joins without either). `layout balance` works in every layout, needs no tiled window in focus, and ends maximize and fullscreen on the workspace, so the result is always visible. It writes the size and position of every tiled window again, even when the layout was already balanced, so a window that you or its app resized goes back to its share. It also brings every floating window of the workspace fully onto the screen, at its own size when that fits. An app that refuses its share (it has a minimum size) keeps the size it takes and moves inside the screen, over its neighbour, instead of sticking out past the edge; `balance` asks it for its share again. `move`, `swap`, `window snap`, `window place` and a swap by the mouse or jump mode on a tiled window do the same: they rearrange the layout and end maximize and fullscreen, so nothing stays hidden.

## Your own layout

`wm.layout(name, function(ctx) ... end)` in `init.lua` makes a layout in Lua. The function returns one cell for each window, and the
name works like the name of a built-in layout.

```lua
wm.layout("columns", function(ctx)
  local cells = {}
  for i = 1, ctx.count do
    cells[i] = { (i - 1) / ctx.count, 0, 1 / ctx.count, 1 }
  end
  return cells
end)

wm.config { layout = "columns" }            -- the default layout
wm.workspace("3", { layout = "columns" })   -- one workspace
wm.bind("alt-c", "layout set columns")      -- a key
```

A layout can follow the focus, and the keys of the master layout:

```lua
-- The focused window takes main_ratio of the width, and the others share the rest.
wm.layout("accordion", function(ctx)
  if ctx.count == 1 then return { { 0, 0, 1, 1 } } end
  local small = (1 - ctx.main_ratio) / (ctx.count - 1)
  local cells, x = {}, 0
  for i = 1, ctx.count do
    local width = i == (ctx.focused or 1) and ctx.main_ratio or small
    cells[i] = { x, 0, width, 1 }
    x = x + width
  end
  return cells
end)

wm.bind("alt-equal", "layout master ratio +0.05")
wm.bind("alt-minus", "layout master ratio -0.05")
```

| `ctx` field | Meaning |
|---|---|
| `count` | How many windows need a cell. At least 1. |
| `width`, `height` | The size of the screen without the outer gaps, in points. |
| `focused` | The place of the focused window, from 1. `nil` when the focus is on a floating window or on another workspace. |
| `main_count`, `main_ratio` | Two numbers for your layout. They start at `master.count` and `master.ratio` of the config, and `layout master count` and `layout master ratio` change them for the workspace. |

- **Cells.** A cell is `{ x, y, width, height }` as fractions of the screen, as in [tile patterns](#templates-and-tile-patterns). The first cell is
  for the first window. Return exactly `ctx.count` cells. Each one stays inside 0 to 1, and is at least 0.01 wide and high. wm adds
  the gaps. Cells may overlap: the focused window is in front.
- **Commands.** `focus`, `move` and `swap` go by the position of the windows, and `layout rotate` turns their order. When windows
  overlap, use `focus next` and `focus prev`. `resize`, resizing with the mouse and tile patterns do nothing, as in the grid. A
  dragged window changes places with the one it is dropped on.
- **Names.** Letters, digits, `-` and `_`, starting with a letter. A name of a built-in layout, or the same name twice, is a config
  error. `wm.layout` must come before the first use of the name in `init.lua`. The names also work in `settings.toml`, when you write
  them there by hand: `wm config set`, `wm rules add` and the Settings window take the built-in layouts for a new value.
- **The function only computes.** `wm.dispatch`, `wm.exec`, `wm.query` and the other functions that change or ask something raise an
  error inside it. `wm.log` works. wm runs the function again when a value of `ctx` changes, and after a config reload.
- **It never blocks wm.** wm asks for the cells in the background and moves the windows when they come. The windows keep their
  places for up to 0.2 seconds; after that they show as a grid until the cells are there.
- **Errors.** The function may run for 50 milliseconds. When it is slower, fails or returns wrong cells, the windows keep the last
  good cells, or show as a grid. wm shows one notification and writes one line to `wm logs` (source `lua`) for each layout, until it
  works again or the config reloads.
- **A layout that is gone.** When a reload removes a `wm.layout`, its workspaces take the layout that the config gives them (the
  default layout, or the one of `wm.workspace`). The windows stay.
- **An older wm.** A version without `wm.layout` cannot read a saved state with such a layout. It keeps a copy of the file and
  starts with a fresh layout. A state without one is not affected.

The menu bar letter is the first letter of the name, in upper case. `menubar.modes` can give it another text.

## Templates and tile patterns

`layout tile <pattern>` makes the focused window and the windows after it fill one screen in a fixed pattern. With no pattern
it opens a picker. `layout tile chain` goes back to single columns.

- Scrolling: the focused window and the ones after it (or before, when too few). It is one block in the strip.
- Tiling: all tiled windows of the workspace. With more windows than cells, the first ones in the layout (and the focused one) take the cells and the others float where they are. With fewer, they tile the part of the pattern that fits them (`4` with two windows: the top half, side by side) and the rest of the screen stays empty. When no part fits (`1+2` with two windows), they float into the first cells, as `workspace float-all <pattern>` does. A floating window in focus makes no difference: the tiled windows of the workspace are used.
- Scrolling with fewer windows in the strip than the pattern has cells: they float into the first cells.

| Pattern | Windows | Picture |
|---|---|---|
| `2`, `3`, `4`, `6` | 2, 3, 4, 6 | side by side, three in a row, two by two, two rows of three |
| `5` | 5 | three on top, two below |
| `2+1`, `1+2` | 3 | two stacked left and one tall right, and the mirror |
| `2/3`, `3/4`, `1/4` | 2 | first window takes two thirds, three quarters, one quarter of the width |
| `2v`, `3v` | 2, 3 | one over the other, three in a column |
| `2/3v` | 2 | first window takes two thirds of the height |
| `1-over-2`, `2-over-1` | 3 | one wide window on top and two below, and the mirror |
| `1/2/1` | 3 | a quarter, a half, a quarter |
| `corner-tl`, `corner-bl` | 3 | a large window (two thirds by two thirds) in the upper or lower left corner |
| `center` | any | windows share the middle two thirds of the width (tiling only) |
| `chain` | - | single columns again; removes the margin of `center` |

`center` is a frame, not a grid: it lays the windows out in the middle two thirds. A grid applied after it, or `layout tile chain`, fills the whole width again. In the tiling layout the picker also has `g` (draw): drag a rectangle on a grid of 8 by 6 cells and the tiled windows share it. wm keeps up to 24 frames in `custom-templates.json` next to `state.json`; they work with `layout tile frame-<column>-<row>-<width>x<height>-of-8x6`.

`templates` in `tiling` and in `scrolling` replaces the picker and menu list for that layout. Without it, the layout lists the
eighteen built-in ones. `wm.templates` has them all: `two`, `three`, `four`, `five`, `six`, `stack_left`, `stack_right`,
`two_thirds`, `three_quarters`, `one_quarter`, `two_rows`, `two_thirds_tall`, `three_rows`, `one_over_two`, `two_over_one`,
`sidebars`, `corner_top_left`, `corner_bottom_left` and `centered`.

```lua
wm.config {
  scrolling = {
    templates = {
      wm.templates.two_thirds,
      { name = "70/30", key = "s", title = "Focus 70%", cells = { { 0, 0, 0.7, 1 }, { 0.7, 0, 0.3, 1 } } },
    },
  },
}
```

| Field | Meaning |
|---|---|
| `name` | What `layout tile <name>` takes. No spaces, not `chain`, unique in the list. |
| `key` | Optional. `a-z` or `0-9`, not `c`, unique. Picks it in the picker. |
| `title` | Optional. Menu bar text (default: the name). |
| `cells` | `{ x, y, width, height }` as fractions of the screen, in reading order. Two or more, straight cuts, no overlap. |
| `area` | Optional. The part of the screen the cells fill. One cell `{ 0, 0, 1, 1 }` with a smaller `area` is a frame like `center` (tiling only). |

`layout tile <name>` also takes a built-in name that your list leaves out. Shell completion lists only the built-in names.

## Undo

`layout undo` goes back to how the workspace was before its last change, and `layout redo` does the change again.

```lua
wm.bind("alt-z", "layout undo")
wm.bind("alt-shift-z", "layout redo")
```

- **What counts.** A swap, a move, a resize, `balance`, a tile pattern, floating or tiling a window, maximize, fullscreen and
  `layout set`, from a command, a key or the mouse. A `wm batch` and a drag count as one change. Scrolling a strip and moving the
  focus do not count.
- **Windows stay put.** Opening, closing or sending a window to another workspace is not a change, and undo never moves a window
  between workspaces. A window that closed since is left out; a window that opened since stays.
- **Limits.** wm keeps 50 steps for each workspace. They end when the daemon stops, and when a config reload changes the layout of
  the workspace.

`wm layout undo <workspace>` acts on another workspace.

## Special workspaces

A scratchpad: one key shows a workspace over the others, the same key hides it.

```lua
wm.bind("alt-s", "workspace special term")                     -- show or hide special:term on the focused monitor
wm.bind("alt-shift-s", "window send workspace special:term")   -- send the window there and show it
wm.workspace("special:term", { layout = "scrolling" })
wm.workspace("special:notes", { on_empty = { cmd = "open -a Notes", app = "Notes", float = true, center = true } })
wm.rule { app = "com.spotify.client", workspace = "special:music" }
```

`on_empty` starts a program the first time you show the workspace, only when it has no window. The window it opens goes to that
workspace, even if you switched away. See [Configuration](/docs/config) for rules.

With `workspaces = "native"` the special workspace shows over the desktop that the monitor shows: its windows move there when it is shown.

The workspace takes the work area with 5% free on each side (`special.size`, 0.9 by default). It hides when you run the command again, switch to a workspace, its last window goes away, or a window of the normal workspace on the same monitor gets focus. Other `special` keys: `backdrop` (a color such as `"#00000066"`, `""` is none) and `hide_on_other_monitor`.

### One window at a time

`wm workspace special <name> --next` shows only one window of the special workspace: first the one that you used last, then the next
one with each press, and around. `--prev` goes the other way. The window keeps its place in the layout, and the others wait out of
sight.

```lua
wm.bind("alt-s", "workspace special term")               -- show or hide all of them
wm.bind("alt-ctrl-s", "workspace special term --next")   -- one at a time
```

- The command without an option hides the workspace, and shows all its windows the next time.
- A focus command or a new window in it changes which window shows. When that window closes, the one used before it shows.
- Sticky windows stay on screen and are not part of the round.
- To give the window the whole area, use `layout = "monocle"` for the workspace.

## Swap two workspaces

`wm workspace swap <name>` exchanges the windows of this workspace with those of another one. Their layouts, sizes, tabs, floating
windows and sidebar groups go with them, and the monitor stays on this workspace. `next`, `prev`, `empty` and `back` work as names too.

```lua
wm.bind("alt-shift-x", "workspace swap next")
```

Run it again to take it back: `layout undo` never moves a window between workspaces, and a swap clears the undo steps of both.
Special workspaces cannot be swapped.

## Balance the workspaces

`wm workspaces balance [count]` spreads the windows over the workspaces so that none has more than one window above another. With
as many workspaces as windows, or more, each workspace gets one window. A window moves only when it has to, and the window that has
the focus keeps it (its workspace is shown). Sticky, minimized, full-screen and special-workspace windows stay.

The workspaces are 1 to `count`, or 1 to the `workspaces` limit of the config when there is no `count`; with neither, the command is
an error. With `workspaces = "native"` they are the first desktops instead. `wm workspaces balance 4` with six windows on workspace 1
leaves 2, 2, 1, 1. A `count` above the limit is an error. Windows on workspaces with a name (`web`) are outside the set, so they move
into it.

## Windows on top

`window on-top` keeps a window above all others, on every workspace of its monitor, at the same place. A tiled window floats first.
Use it for a call, a timer or notes. `window on-top` or `window on-top toggle` again ends it, `on` and `off` set it, and tiling the
window ends it too. You move, resize and snap the window like any other floating window.

```lua
wm.bind("alt-space>t", "window on-top", { description = "Always on top" })
wm.rule { app = "com.apple.calculator", run = "window on-top on" }
```

It is `window sticky` and `window layer 0` in one. `window layer <n>` alone gives a floating window a layer on its own workspace:

| Layer | Place |
| --- | --- |
| `0` | the front, above every other window |
| `1`, `2` ... `2147483647` | behind the layers with a lower number, above every window without a layer |
| `none` (the default) | the window with the focus is in front, as macOS does it |

- Two windows in one layer follow the focus: the last one used is in front.
- `wm list windows` shows the layer, and `window remember`, sessions and a restart of wm keep it. When wm stops, the windows are normal again.
- A window with a layer is never dimmed. It also covers the Dock, Spotlight, the menus of the other apps and apps in full screen, where they overlap.
- A menu or a sheet of the window opens above it. A second window of the same app does not: give it a layer too.
- `wm zen` hides it, like every other window.
- A window with `window private` cannot have a layer.

## Sticky and zen

`window sticky` shows a floating window on every workspace of its monitor (a tiled window floats first). Use it for a chat, a
player or Picture-in-Picture. Run it again to end it; tiling the window ends it too. It follows the workspace the monitor shows, also a special one.
`window remember` keeps it. A remembered or listed sticky window has the workspace it was on at that moment.

`wm zen` shows only the focused window, centered, and moves the others off screen without changing the layout. Focusing another
window shows that one instead. `wm zen` again brings everything back. A fullscreen window wins over it. A restart of the daemon
ends it.

```lua
wm.config { zen = { width = 0.7 } }   -- the width of the window, 0.3 to 1 of the work area
wm.bind("alt-space>shift-z", "zen")
wm.bind("alt-space>shift-s", "window sticky")
```
