---@meta
-- Type stubs for the `wm` Lua API, for lua-language-server (LuaLS). They give completion, hover help and
-- diagnostics for `~/.config/wm/init.lua`. wm never loads this file: it is only a description of the API.
-- Keep it in step with Sources/Scripting (ConfigParsing.swift, LuaState.swift, Chord.swift) and Sources/App.

--- A built-in layout, or the name of a `wm.layout`.
---@alias wm.Layout "tiling"|"scrolling"|"master"|"monocle"|"grid"|"floating"|string
---@alias wm.WorkspaceMode "emulated"|"native"
---@alias wm.CenterMode "never"|"always"|"on-overflow"
---@alias wm.Side "left"|"right"
---@alias wm.Orientation "horizontal"|"vertical"
---@alias wm.TabIndicatorPosition "left"|"right"|"top"|"bottom"
---@alias wm.ColumnDisplay "normal"|"tabbed"
---@alias wm.LabelPosition "top-left"|"top-center"|"top-right"|"center"|"bottom-left"|"bottom-center"|"bottom-right"|"top"|"bottom"|"left"|"right"
---@alias wm.GestureDirection "left"|"right"|"up"|"down"

--- A color as `"#rrggbb"` or `"#rrggbbaa"` (the last pair is the alpha). Other forms are a config error.
---@alias wm.Color string

--- A wm command line, the same text as `wm <command>` in a shell. Any other string is also accepted.
--- An empty string swallows the key. See the "Command line cheat sheet" section of the README, or `wm help`, for all commands.
---@alias wm.Command
---| ""
---| "focus left" | "focus right" | "focus up" | "focus down"
---| "focus left --wrap" | "focus right --wrap" | "focus up --wrap" | "focus down --wrap"
---| "focus back" | "focus urgent" | "focus urgent-or-last" | "focus layer" | "focus layer floating" | "focus layer tiling"
---| "focus next" | "focus prev" | "focus next --wrap" | "focus prev --wrap"
---| "focus column first" | "focus column last" | "focus column 1" | "focus column 2" | "focus column 3"
---| "focus stack first" | "focus stack last" | "focus stack 1" | "focus stack 2" | "focus stack 3"
---| "focus tab next" | "focus tab prev" | "focus tab 1" | "focus tab 2" | "focus tab 3"
---| "focus monitor left" | "focus monitor right" | "focus monitor up" | "focus monitor down" | "focus monitor next" | "focus monitor prev" | "focus monitor last"
---| "focus monitor main" | "focus monitor secondary" | "focus monitor tertiary"
---| "move left" | "move right" | "move up" | "move down" | "move left 100" | "move right 100" | "move up 100" | "move down 100"
---| "swap left" | "swap right" | "swap up" | "swap down"
---| "resize smart +50" | "resize smart -50" | "resize width +50" | "resize width -50" | "resize height +50" | "resize height -50"
---| "resize dir left 50" | "resize dir right 50" | "resize dir up 50" | "resize dir down 50"
---| "resize left +50" | "resize left -50" | "resize right +50" | "resize right -50" | "resize up +50" | "resize up -50" | "resize down +50" | "resize down -50"
---| "workspace back" | "workspace special" | "workspace special --next" | "workspace special --prev" | "workspace swap next" | "workspace swap prev" | "workspace float-all" | "workspace float-all on" | "workspace float-all off" | "workspace float-all 2" | "workspace float-all 3" | "workspace float-all 4" | "workspace float-all 2+1" | "workspace float-all 1+2"
---| "animations" | "animations on" | "animations off" | "animations off overlays" | "animations on overlays"
---| "workspaces balance" | "workspaces balance 2" | "workspaces balance 3" | "workspaces balance 4" | "workspaces balance 5" | "workspaces balance 6"
---| "workspace move monitor left" | "workspace move monitor right" | "workspace move monitor up" | "workspace move monitor down" | "workspace move monitor next" | "workspace move monitor prev" | "workspace move monitor last"
---| "window close" | "window kill" | "window float" | "window float on" | "window float off" | "window center" | "window fullscreen" | "window maximize" | "window native-fullscreen"
---| "window pip" | "window pip on" | "window pip off" | "window pip off --all" | "window pip --corner=top-right"
---| "window private" | "window private on" | "window private off" | "window private toggle"
---| "window on-top" | "window on-top on" | "window on-top off" | "window on-top toggle" | "window layer 0" | "window layer 1" | "window layer 2" | "window layer none"
---| "window sticky" | "zen" | "zen on" | "zen off"
---| "sidebar" | "sidebar open" | "sidebar close" | "sidebar toggle"
---| "expand on" | "expand off" | "expand toggle" | "expand search"
---| "group remove" | "group focus next" | "group focus prev"
---| "window place 2 1" | "window place 2 2" | "window place 2+1 1" | "window place 2+1 2" | "window place 2+1 3" | "window move-to 0 0" | "window move-to 50% 50%"
---| "window snap left" | "window snap right" | "window snap top" | "window snap bottom" | "window snap center"
---| "window snap top-left" | "window snap top-right" | "window snap bottom-left" | "window snap bottom-right"
---| "window snap top-center" | "window snap bottom-center"
---| "window raise-floating" | "window rescue" | "window center-all" | "window unmark" | "window remember" | "window remember --title"
---| "window forget" | "window forget --title"
---| "window send monitor left" | "window send monitor right" | "window send monitor up" | "window send monitor down" | "window send monitor next" | "window send monitor prev" | "window send monitor last"
---| "window send monitor main" | "window send monitor secondary" | "window send monitor tertiary"
---| "window send strip horizontal" | "window send strip vertical"
---| "layout set tiling" | "layout set scrolling" | "layout set master" | "layout set monocle" | "layout set grid" | "layout set floating" | "workspace all tiling" | "workspace all scrolling" | "workspace all master" | "workspace all monocle" | "workspace all grid" | "workspace all floating"
---| "layout set toggle scrolling master" | "layout set toggle tiling scrolling"
---| "layout master promote" | "layout master count +1" | "layout master count -1" | "layout master ratio +0.05" | "layout master ratio -0.05"
---| "layout master orientation" | "layout master orientation left" | "layout master orientation right" | "layout master orientation top"
---| "layout master orientation bottom" | "layout master orientation center"
---| "layout strip orientation toggle" | "layout strip orientation horizontal" | "layout strip orientation vertical" | "layout strip orientation auto"
---| "layout strip side toggle" | "layout strip side left" | "layout strip side right"
---| "focus strip other" | "focus strip horizontal" | "focus strip vertical"
---| "session list" | "session save dev" | "session open dev" | "session open dev --no-launch" | "session delete dev"
---| "layout balance" | "layout flip" | "layout rotate cw" | "layout rotate ccw" | "layout undo" | "layout redo"
---| "layout split toggle" | "layout split swap"
---| "layout column width cycle" | "layout column match" | "layout column center" | "layout column center-visible"
---| "layout column move first" | "layout column move last" | "layout column expand"
---| "layout stack join" | "layout stack join right" | "layout stack join up" | "layout stack join down" | "layout stack leave left" | "layout stack leave" | "layout stack tabs" | "layout stack equalize" | "layout stack height cycle"
---| "layout preselect left" | "layout preselect right" | "layout preselect up" | "layout preselect down"
---| "layout split root" | "layout split ratio +0.1" | "layout split ratio -0.1"
---| "window pseudo"
---| "workspace next" | "workspace prev" | "workspace empty" | "window send workspace next" | "window send workspace prev" | "window send workspace empty"
---| "layout tile" | "layout tile 2" | "layout tile 3" | "layout tile 2+1" | "layout tile 1+2" | "layout tile 4" | "layout tile 5" | "layout tile 6" | "layout tile 2/3" | "layout tile 3/4" | "layout tile 1/4" | "layout tile chain"
---| "menu" | "menu apple" | "menu wm" | "volume toggle" | "volume mute" | "volume unmute" | "palette" | "palette windows" | "palette apps" | "palette tabs" | "palette reset" | "palette commands" | "palette menu" | "palette clipboard" | "palette clear" | "palette forget" | "palette --cmdtab" | "palette --cmdtab --reverse"
---| "switcher" | "switcher next" | "switcher prev" | "switcher commit" | "switcher cancel" | "switcher --all"
---| "overview" | "overview open" | "overview close" | "overview spread"
---| "hints" | "hints open" | "hints close"
---| "scroll" | "scroll open" | "scroll close"
---| "jump" | "jump open" | "jump close" | "jump --swap" | "jump --close"
---| "select" | "select open" | "select close"
---| "mode main"
---| "pointer window" | "pointer monitor"
---| "daemon reload"
---| string

--- A key bind: a command string, or a Lua function that runs when the key is pressed.
---@alias wm.Action wm.Command|fun()

--- Last key of a chord (the part after the modifiers): a letter, a digit, or one of these names.
--- A chord is modifiers and a key joined by `-` or `+`: `"alt-shift-h"`. Modifiers: `alt` (`opt`, `option`), `cmd`
--- (`command`), `ctrl` (`control`), `shift`. A sequence joins chords with `>`: `"ctrl-p>h"`. The last key can be a symbol
--- (`[ ] - = , . / \ ; ' ``): `"cmd-shift-["`, `"cmd-shift--"`.
---@alias wm.Key
---| "esc" | "space" | "tab" | "enter" | "backspace" | "delete"
---| "left" | "right" | "up" | "down"
---| "minus" | "equal" | "comma" | "period" | "slash" | "backslash" | "semicolon" | "quote" | "backtick"
---| "leftsquarebracket" | "rightsquarebracket"
---| "home" | "end" | "pageup" | "pagedown"
---| "f1" | "f2" | "f3" | "f4" | "f5" | "f6" | "f7" | "f8" | "f9" | "f10"
---| "f11" | "f12" | "f13" | "f14" | "f15" | "f16" | "f17" | "f18" | "f19" | "f20"

--- A chord such as `"alt-h"` or a key sequence such as `"ctrl-p>h"` or `"alt-space > t > n"`.
--- The same modifier twice is a double tap: `"alt-alt"`, `"shift-shift"` (not hyper).
--- In one mode a chord cannot be both a bind by itself and the first step of a sequence, and a sequence
--- cannot be the start of a longer one (`a>b` and `a>b>c`).
---@alias wm.Chord string

-- wm.config ------------------------------------------------------------------------------------------------------

--- `outer` as a table: the gap of each side, in points. A side that is absent keeps its value.
---@class (exact) wm.GapSides
---@field top? number >= 0
---@field right? number >= 0
---@field bottom? number >= 0
---@field left? number >= 0

---@class (exact) wm.Gaps
---@field inner? number Points between windows, >= 0. Default 8.
---@field outer? number|wm.GapSides Points between windows and the screen edge, >= 0 (one number: all sides). Default 8.
---@field smart? boolean A workspace with one tiled window has no gaps. Default false.

---@alias wm.SlideStyle "none"|"slide"|"slidevert"

--- The animation of the moves inside a layout: a window that opens, closes or changes size.
---@class (exact) wm.WindowsAnimation
---@field enabled? boolean `false`: these moves jump. Default true.
---@field rate? number Spring stiffness for these moves, >= 0.1. Default: the `rate` of `animations`.
---@field pictures? boolean Slide pictures of the windows and move the real windows once, underneath: smooth with slow apps. The content is still during the slide, and the slide starts after the capture, later than a live move. Needs Screen Recording; without it the windows move live. Default false.
---@field native? boolean Each app draws the moves of its windows itself, as smooth as macOS, and `rate` and `fps` do not apply to them. When a window moves and changes its size at once, one of the two jumps and the other glides. With `pictures`, the pictures win. Default false.

--- The animation of the windows that a workspace switch (`workspaces`) or a special workspace toggle (`special`) shows.
---@class (exact) wm.WorkspaceAnimation
---@field enabled? boolean `false`: the windows jump. With `workspaces = "native"` it asks the Dock for a switch with no slide (macOS draws it, so it may stay). Default true.
---@field rate? number Spring stiffness of the slide, >= 0.1. Default: the `rate` of `animations`.
---@field style? wm.SlideStyle `none`: the windows jump. `slide`: they come in from the right when you go to a later workspace and from the left for an earlier one. `slidevert`: from the bottom. A side with another monitor is not used: the windows jump. Default "none".

--- The fades of the overlays: the window switcher, the overview and the cheatsheet panel.
---@class (exact) wm.OverlaysAnimation
---@field enabled? boolean `false`: the overlays open and close with no fade. Default true.
---@field duration? number Seconds of a fade, 0 to 2; 0 is no fade. Default: `appearance.animation` (0.12).

--- Every animation of wm. `wm animations` shows which ones run and switches them until the next reload.
---@class (exact) wm.Animations
---@field enabled? boolean The master switch: `false` turns off every animation, the overlay fades too. Default true.
---@field overlays? wm.OverlaysAnimation The fades of the switcher, the overview and the cheatsheet.
---@field windows? wm.WindowsAnimation Moves inside a layout.
---@field workspaces? wm.WorkspaceAnimation Windows that a workspace switch shows.
---@field special? wm.WorkspaceAnimation Windows that a special workspace toggle shows.
---@field fps? number Frames per second, 30 to 240; the display caps it (a 60 Hz screen ticks at 60). Default 120.
---@field rate? number Spring stiffness, >= 0.1; higher is faster. A long move ends in about 10 / rate seconds. Default 22.

---@class (exact) wm.Dim
---@field enabled? boolean Darken the windows that do not have the focus. Default false.
---@field amount? number How dark, 0 to 0.9. Default 0.25.
---@field color? wm.Color The color laid over them; its alpha is not used. Default "#000000".

---@class (exact) wm.Border
---@field enabled? boolean Default false.
---@field width? number Points, >= 0. Default 2.
---@field radius? number Points, >= 0. Default 10.
---@field active? wm.Color|wm.Color[] Color of the focused window's border: one color, or a list of two or more for a gradient. Default "#89b4fa".
---@field angle? number Direction of a gradient in degrees, clockwise from up as in CSS: 0 runs from the bottom to the top, 90 from the left to the right. Default 45.
---@field inactive? wm.Color Default "#00000000" (clear).

--- A tile pattern for `layout tile`: the cells are fractions of the screen, in reading order, and must fill it with straight cuts.
---@class (exact) wm.Template
---@field name string What `layout tile <name>` takes. No spaces, not "chain", unique in its list.
---@field key? string One key a-z or 0-9 (not "c") that picks it in the picker. Unique in its list.
---@field title? string Text in the menu bar menu. Default: the name.
---@field cells number[][] Two or more `{ x, y, width, height }`, each 0 to 1. With `area`, one cell `{ 0, 0, 1, 1 }` is also valid (tiling layout only).
---@field area? number[] `{ x, y, width, height }`, each 0 to 1: the part of the screen that the cells fill. Default the whole screen. A template with one cell and a smaller area (`wm.templates.centered`) keeps the windows as they are and lays them out inside the area.

--- The built-in templates, to put in a `templates` list.
---@class wm.BuiltInTemplates
---@field two wm.Template
---@field three wm.Template
---@field four wm.Template
---@field five wm.Template
---@field six wm.Template
---@field stack_left wm.Template
---@field stack_right wm.Template
---@field two_thirds wm.Template
---@field three_quarters wm.Template
---@field one_quarter wm.Template
---@field centered wm.Template The windows share the middle two thirds of the width (tiling layout only).

---@class (exact) wm.TilingConfig
---@field split_ratio? number Share of the cell that the first window gets, 0.1 to 0.9. Default 0.5.
---@field preserve_split? boolean Keep the orientation of a split when its sibling closes. Default true.
---@field smart_split? boolean A new window splits the tile on the side that the mouse pointer is nearest to. Default false.
---@field split_under_pointer? boolean A new window splits the tile under the mouse pointer (not the focused one), on the side nearest the pointer. Default false.
---@field force_split? "second"|"first" Where a new window goes in the split of the window it splits: "second" (right or bottom) or "first". Default "second".
---@field split_width_multiplier? number 0.1 to 3. A cell this many times wider than tall splits side by side, so an ultrawide screen shows more columns before stacking. Default 1.
---@field templates? wm.Template[] The patterns that the picker and the menu bar list for this layout, instead of the built-in ones. Not empty. `layout tile <name>` still takes a built-in name that is not in the list.

---@class (exact) wm.VerticalStrip
---@field side? wm.Side Side of the screen. Default "right".
---@field width? number Width of the zone as a fraction of the screen, 0.1 to 0.9. Default 0.25.
---@field row_height? number Height of a new row as a fraction of the zone, 0.05 to 1. Default 0.5.

---@class (exact) wm.ScrollingConfig
---@field presets? number[] Column widths as fractions of the screen, 0.05 to 1, not empty. `layout column width cycle` walks this list. Default { 0.33, 0.5, 0.66, 1.0 }.
---@field default_width? number Width fraction of a new column, 0.05 to 1. Default 0.5.
---@field center? wm.CenterMode When to center the focused column. Default "on-overflow".
---@field always_center_single_column? boolean A lone column sits in the middle, even with `center = "never"`. Default false.
---@field default_column_display? wm.ColumnDisplay "tabbed" makes every new column a tab stack. Default "normal".
---@field orientation? "horizontal"|"vertical"|"auto" The way the strip runs: columns side by side ("horizontal", the default), rows one under the other ("vertical"), or "vertical" on a screen that is taller than it is wide ("auto").
---@field single_window_fit? "keep"|"fill" A lone column fills the screen ("fill", the default) or keeps its width ("keep").
---@field visible_columns? integer With 2 or more columns but fewer than this number, the columns grow in proportion to fill the screen. 0 is off (the default).
---@field preset_heights? number[] Window heights in a stack as fractions of the column, 0.1 to 0.9, not empty. `layout stack height cycle` walks this list. Default { 0.33, 0.5, 0.66 }.
---@field sliver_width? number Points of an off-screen column that stay on screen, >= 0. Default 8.
---@field sliver_height? number Height fraction of an off-screen column, 0.05 to 1. Default 0.9.
---@field vertical? wm.VerticalStrip The vertical strip zone.
---@field templates? wm.Template[] The patterns that the picker and the menu bar list for this layout, instead of the built-in ones. Not empty. `layout tile <name>` still takes a built-in name that is not in the list.

---@class (exact) wm.TabIndicatorConfig
---@field enabled? boolean Draw a bar with one segment per tab at the edge of a tabbed column (scrolling) or a tab group (tiling). Default true.
---@field position? wm.TabIndicatorPosition Edge of the column or the tile. Default "left".
---@field size? number Thickness in points, 1 to 40. Default 6.
---@field spacing? number Points between segments, 0 to 40. Default 3.
---@field radius? number Corner radius in points, >= 0. Default 3.
---@field active? wm.Color Segment of the focused window. Default "#89b4fa".
---@field inactive? wm.Color Other segments. Default "#9999a599".

---@class (exact) wm.SwitcherConfig
---@field thumbnails? boolean Picture of each window (needs Screen Recording). Default true.
---@field delay? number Seconds before the overlay shows, >= 0. Default 0.12.
---@field max_scale? number Largest scale of the miniature, 0.3 to 1. Default 0.85.

---@class (exact) wm.PrefixOffset
---@field x? number Points; positive is right. Default 0.
---@field y? number Points; positive is down. Default 0.

--- The floating key panel: a chip with the mode (or the prefix keys), then a chip per key that can be pressed next.
---@class (exact) wm.PrefixLabel
---@field enabled? boolean Show the panel for a prefix and for a binding mode. Default true.
---@field show_keys? boolean List the keys that can be pressed next (inside a mode, or after a prefix). Default true.
---@field delay? number Seconds a prefix or a mode waits before the panel shows, >= 0. 0: at once. Default 1.
---@field position? wm.LabelPosition Default "bottom-center". "top" and "bottom" are the centered positions. The keys of the hints, scroll and select modes show at this place too.
---@field offset? wm.PrefixOffset Moves the label from `position`.

--- How the overlays look. One look for all of them: the palette, the cheatsheet, the switcher, the overview, the template picker
--- and the key label. Every key is optional; a key that is absent comes from the preset of `style`.
---@class (exact) wm.AppearanceConfig
---@field style? "native"|"hud" "native" (default): system materials, light and dark, the accent and the selection of macOS. "hud": a dark blur with big corners and a blue accent.
---@field density? "compact"|"comfortable"|"spacious" How much room rows, panels, chips and paddings take. Default "comfortable".
---@field theme? "system"|"light"|"dark" Light or dark. Default "system" (the "hud" style is dark).
---@field material? "popover"|"menu"|"hud"|"sidebar"|"sheet"|"window"|"none" The blur behind the overlays. "none" is a flat system color, without blur. The overview draws no blur and ignores it. Default "popover" ("hud" in the hud style).
---@field accent? wm.Color The selected tile, the active tab, the chip of the mode. Default: the accent color of macOS.
---@field background? wm.Color A tint over the blur. In the overview it is the dim layer behind the workspaces (never more opaque than 85%). Default: none.
---@field foreground? wm.Color The text. Default: the label color of macOS.
---@field secondary? wm.Color Quieter text. Default: the secondary label color of macOS.
---@field selection? wm.Color The highlight of the selected row of the palette. Default: the selection color of macOS, with its own text color.
---@field border? wm.Color The line around the overlays. Default: the separator color of macOS, where an overlay has a line.
---@field border_width? number Points, 0 to 6. Default 1.
---@field radius? number Corner radius in points, 0 to 48. Default 12 (20 in the hud style).
---@field shadow? boolean Shadow of the windows. The switcher and the overview cover the screen and have none. Default true.
---@field font? string Name of a font, for example "SF Pro Rounded". Default: the system font.
---@field font_size? number Body size in points, 8 to 40. The other text scales with it. Default 13.
---@field mono_font? string Name of a monospaced font, for hints and key caps. Default: the system one.
---@field animation? number Seconds of the fades, 0 to 2. 0 turns them off. Default 0.12. The same as `animations.overlays.duration`, which wins when both are set.

---@class (exact) wm.MasterConfig
---@field ratio? number Share of the screen that the master area takes: 0.1 to 0.9. Default 0.55.
---@field count? integer How many windows are masters. Default 1.
---@field orientation? "left"|"right"|"top"|"bottom"|"center" Where the master area is. `center`: in the middle, with the stack on both sides. Default "left".
---@field new_window? "stack"|"master" Where a new window goes: the top of the stack (default) or the master.

---@class (exact) wm.PipConfig
---@field corner? "top-left"|"top-right"|"bottom-left"|"bottom-right" Where a picture of `window pip` shows. Default "bottom-right".
---@field size? number Width of a picture as a fraction of the work area, 0.1 to 0.6. Default 0.25.
---@field fps? integer Frames per second, 5 to 60. Default 30.
---@field hide_when_visible? boolean Hide a picture while its window is on screen. Default true.

---@class (exact) wm.HudConfig
---@field enabled? boolean Show a card with the workspace and its apps when you switch workspace. Default false.
---@field style? "icons"|"layout" `icons`: the icons of the apps. `layout`: a small picture of the windows, each with its icon. Default "icons".
---@field position? "top"|"bottom" Where the card shows on the monitor: under the menu bar, or above the Dock. Default "bottom".
---@field duration? number Seconds that the card stays, 0.2 to 10 (it stays while the pointer is over it). Default 1.2.

---@class (exact) wm.CardConfig
---@field hold? string Modifiers that open the action card of the window under the pointer when you hold them alone, for example `"alt-shift"` (alt, shift, ctrl, cmd). `""` or no `hold`: only `wm window card` opens it. Default none.
---@field delay? integer Milliseconds that the modifiers are held before the card opens, 100 to 2000. Default 300.

---@class (exact) wm.ZenConfig
---@field width? number Width of the window in the zen mode (`wm zen`), as a fraction of the work area: 0.3 to 1. Default 0.7.

---@class (exact) wm.SidebarConfig
---@field open? boolean Whether the sidebar (`wm sidebar`) is open when wm starts. Default false.
---@field side? "left"|"right" The screen edge it sits at. Default "left".
---@field width? number Its width in points: 120 to 600. Default 240.

---@class (exact) wm.BindsConfig
---@field long_press_timeout? number Seconds a key is held for a `long_press` bind, 0.1 to 3. Default 0.4.
---@field disable_system_cmd_tab? boolean Turn off the Cmd+Tab and Cmd+Shift+Tab of macOS while wm runs. Default false.
---@field event_level? "session"|"hid" Where wm listens for keys, and what the keys it types look like. "session" (default): a session event tap, and events that an app would send. "hid": a HID tap that sits before the session one, and events that come from the HID system, as if a keyboard sent them. Try it when a remap works on this Mac but not on a Mac that you control from this one (Universal Control, a software KVM). It may not be enough: see Troubleshooting.
---@field capslock? "hyper" Make CapsLock the `hyper` modifier for chords such as `hyper-k`: a tap alone types Esc. wm sets the key mapping of the keyboards (like `hidutil`) while it runs. Default: CapsLock is not changed.

--- The options of a mode (third argument of `wm.mode`).
---@class (exact) wm.ModeOptions
---@field once? boolean The mode ends after the first bind of it has run; the mode before it is back (`mode back`).
---@field swallow? boolean A key that the mode does not bind is not typed into the app. Default false.
---@field timeout? number Milliseconds without a command after which the mode ends and the mode before it is back (`mode back`), 100 to 10000. The wait for the first command has no timeout; each command restarts it. Default: the mode stays on until it is left.

--- The options of a bind (third argument of `wm.bind`, or a table with the action first in `wm.mode`).
---@class (exact) wm.BindOptions
---@field description? string Text for `wm list binds` and the key panel.
---@field repeating? boolean `false`: run once per press. `true`: a bind that runs for each repeat of the held key (with a plain bind on the same chord, that one runs only on the press). Without it a held key repeats the action, also the last key of a sequence in a persistent layer.
---@field release? boolean Run when the key comes up. Not for sequences.
---@field long_press? boolean|number Run when the key is held (`binds.long_press_timeout`); a number is the seconds to wait for this bind, 0.1 to 3. Not for sequences.
---@field universal? boolean The bind works in every mode.
---@field submap_universal? boolean The same as `universal` (the name that Hyprland uses).
---@field hidden? boolean Leave the key out of the key panel.

--- A swipe with modifiers: a two-finger scroll that goes `threshold` points in one direction runs the command, once.
---@class (exact) wm.Gesture
---@field mods? string One or more of alt, shift, ctrl, cmd: "alt", "alt+shift". Needed unless `fingers` is set.
---@field fingers? 3|4 A swipe on the trackpad with this many fingers. Needs the trackpad on (the default). Replaces the built-in swipe for the same fingers and direction. It does not run while macOS uses that swipe (System Settings > Trackpad > More Gestures).
---@field direction wm.GestureDirection With natural scrolling, the direction of your fingers.
---@field command wm.Command|fun()
---@field threshold? number Points, 10 to 2000. Default 100.
---@field description? string

---@class (exact) wm.PrefixConfig
---@field timeout? number Deprecated and ignored. A sequence waits until the next key or Escape.
---@field menubar? boolean Show "..." in the menu bar icon while waiting. Default true.
---@field label? wm.PrefixLabel The floating label.

--- The text of the menu bar icon. In the templates, `{mode}` is `T` (tiling), `S` (scrolling), `M` (master), `F` (floating) or, for the workspace in
--- focus while its focused window floats, `F`; `{name}` is the workspace name (cut at 7 characters), `{count}` its windows and `{layout}`
--- its layout. For a text that you compute, call `wm.dispatch("menubar set <text>")` from a `wm.on` handler (and `menubar reset`).
---@class (exact) wm.MenuBarConfig
---@field style? "text"|"pills" `text`: one text, as in `T:1 2 5`. `pills`: a pill for each workspace with the icons of its apps; a click goes there. `current`, `other`, `separator` and `modes` are for `text`. Default `text`.
---@field workspaces? "occupied"|"current" `occupied`: every workspace that has windows, in order (numbers first, then the other names), and the one in focus. `current`: only the one in focus. Default `occupied`.
---@field current? string The workspace in focus. Default `{mode}:{name}`, as in `T:1`.
---@field other? string Every other workspace of the list. Default `{name}`.
---@field separator? string Between two workspaces. Default one space.
---@field hide_native? boolean Cover the menu bar of macOS, so a bar of `wm.bar` can take its place. Default false.
---@field compact? boolean `true`: less room around the menu bar icons, so macOS hides fewer; `false`: the room of macOS. Takes effect after a logout.
---@field modes? wm.MenuBarModes The text of `{mode}` for each layout, for example `{ tiling = "tiling", scrolling = "S" }`.

---@class (exact) wm.BarConfig
---@field enabled? boolean `false`: the bars of `wm.bar` do not show, and `menubar.hide_native` does not cover the menu bar of macOS. The rest of the config stays. Default true.

--- What `{mode}` says in the menu bar. A layout that is missing keeps its letter. `floating` is also the text while the focused window floats.
--- The name of a `wm.layout` can be a key too.
---@class wm.MenuBarModes
---@field [string] string
---@field tiling? string Default "T".
---@field scrolling? string Default "S".
---@field master? string Default "M".
---@field monocle? string Default "O".
---@field grid? string Default "G".
---@field floating? string Default "F".

---@class (exact) wm.PassthroughConfig
---@field apps? string[] Bundle ids or app names. While one is in front, no key bind, remap or sequence of wm runs.
---@field keep? wm.Chord[] Single chords that wm still takes there, for example `{ "alt-1", "hyper-space" }`. A chord that starts a sequence keeps the whole sequence.

---@class (exact) wm.PaletteConfig
---@field clipboard_history? boolean Keep the last 100 texts that you copy, in memory only, for `palette clipboard` (`;`). Default false.

--- A file with `{{accent}}`, `{{background.strip}}` (no `#`), `{{color0}}` to `{{color15}}`, `{{name}}` or `{{mode}}` in it.
---@class (exact) wm.ThemeTemplate
---@field input string The template: an absolute path, or `~/...`.
---@field output string The file to write. A file of yours there is kept as `<name>.before-wm`.
---@field run? string A shell command that runs after the output changed.

---@class (exact) wm.ThemeFilesConfig
---@field apps? ("ghostty"|"kitty"|"tmux"|"neovim")[] Write the colors for these apps in `~/.local/state/wm/themes/`. Each app includes its file.
---@field templates? wm.ThemeTemplate[] Your own templates.

---@class (exact) wm.CommandsConfig
---@field mode? "normal"|"persistent" `normal`: the sequence ends after one command. `persistent`: the keys after the prefix stay active until `timeout` passes without a command, or with `timeout = 0` until Escape or the first key again. Default `normal`.
---@field timeout? number Milliseconds without a command after which a persistent sequence ends, 100 to 10000. 0: no timeout, only Escape or the first key again ends it, and a key that is not bound does nothing. Default 800.
---@field layers? table<string, wm.CommandsLayer> Settings for one layer: the first chord of its sequences is the key, for example `["hyper-w"] = { mode = "persistent", timeout = 1200 }`. What a layer leaves out comes from `mode` and `timeout` above.

--- What one layer does after a command (`wm.commands.layers`).
---@class (exact) wm.CommandsLayer
---@field mode? "normal"|"persistent" `persistent`: the keys of this layer stay active after a command, until `timeout` passes without one (0: until Escape or its first key). Default: `wm.commands.mode`.
---@field timeout? number Milliseconds without a command after which the layer ends, 100 to 10000, or 0 for no timeout. Default: `wm.commands.timeout`.

---@class (exact) wm.SwallowConfig
---@field enabled? boolean A window that a program opens from a terminal takes the place of that terminal window, and the terminal comes back when it closes. Default false.
---@field terminals? string[] Bundle ids or names of the terminals that can be swallowed. Default: Ghostty, Terminal, iTerm2, kitty, Alacritty and WezTerm.
---@field exceptions? string[] Bundle ids or names of apps that never swallow a terminal. Default none.

---@class (exact) wm.UrgentConfig
---@field enabled? boolean Read the badges of the Dock to find the apps that ask for attention (`focus urgent`, the `window_urgent` event). Default true.
---@field interval? number Seconds between two readings of the Dock, 1 to 60. Default 2.

---@class (exact) wm.UrlConfig
---@field allow? string[] Commands that `wm://` URLs may run besides the default ones, which only move the view, the focus and the layout. A command ("exec") or one of the blocked forms "window close" and "focus app --launch".

---@class (exact) wm.TrackpadConfig
---@field enabled? boolean Read the trackpad for swipes with 3 or 4 fingers (a private macOS framework). Default true. `true` in the config also shows a notification when there is no trackpad; `false` turns the built-in swipes off. A swipe that macOS uses stays off in wm.
---@field fingers? 3|4 Fingers of the built-in swipes: left is `workspace next`, right is `workspace prev`, up is `overview open`, down is `overview close`. Default 4.
---@field scroll_fingers? integer The swipe with this many fingers (3 or 4) scrolls the scrolling strip; 0 turns that off. Default: the value of `fingers`.
---@field speed? number How far a swipe moves the strip, 0.1 to 10. Default 1.
---@field title_bar? boolean Two-finger swipes and pinches over a title bar act on that window (`window swipe`, close, fullscreen). Default false.
---@field title_bar_height? number How many points from the top of a window count as its title bar, 10 to 200. Default 40.
---@field pinch? boolean With `title_bar`, a pinch closes (in) or fills the screen (out). Default true.

--- The keys are `default` (what a keyboard that is not named gets, true if missing), the name of a keyboard, or its `vendor:product`
--- in hex (`wm query keyboards` shows both). A keyboard that wm manages gets CapsLock as the hyper key (`binds.capslock`), also when it
--- connects later; one that it does not manage keeps its CapsLock. The id wins over the name. The match ignores case.
---@alias wm.KeyboardsConfig table<string, boolean>

---@class (exact) wm.FloatingConfig
---@field remember_position? boolean A window that a rule floats (the default floating rules too) opens where the last floating window of its app was when it closed, with that size. A rule with a `size` places its window itself. Default true.

---@class (exact) wm.OverviewConfig
---@field zoom? number A workspace is drawn as its screen times this, 0.2 to 0.75. Default 0.5.
---@field gap? number Points between two workspaces, 0 to 200. Default 48.

---@class (exact) wm.HintsConfig
---@field background? wm.Color The background of a label in hint mode, and the places of the text in select mode. Default "#ffd60af5".
---@field text? wm.Color The text of a label. Default "#141414".
---@field focus? wm.Color The label of the focused element, the ring around that element, and the selection in select mode. Default "#30d158".
---@field area? wm.Color The borders and the numbers of the scroll areas in scroll mode. Default: the accent (`appearance.accent`, else the one of the theme or of the "hud" style), else "#0a84ff".
---@field letters? string The letters of the labels of hint mode: 4 to 26 different lowercase letters, used in this order. Default "asdfghjklqwertyuiopzxcvbnm".
---@field scroll_step? number How far `h j k l` scroll in scroll mode, in points (10 to 500). Default 60.
---@field scroll_dash_factor? number What Shift multiplies the scroll step by (1 to 20). Default 5.
---@field scroll_border_width? number The border of the active scroll area in scroll mode, in points (1 to 20). The other areas have half of it. Default 3.

--- A chord ("y", "cmd-c", "shift-enter") or a list of chords for one action of the select step. Hyper cannot be used. `{}` unbinds it.
---@alias wm.SelectKey string|string[]

--- The keys of the select step of `wm select`. A key that is absent keeps its default. A chord can belong to one action only.
--- Escape always closes the mode. A plain letter that is a key here is never the start of a label.
---@class (exact) wm.SelectKeys
---@field copy? wm.SelectKey Copy the selection. Default {"y", "cmd-c", "enter"}.
---@field right_click? wm.SelectKey Right-click on the first word of the selection. Default "shift-enter".
---@field extend? wm.SelectKey Start or stop to extend the selection. Default "v".
---@field search? wm.SelectKey Back to the search. Default {"slash", "backspace"}.
---@field expand? wm.SelectKey Grow the selection by words: a selection that cuts a word first takes the whole word, then each press adds the next word (the previous one when the cursor is before the start). Default "space".
---@field left? wm.SelectKey One character left. Default {"h", "left"}.
---@field right? wm.SelectKey One character right. Default {"l", "right"}.
---@field down? wm.SelectKey The line below. Default {"j", "down"}.
---@field up? wm.SelectKey The line above. Default {"k", "up"}.
---@field next_word? wm.SelectKey Next word. Default "w".
---@field previous_word? wm.SelectKey Previous word. Default "b".
---@field word_end? wm.SelectKey End of the word. Default "e".
---@field line_start? wm.SelectKey Start of the line. Default {"0", "cmd-left"}.
---@field line_end? wm.SelectKey End of the line. Default {"4", "shift-4", "cmd-right"}.

---@class (exact) wm.SelectConfig
---@field keys? wm.SelectKeys

---@class (exact) wm.SpecialConfig
---@field size? number Size of a shown special workspace as a fraction of the work area, 0.5 to 1. Default 0.9.
---@field backdrop? wm.Color A dim layer on the monitor behind a shown special workspace, for example "#00000066". Default "" (none).
---@field hide_on_other_monitor? boolean A window of a normal workspace on another monitor that gets the focus hides the special workspace too. Default false.

---@class (exact) wm.MouseConfig
---@field move_modifier? string Hold these modifiers (for example "alt") and drag with the left button to move a window. Off by default.
---@field resize_modifier? string Hold these modifiers and drag with the right button to resize a window. Off by default.
---@field drag_picture? boolean A tiled window dragged with `move_modifier` shrinks to a small picture (live with Screen Recording, else the app icon) that follows the pointer while the other windows make room. Default true.
---@field move_preview? boolean While a tiled window is dragged (by its title bar or with `move_modifier`), a placeholder shows the slot where it lands. Default true.

---@class (exact) wm.FocusFollowsMouse
---@field enabled? boolean Keeps its value when missing.
---@field only_fully_visible? boolean The pointer focuses only windows that are fully on screen. Default false.

---@class (exact) wm.ExpandConfig
---@field enabled? boolean Default true. `wm expand toggle` changes it until the next reload.
---@field backend? "auto"|"inject"|"clipboard" `auto` (default) types short text on one line and pastes the rest.
---@field clipboard_threshold? integer Longer text is pasted. Default 100.
---@field preserve_clipboard? boolean Give the clipboard its content back after a paste. Default true.
---@field undo_backspace? boolean Backspace right after an expansion takes it back. Default true.
---@field word_separators? string[] The characters that end a word.
---@field max_regex_buffer_size? integer How many characters a `regex` sees, 1 to 1000. Default 50.
---@field restore_clipboard_delay? number Milliseconds. Default 300.
---@field paste_delay? number Milliseconds from a paste to the next key. Default 100.
---@field pre_paste_delay? number Milliseconds. Default 10.
---@field inject_delay? number Milliseconds between two pieces of typed text. Default 0.
---@field key_delay? number Milliseconds between two key presses. Default 0.
---@field apps? wm.ExpandApp[] Other options for some apps. The first entry that fits wins.

--- Needs `app`, `title` or both.
---@class (exact) wm.ExpandApp
---@field app? string A regular expression for the bundle id or the path of the app.
---@field title? string A regular expression for the title of the window.
---@field enabled? boolean
---@field backend? "auto"|"inject"|"clipboard"
---@field clipboard_threshold? integer

---@class (exact) wm.WorkspacesConfig
---@field mode? wm.WorkspaceMode Default "emulated".
---@field max? integer The most workspaces there can be, 1 to 999.

--- Every key is optional. Two `wm.config` calls merge: a key that is absent keeps its value. An unknown key is an error.
---@class (exact) wm.Config
---@field layout? wm.Layout Default layout of a workspace. Default "tiling".
---@field workspaces? wm.WorkspaceMode|integer|wm.WorkspacesConfig The mode, the limit, or both. "emulated" (default): wm hides the windows of other workspaces at a screen corner. "native": each workspace is a macOS desktop, made when the workspace is first used (see `space` of `wm.WorkspaceSpec`). A change of the mode moves the windows along. A number (1 to 999) is the most workspaces there can be: a numbered workspace above it is refused, and `workspaces balance` spreads the windows over that many.
---@field gaps? wm.Gaps
---@field animations? wm.Animations
---@field border? wm.Border
---@field dim? wm.Dim Darken the windows without the focus. Off by default.
---@field focus_follows_mouse? boolean|wm.FocusFollowsMouse Default false. A table can limit it to windows that are fully on screen.
---@field mouse_follows_focus? boolean Moves the cursor to the center of a window that a command focuses. Switching workspaces never moves it. Default false.
---@field start_at_login? boolean Only when running as wm.app. Default false.
---@field pause_on_builtin_display? boolean Stop tiling while only the built-in display of a laptop is connected, and start again when an external display comes. A pause with `wm pause` is never ended by it. Default false.
---@field trackpad? wm.TrackpadConfig Swipes with 3 or 4 fingers.
---@field mouse? wm.MouseConfig Move and resize windows with a modifier and the mouse.
---@field wrap_focus? boolean `focus`, `focus next|prev`, `move` and `swap` go around at the edge of the workspace, as if `--wrap` were given. Default false.
---@field workspace_back_and_forth? boolean `workspace N` while N is shown goes back to the previous workspace. Default false.
---@field tiling? wm.TilingConfig
---@field scrolling? wm.ScrollingConfig
---@field tab_indicator? wm.TabIndicatorConfig The tabs of a tabbed column or a tab group.
---@field switcher? wm.SwitcherConfig The Alt+Tab window switcher.
---@field prefix? wm.PrefixConfig Key sequences such as `ctrl-p>h`.
---@field menubar? wm.MenuBarConfig What the menu bar icon shows: the workspaces with windows, as `T:1 2 5` (the one in focus on a background).
---@field binds? wm.BindsConfig
---@field pip? wm.PipConfig The live pictures of `window pip`.
---@field card? wm.CardConfig The action card of `window card`: send the window under the pointer to a workspace, float it and more with one key.
---@field hud? wm.HudConfig A card that shows the workspace and its apps when you switch. Right-click an icon to make a rule for that app.
---@field zen? wm.ZenConfig The zen mode: the focused window alone, centered.
---@field sidebar? wm.SidebarConfig The sidebar with the workspaces and the window groups (`wm sidebar`).
---@field bar? wm.BarConfig The bars of `wm.bar`: whether they show.
---@field expand? wm.ExpandConfig The options of text expansion (`wm.expand`).
---@field floating? wm.FloatingConfig Floating windows: whether they open where the last one closed.
---@field keyboards? wm.KeyboardsConfig Which keyboards wm manages: `{ default = true, ["Keyboard name"] = false, ["046d:c52b"] = true }`. See `wm query keyboards`.
---@field overview? wm.OverviewConfig The overview (`wm overview`): all workspaces, one under the other.
---@field appearance? wm.AppearanceConfig How the overlays look: native macOS by default, or `style = "hud"`; colors, radius, fonts and sizes per overlay.
---@field hints? wm.HintsConfig The colors of the labels of `hints` and of the areas of `scroll`.
---@field select? wm.SelectConfig The keys of the select step of `wm select`.
---@field special? wm.SpecialConfig Special workspaces (`workspace special`): size, dim backdrop, when they hide.
---@field master? wm.MasterConfig The `master` layout.
---@field url? wm.UrlConfig
---@field urgent? wm.UrgentConfig Apps that ask for attention, from the badges of the Dock.
---@field swallow? wm.SwallowConfig Window swallowing: a program started in a terminal takes the terminal's place.
---@field passthrough? wm.PassthroughConfig The apps that get every key themselves, such as a virtual machine.
---@field palette? wm.PaletteConfig The command palette.
---@field theme? wm.ThemeFilesConfig The colors of `wm theme` for other apps.
---@field commands? wm.CommandsConfig What a key sequence does after a command: one command (`normal`) or many until a pause or Escape (`persistent`).

-- wm.rule, wm.workspace ------------------------------------------------------------------------------------------

--- A rule needs at least one of `app`, `title`, `role`, `subrole` or `identifier`. Rules apply to each new window, in order, until one with `stop = true` (the default) matches.
---@class (exact) wm.Rule
---@field name? string A label for `wm logs` and for `wm.floating.disable`. It matches nothing.
---@field app? string Bundle id (`"com.apple.finder"`) or app name. Exact match, not case-sensitive.
---@field title? string Regular expression, matched anywhere in the window title.
---@field role? string Accessibility role (`"AXWindow"`). Exact match, not case-sensitive.
---@field subrole? string Accessibility subrole (`"AXStandardWindow"`, `"AXDialog"`, `"AXFloatingWindow"`). Exact match, not case-sensitive. `wm logs` shows it for skipped windows.
---@field identifier? string Regular expression, matched anywhere in the `AXIdentifier` of the window. It tells apart windows with the same title.
---@field float? boolean Open the window floating.
---@field workspace? string|integer Send the window to this workspace.
---@field layout? wm.Layout Layout of that workspace.
---@field size? [number, number] `{ width, height }`: fractions of the screen when <= 1, points when above 1.
---@field center? boolean Center the window. Default false.
---@field maximize? boolean Open the window maximized.
---@field width? number Column width of the window in the scrolling layout, a fraction of the screen, 0.05 to 1.
---@field monitor? string|integer Open on the workspace that this monitor shows: a role (`main`, `secondary`, `tertiary`), its number (1 is the leftmost) or part of its name. `workspace` wins when both are set.
---@field focus? boolean `false`: the window opens without taking the focus.
---@field run? wm.Command|wm.Command[] Commands that run after the other actions.
---@field stop? boolean `false` lets later rules add to this one. Default true.
---@field border? wm.Color|wm.Color[] The color of the focus border of the window: one color, or a list of two or more for a gradient (`border.angle` in `wm.config` sets the direction). Not the `border = false` of `wm.workspace`.
---@field dim? boolean `false` keeps the window bright; `true` dims it even when `dim.enabled` is off.
---@field dynamic? boolean Check the rule again when the title of the window changes: the window gets `float`, `size`, `center`, `workspace`, `monitor`, `border` and `dim` when it starts to match, and floats or tiles as before when it stops. Default false.

--- The actions of `wm.Rule` for the window that a command opens, plus how to find the window. `timeout` and `app` need at least one action.
---@class (exact) wm.ExecOptions
---@field float? boolean Open the window floating.
---@field workspace? string|integer Send the window to this workspace.
---@field layout? wm.Layout Layout of that workspace.
---@field size? [number, number] `{ width, height }`: fractions of the screen when <= 1, points when above 1.
---@field center? boolean Center the window. Default false.
---@field maximize? boolean Open the window maximized.
---@field width? number Column width of the window in the scrolling layout, a fraction of the screen, 0.05 to 1.
---@field monitor? string|integer Open on the workspace that this monitor shows (a role, its number or part of its name).
---@field focus? boolean `false`: the window opens without taking the focus.
---@field run? wm.Command|wm.Command[] Commands that run after the other actions.
---@field timeout? number Seconds to wait for the window, 1 to 600. Default 15. A window that opens later gets nothing.
---@field app? string Bundle id or app name. A new window of this app may also take the options, for `open -a` and for apps that hand the work to a copy that already runs.

--- Needs at least one field.
---@class (exact) wm.WorkspaceSpec
---@field layout? wm.Layout
---@field monitor? string|integer Binds the workspace to a monitor: a role (`main`, `secondary`, `tertiary`), its number (1 is the leftmost) or part of its name. Showing it shows it there.
---@field default? boolean With `monitor`: the monitor starts with this workspace.
---@field gaps? wm.Gaps Gaps of this workspace only.
---@field border? boolean `false` hides the focus border on this workspace.
---@field dim? boolean Dim the windows without the focus on this workspace, or not. Default: `dim.enabled`.
---@field layout_options? wm.LayoutOptions Tiling and scrolling options of this workspace only.
---@field on_empty? string|wm.OnEmpty A command that runs when the workspace is shown with no window on it. The window that it opens goes to this workspace.
---@field wallpaper? string An image (an absolute path, or `~/...`) that the monitor shows while it shows this workspace. The other workspaces keep the picture that the monitor had. See the limits in the docs: it changes the desktop of the current Space only.
---@field space? integer With `workspaces = "native"`: the number of the desktop that this workspace is (1 is the first desktop of the leftmost display). Without it wm chooses one. Ignored with emulated workspaces.
---@field persistent? boolean The workspace exists without windows: it shows in the menu bar and `workspace next|prev` stops there. Default false.
---@field launch? string[] Apps (names or bundle ids) that start when wm starts, if they do not run. The first window of each opens on this workspace, without taking the focus. It runs once for each start of wm, not at a reload.

--- `on_empty` as a table: the command, and the options of `wm.exec` for its window (not `workspace`: it is this workspace).
---@class wm.OnEmpty : wm.ExecOptions
---@field cmd string The shell command.

--- The options of `tiling` and `scrolling`, flat.
---@class (exact) wm.LayoutOptions
---@field split_ratio? number
---@field preserve_split? boolean
---@field force_split? "second"|"first"
---@field smart_split? boolean
---@field split_under_pointer? boolean
---@field split_width_multiplier? number
---@field master_ratio? number Master layout: like `master.ratio`.
---@field master_count? integer Master layout: like `master.count`.
---@field master_orientation? "left"|"right"|"top"|"bottom"|"center" Master layout: like `master.orientation`.
---@field master_new_window? "stack"|"master" Master layout: like `master.new_window`.
---@field presets? number[]
---@field default_width? number
---@field center? wm.CenterMode
---@field always_center_single_column? boolean
---@field default_column_display? wm.ColumnDisplay
---@field orientation? "horizontal"|"vertical"|"auto"
---@field single_window_fit? "keep"|"fill"
---@field visible_columns? integer
---@field preset_heights? number[]
---@field sliver_width? number
---@field sliver_height? number
---@field vertical? wm.VerticalStrip

-- Events -------------------------------------------------------------------------------------------------------

---@alias wm.EventName
---| "window_open"
---| "window_close"
---| "window_focus"
---| "window_title"
---| "window_floating"
---| "window_fullscreen"
---| "window_moved"
---| "window_swallow"
---| "window_unswallow"
---| "window_urgent"
---| "idle"
---| "resume"
---| "session_open"
---| "session_done"
---| "workspace_changed"
---| "special_changed"
---| "monitor_changed"
---| "displays_changed"
---| "layout_changed"
---| "mode_changed"
---| "menubar_changed"
---| "config_reloaded"
---| "group_changed"
---| "app_launched"
---| "app_terminated"
---| "front_app_changed"
---| "system_woke"
---| "volume_changed"
---| "tiling_paused"
---| "tiling_resumed"

--- Match fields for `wm.on`. The handler runs only when every field equals the same field of the event.
---@class (exact) wm.EventFilter
---@field id? integer
---@field app? string
---@field title? string
---@field name? string
---@field workspace? string
---@field previous? string
---@field monitor? integer
---@field visible? boolean
---@field floating? boolean
---@field fullscreen? boolean
---@field native? boolean
---@field layout? wm.Layout
---@field mode? string
---@field pid? integer
---@field seconds? number For `idle`: the idle time that the handler waits for. Required there, and the only field.

---@class wm.WindowOpenEvent
---@field id integer Window id.
---@field app string Bundle id.
---@field title string
---@field workspace string

---@class wm.WindowCloseEvent
---@field id integer

---@class wm.WindowFocusEvent
---@field id integer
---@field app string
---@field title string

---@class wm.WindowTitleEvent
---@field id integer
---@field app string
---@field title string The new title.

---@class wm.WindowFloatingEvent
---@field id integer
---@field floating boolean

---@class wm.WindowFullscreenEvent
---@field id integer
---@field fullscreen boolean
---@field native boolean `true`: the macOS fullscreen (`window native-fullscreen`); `false`: `window fullscreen`.

---@class wm.WindowMovedEvent
---@field id integer
---@field workspace string The workspace that the window is on now.
---@field previous string

---@class wm.GroupChangedEvent
---@field workspace string The workspace whose window groups changed.

---@class wm.WindowSwallowEvent
---@field id integer The window that took the place of the terminal window.
---@field terminal integer The terminal window, parked until `id` closes.
---@field workspace string

---@class wm.WindowUnswallowEvent
---@field id integer The terminal window that is back in the layout.
---@field program integer The window that gave the place back (it closed, or you went to the terminal).
---@field workspace string

---@class wm.WindowUrgentEvent
---@field id integer The window of the app that asks for attention.
---@field app string Bundle id.
---@field badge string The text of the badge on the Dock icon.

---@class wm.SessionOpenEvent
---@field name string The session that opens.
---@field matched integer Windows that were open and took their saved places.
---@field waiting integer Windows that wm waits for.

---@class wm.SessionDoneEvent
---@field name string
---@field missing string Bundle ids still without a window, with spaces between them. Empty when every window was placed.

--- `app_launched`, `app_terminated` and `front_app_changed`, for apps with a Dock icon.
---@class wm.AppEvent
---@field app string Bundle id.
---@field name string
---@field pid integer

---@class wm.SystemWokeEvent

--- `tiling_paused` and `tiling_resumed`: `wm pause` or `pause_on_builtin_display` stopped wm from tiling, or it started again. No fields.
---@class wm.TilingPauseEvent

---@class wm.VolumeEvent
---@field volume integer 0 to 100.
---@field muted boolean

---@class wm.IdleEvent
---@field seconds number The threshold that the idle time passed.

---@class wm.ResumeEvent
---@field idle number The idle time, in seconds, at the last reading before the input.

---@class wm.WorkspaceChangedEvent
---@field workspace string
---@field previous string
---@field monitor integer

---@class wm.SpecialChangedEvent
---@field workspace string Name of the special workspace.
---@field monitor integer
---@field visible boolean

---@class wm.Keyboard
---@field name string The name that the keyboard tells (`Product`). Use it in `keyboards = { ["name"] = false }`.
---@field manufacturer? string
---@field id string `vendor:product` in hex, for example "046d:c52b". A built-in keyboard has no ids ("0000:0000").
---@field vendor_id integer
---@field product_id integer
---@field location_id integer
---@field transport string For example "USB", "Bluetooth", "FIFO" (the built-in keyboard) or "SPI".
---@field built_in boolean
---@field enabled boolean wm manages it: the config does not turn it off.
---@field hyper boolean CapsLock is mapped to F18 on this keyboard now (the hyper key).

--- The set of connected displays changed. It also fires once at start. A dock or an undock sends one event, 0.5 s after the last change.
---@class wm.DisplaysChangedEvent
---@field count integer Number of displays now.
---@field monitors string[] Their names, from the left one to the right one.

---@class wm.MonitorChangedEvent
---@field monitor integer
---@field name string Name of the monitor that has the focus now.
---@field workspace string Workspace on that monitor.

---@class wm.LayoutChangedEvent
---@field workspace string
---@field layout wm.Layout

---@class wm.ModeChangedEvent
---@field mode string

---@class wm.MenubarChangedEvent
---@field text string The text of the menu bar icon, as in "T:1 2 5".

---@class wm.ConfigReloadedEvent

-- wm.query results -----------------------------------------------------------------------------------------------

---@class wm.Rect
---@field x number
---@field y number
---@field width number
---@field height number

---@class wm.Window
---@field id integer
---@field strip? wm.Orientation Only in a scrolling workspace.
---@field app string Bundle id.
---@field app_name string
---@field title string
---@field workspace string
---@field floating boolean
---@field sticky boolean Shown on every workspace of its monitor (`window sticky`).
---@field layer? integer The layer of `window layer`: 0 is the front. `nil` without one.
---@field is_private boolean Hidden from screen sharing (`window private`).
---@field maximized boolean
---@field focused boolean
---@field marks string[] Names given with `window mark`.
---@field frame wm.Rect

---@class wm.Workspace
---@field name string
---@field layout wm.Layout
---@field visible boolean
---@field windows integer[] Window ids.
---@field strips table<wm.Orientation, integer[]> Window ids by strip; empty for a tiling workspace.

---@class wm.Monitor
---@field id integer
---@field name string
---@field index integer Position from the left, starting at 1 (the number that a monitor selector takes).
---@field role? "main"|"secondary"|"tertiary" The role that a monitor selector takes; `nil` for a fourth monitor or more.
---@field main boolean The monitor with the menu bar.
---@field workspace string Workspace on this monitor.
---@field special? string Special workspace shown here.
---@field focused boolean
---@field frame wm.Rect
---@field work_area wm.Rect

--- A window that `wm window remember` kept.
---@class wm.MemorizedWindow
---@field app string Bundle id.
---@field name string Name of the app.
---@field title? string Only for an entry made with `--title`.
---@field workspace string
---@field monitor? string Name of the monitor that showed the workspace.
---@field mode "floating"|"maximized"|"pseudo"|"tiled"
---@field floating boolean
---@field maximized boolean
---@field frame? table `{ x, y, width, height }` as fractions of the work area (floating windows).
---@field column_width? number Scrolling layout: fraction of the zone.
---@field strip? wm.Orientation
---@field marks string[]
---@field layer? integer
---@field sticky? boolean

-- API ------------------------------------------------------------------------------------------------------------

---@class wm
---@field version string Version of the Lua API.
---@field commands? wm.CommandsConfig `wm.commands = { mode = "persistent", timeout = 800 }`: the same as `wm.config { commands = ... }`.
---@field templates wm.BuiltInTemplates The built-in tile templates, to mix with your own in `templates`.
---@field ui wm.Ui The nodes of a bar.
---@field theme? wm.Theme The colors of the theme that `wm theme` or the picker chose; nil without one.
wm = {}

--- The colors of a theme, as `#rrggbb`. See https://wm.garcez.dev/docs/bar#themes
---@class (exact) wm.Theme
---@field name string
---@field dark boolean
---@field background string The bar and the panels.
---@field surface string What sits on the background: popups, cards, the selected row.
---@field foreground string
---@field muted string Text that matters less.
---@field accent string The focused window, the active workspace, the selection.
---@field red string
---@field orange string
---@field yellow string
---@field green string
---@field cyan string
---@field blue string
---@field purple string

--- Sets options. Only while the config file loads.
---@param options wm.Config
function wm.config(options) end

--- Binds a chord or a key sequence. Only while the config file loads.
---@param chord wm.Chord
---@param action wm.Action A command, or a function. An empty string swallows the key.
---@param options? wm.BindOptions
function wm.bind(chord, action, options) end

--- Binds the `[[shortcut]]` entries of `shortcuts.toml`, the file next to this config that the Settings window writes.
--- A `wm.bind` made after this call for the same keys replaces the shortcut (`wm doctor` warns about it): call it first to
--- let this file win, or last to let `shortcuts.toml` win. A missing file binds nothing. Only while the config file loads.
function wm.shortcuts() end

--- Types a key when a chord is pressed. The key goes down, repeats and comes up with it, and the modifiers that are held
--- besides the ones of `chord` go with it: with `wm.remap("hyper-h", "left")`, `hyper-shift-h` types shift-left.
--- `target` is a chord such as `left`, `cmd-right`, or a media key: volume_up, volume_down, mute, play, next, previous,
--- brightness_up, brightness_down. Only while the config file loads.
---@param chord wm.Chord A single chord. `hyper` is a modifier when `binds.capslock = "hyper"`.
---@param target string
---@param options? wm.BindOptions
function wm.remap(chord, target, options) end

--- Types a key now, as a press and a release (the same as `wm key press`). Works in a function bind.
---@param chord string A chord such as `cmd-shift-4`, or a media key such as `play`.
---@return string? stdout
---@return string? stderr
function wm.press(chord) end

--- Defines a mode (a submap). `wm.bind("alt-shift-r", "mode resize")` enters it, `esc = "mode main"` leaves it.
--- A key is a chord or a key sequence; an action can be a table `{ "command", description = "...", hidden = true }`,
--- or a remap `{ remap = "left", description = "..." }`.
--- The key panel lists the binds of the active mode. Only while the config file loads.
---@param name string Not `*` and not `back`.
---@param binds table<wm.Chord, wm.Action|table>
---@param options? wm.ModeOptions
function wm.mode(name, binds, options) end

--- Runs a command when you swipe with modifiers held. Only while the config file loads.
---@param spec wm.Gesture
function wm.gesture(spec) end

--- Default rules for windows that start floating and centered: browser popups and picture-in-picture (Google Meet), Finder, Preview
--- and small utilities. They are added after the config has run, so a `wm.rule` of yours for the same window wins.
---@class wm.Floating
---@field enabled boolean `false` turns every default rule off. Default true.
---@field disabled table<string, boolean> The names that `disable` turned off.
---@field defaultRules wm.Rule[] The list. Each rule has a `name`. Change it before the config ends: `table.insert`, `table.remove`, or edit a rule.
wm.floating = {}

--- Turns default rules off by name: `wm.floating.disable("finder", "preview")` or `wm.floating.disable { "finder", "preview" }`.
--- An unknown name is a config error. Only while the config file loads.
---@overload fun(names: string[])
---@param ... string
function wm.floating.disable(...) end

--- Adds a window rule. Only while the config file loads.
---@param spec wm.Rule
function wm.rule(spec) end

--- What `wm.profile` takes.
---@class (exact) wm.ProfileSpec
---@field monitors (string|integer)[] One selector for each connected monitor: a role (`"main"`, `"secondary"`, `"tertiary"`), its number (1 is the leftmost) or part of its name. The profile fits when the number of monitors is the same and each selector names a different monitor.
---@field apply fun(monitors: wm.Monitor[]) Runs when the profile starts to fit. Use `wm.dispatch` and `wm.query` in it.

--- Runs `apply` when the connected monitors fit `monitors`: when the displays change and when the config loads. The first profile
--- that fits wins, in the order of the calls. Only while the config file loads.
---@param name string
---@param spec wm.ProfileSpec
function wm.profile(name, spec) end

--- Sets the layout, monitor and settings of one workspace. Only while the config file loads.
---@param name string|integer
---@param spec wm.WorkspaceSpec
function wm.workspace(name, spec) end

--- What the function of a `wm.layout` gets.
---@class wm.LayoutContext
---@field count integer How many windows need a cell. At least 1.
---@field width number The width of the screen without the outer gaps, in points.
---@field height number The height of the screen without the outer gaps, in points.
---@field focused integer? The place of the focused window, from 1. nil when the focus is not on a tiled window of the workspace.
---@field main_count integer `layout master count` changes it. It starts at `master.count` of the config.
---@field main_ratio number `layout master ratio` changes it, 0.1 to 0.9. It starts at `master.ratio` of the config.

--- Makes a layout: `fn` returns one cell `{ x, y, width, height }` for each window, as fractions of the screen (0 to 1). The name then
--- works like that of a built-in layout, in the lines after this call and in `layout set`. `fn` only computes: `wm.dispatch`,
--- `wm.query` and `wm.exec` raise an error in it, and it is stopped after 50 milliseconds. Only while the config file loads.
---@param name string Letters, digits, `-` and `_`, starting with a letter. Not the name of a built-in layout.
---@param fn fun(ctx: wm.LayoutContext): number[][]
function wm.layout(name, fn) end

--- What the function of a `wm.expand` gets.
---@class wm.ExpandEvent
---@field trigger string What was typed.
---@field vars table<string, string|table<string, string>> The named groups of `regex`, and the values of `vars`. A form is a table with its fields.

--- One of the fields.
---@class (exact) wm.ExpandResult
---@field text? string
---@field html? string
---@field markdown? string
---@field image_path? string

---@class (exact) wm.ExpandVar
---@field name string Letters, digits and `_`. `{{name}}` in the text, `$WM_VAR_NAME` in a command.
---@field type "shell"|"script"|"date"|"clipboard"|"random"|"choice"|"form"|"echo"|"match"|"global"
---@field params? table See https://wm.garcez.dev/docs/expand#variables
---@field inject_vars? boolean `false`: `{{name}}` in `params` stays as it is.
---@field depends_on? string[]

---@class (exact) wm.ExpandOptions
---@field triggers? string[] Several triggers for one replacement.
---@field vars? wm.ExpandVar[]
---@field word? boolean Only as a whole word: `left_word` and `right_word` together.
---@field left_word? boolean
---@field right_word? boolean
---@field propagate_case? boolean `Teh` gives `The` and `TEH` gives `THE`.
---@field uppercase_style? "uppercase"|"capitalize"|"capitalize_words"
---@field force_mode? "default"|"clipboard"|"keys" Paste or type, whatever the length.
---@field force_clipboard? boolean
---@field label? string The name in `wm expand search`.
---@field description? string The same as `label`, as in a snippet of VS Code.
---@field search_terms? string[]

--- One of `trigger`, `triggers`, `prefix` or `regex`, and one of `replace`, `body`, `html`, `markdown`, `image_path` or `form`.
---@class (exact) wm.ExpandSpec : wm.ExpandOptions
---@field trigger? string
---@field regex? string Must match the end of what was typed. `(?P<name>...)` makes the variable `name`.
---@field replace? string|fun(e: wm.ExpandEvent): string|number|wm.ExpandResult|nil
---@field prefix? string|string[] The same as `trigger` or `triggers`, as in a snippet of VS Code.
---@field body? string|string[] A snippet of VS Code, or its lines: `$1`, `${1:name}`, `${1|a,b|}`, `$0`, `$CLIPBOARD`, `${TM_FILENAME/(.*)/$1/}`.
---@field html? string
---@field markdown? string
---@field image_path? string
---@field form? string The text with `[[field]]` for each field to ask for.
---@field form_fields? table<string, table>

--- Puts `replace` in the place of `trigger` when you type it, in any app: `wm.expand(";mail", "me@example.com")`. A function runs
--- at that time and returns the text; without a result nothing is typed. `$|$` is where the cursor goes. A table takes every key.
--- The text takes `{clipboard}`, `{date}` and the other placeholders of Raycast, and `$CLIPBOARD` or `${1:name}` of VS Code.
--- Only while the config file loads. The YAML files of Espanso work too, in the `match` folder next to this config.
--- See https://wm.garcez.dev/docs/expand
---@overload fun(spec: wm.ExpandSpec)
---@param trigger string
---@param replace string|fun(e: wm.ExpandEvent): string|number|wm.ExpandResult|nil
---@param options? wm.ExpandOptions
function wm.expand(trigger, replace, options) end

--- Runs `handler` when an event happens. The optional `filter` limits it to events with equal field values.
---@overload fun(event: "window_open", handler: fun(e: wm.WindowOpenEvent))
---@overload fun(event: "window_open", filter: wm.EventFilter, handler: fun(e: wm.WindowOpenEvent))
---@overload fun(event: "window_close", handler: fun(e: wm.WindowCloseEvent))
---@overload fun(event: "window_close", filter: wm.EventFilter, handler: fun(e: wm.WindowCloseEvent))
---@overload fun(event: "window_focus", handler: fun(e: wm.WindowFocusEvent))
---@overload fun(event: "window_focus", filter: wm.EventFilter, handler: fun(e: wm.WindowFocusEvent))
---@overload fun(event: "window_title", handler: fun(e: wm.WindowTitleEvent))
---@overload fun(event: "window_title", filter: wm.EventFilter, handler: fun(e: wm.WindowTitleEvent))
---@overload fun(event: "window_floating", handler: fun(e: wm.WindowFloatingEvent))
---@overload fun(event: "window_floating", filter: wm.EventFilter, handler: fun(e: wm.WindowFloatingEvent))
---@overload fun(event: "window_fullscreen", handler: fun(e: wm.WindowFullscreenEvent))
---@overload fun(event: "window_fullscreen", filter: wm.EventFilter, handler: fun(e: wm.WindowFullscreenEvent))
---@overload fun(event: "window_moved", handler: fun(e: wm.WindowMovedEvent))
---@overload fun(event: "window_moved", filter: wm.EventFilter, handler: fun(e: wm.WindowMovedEvent))
---@overload fun(event: "window_swallow", handler: fun(e: wm.WindowSwallowEvent))
---@overload fun(event: "window_swallow", filter: wm.EventFilter, handler: fun(e: wm.WindowSwallowEvent))
---@overload fun(event: "window_unswallow", handler: fun(e: wm.WindowUnswallowEvent))
---@overload fun(event: "window_unswallow", filter: wm.EventFilter, handler: fun(e: wm.WindowUnswallowEvent))
---@overload fun(event: "window_urgent", handler: fun(e: wm.WindowUrgentEvent))
---@overload fun(event: "window_urgent", filter: wm.EventFilter, handler: fun(e: wm.WindowUrgentEvent))
---@overload fun(event: "idle", filter: { seconds: number }, handler: fun(e: wm.IdleEvent))
---@overload fun(event: "resume", handler: fun(e: wm.ResumeEvent))
---@overload fun(event: "resume", filter: wm.EventFilter, handler: fun(e: wm.ResumeEvent))
---@overload fun(event: "session_open", handler: fun(e: wm.SessionOpenEvent))
---@overload fun(event: "session_open", filter: wm.EventFilter, handler: fun(e: wm.SessionOpenEvent))
---@overload fun(event: "session_done", handler: fun(e: wm.SessionDoneEvent))
---@overload fun(event: "session_done", filter: wm.EventFilter, handler: fun(e: wm.SessionDoneEvent))
---@overload fun(event: "workspace_changed", handler: fun(e: wm.WorkspaceChangedEvent))
---@overload fun(event: "workspace_changed", filter: wm.EventFilter, handler: fun(e: wm.WorkspaceChangedEvent))
---@overload fun(event: "special_changed", handler: fun(e: wm.SpecialChangedEvent))
---@overload fun(event: "special_changed", filter: wm.EventFilter, handler: fun(e: wm.SpecialChangedEvent))
---@overload fun(event: "monitor_changed", handler: fun(e: wm.MonitorChangedEvent))
---@overload fun(event: "monitor_changed", filter: wm.EventFilter, handler: fun(e: wm.MonitorChangedEvent))
---@overload fun(event: "displays_changed", handler: fun(e: wm.DisplaysChangedEvent))
---@overload fun(event: "displays_changed", filter: wm.EventFilter, handler: fun(e: wm.DisplaysChangedEvent))
---@overload fun(event: "layout_changed", handler: fun(e: wm.LayoutChangedEvent))
---@overload fun(event: "layout_changed", filter: wm.EventFilter, handler: fun(e: wm.LayoutChangedEvent))
---@overload fun(event: "mode_changed", handler: fun(e: wm.ModeChangedEvent))
---@overload fun(event: "mode_changed", filter: wm.EventFilter, handler: fun(e: wm.ModeChangedEvent))
---@overload fun(event: "menubar_changed", handler: fun(e: wm.MenubarChangedEvent))
---@overload fun(event: "menubar_changed", filter: wm.EventFilter, handler: fun(e: wm.MenubarChangedEvent))
---@overload fun(event: "config_reloaded", handler: fun(e: wm.ConfigReloadedEvent))
---@overload fun(event: "config_reloaded", filter: wm.EventFilter, handler: fun(e: wm.ConfigReloadedEvent))
---@overload fun(event: "group_changed", handler: fun(e: wm.GroupChangedEvent))
---@overload fun(event: "group_changed", filter: wm.EventFilter, handler: fun(e: wm.GroupChangedEvent))
---@overload fun(event: "app_launched", handler: fun(e: wm.AppEvent))
---@overload fun(event: "app_launched", filter: wm.EventFilter, handler: fun(e: wm.AppEvent))
---@overload fun(event: "app_terminated", handler: fun(e: wm.AppEvent))
---@overload fun(event: "app_terminated", filter: wm.EventFilter, handler: fun(e: wm.AppEvent))
---@overload fun(event: "front_app_changed", handler: fun(e: wm.AppEvent))
---@overload fun(event: "front_app_changed", filter: wm.EventFilter, handler: fun(e: wm.AppEvent))
---@overload fun(event: "system_woke", handler: fun(e: wm.SystemWokeEvent))
---@overload fun(event: "system_woke", filter: wm.EventFilter, handler: fun(e: wm.SystemWokeEvent))
---@overload fun(event: "volume_changed", handler: fun(e: wm.VolumeEvent))
---@overload fun(event: "volume_changed", filter: wm.EventFilter, handler: fun(e: wm.VolumeEvent))
---@overload fun(event: "tiling_paused", handler: fun(e: wm.TilingPauseEvent))
---@overload fun(event: "tiling_resumed", handler: fun(e: wm.TilingPauseEvent))
---@param event wm.EventName
---@param filter wm.EventFilter|fun(e: table)
---@param handler? fun(e: table)
function wm.on(event, filter, handler) end

--- Runs a wm command, like `wm <command>` in a shell.
---@param command wm.Command
---@param options? { window: integer|string } `window`: the command acts on this window: an id, or "focused", "app:<name>", "title:<regex>", "mark:<name>", "pid:<n>".
---@return string? stdout nil when the command failed.
---@return string? stderr Only when the command failed.
function wm.dispatch(command, options) end

--- A piece of the text of the menu bar icon.
---@class wm.MenubarSegment
---@field text string
---@field current boolean The piece that the icon draws on a background: the workspace in focus, or a binding mode.

--- Reads the state of wm.
---@overload fun(kind: "windows"): wm.Window[]
---@overload fun(kind: "focused"): wm.Window?
---@overload fun(kind: "workspaces"): wm.Workspace[]
---@overload fun(kind: "monitors"): wm.Monitor[]
---@overload fun(kind: "monitor"): wm.Monitor?
---@overload fun(kind: "memory"): wm.MemorizedWindow[]
---@overload fun(kind: "keyboards"): wm.Keyboard[]
---@overload fun(kind: "volume"): wm.VolumeEvent?
---@overload fun(kind: "tray"): wm.MenuExtra[]
---@overload fun(kind: "menubar"): wm.MenubarSegment[]
---@param kind "windows"|"focused"|"workspaces"|"monitors"|"monitor"|"memory"|"keyboards"|"volume"|"tray"|"menubar"
---@return table?
function wm.query(kind) end

--- Runs a shell command in the background. With `options`, the first window that the command opens (or a window of `options.app`)
--- gets the actions of a rule, within `options.timeout` seconds.
---@param command string
---@param options? wm.ExecOptions
function wm.exec(command, options) end

---@class wm.Timer
---@field cancel fun()

--- Runs `handler` every `seconds` (0.1 to 86400), until `cancel` or a config reload.
---@param seconds number
---@param handler fun()
---@return wm.Timer
function wm.every(seconds, handler) end

--- Runs a shell command and gives `handler` its standard output and exit status. A command that runs longer than 10 seconds is
--- stopped.
---@param command string
---@param handler fun(output: string, status: integer)
function wm.spawn(command, handler) end

-- Bar ----------------------------------------------------------------------------------------------------------

--- A color like "#rrggbb" or "#rrggbbaa".
---@alias wm.Color string

---@class wm.NodeStyle
---@field id? string To find the node with `wm.ui.find` and `wm bar set`.
---@field spacing? number Between the children.
---@field padding? number|number[] A number, { vertical, horizontal } or { top, right, bottom, left }.
---@field align? "start"|"center"|"end"|"stretch" Where the children are across the container. Default "center".
---@field grow? number The share of the free space of the container.
---@field width? number
---@field height? number
---@field min_width? number
---@field max_width? number
---@field min_height? number
---@field max_height? number
---@field color? wm.Color Text and symbols. Inherited by the children.
---@field background? wm.Color With `material`, the tint of the glass.
---@field material? "glass"|"clear" Glass behind the node. Text with no `color` takes the label color of macOS.
---@field radius? number
---@field border_color? wm.Color
---@field border_width? number
---@field font? string Inherited by the children.
---@field font_size? number Inherited by the children. Default 13.
---@field font_weight? "regular"|"medium"|"semibold"|"bold" Inherited by the children.
---@field hidden? boolean
---@field on_click? fun(e: wm.ClickEvent, node: wm.Node)
---@field on_scroll? fun(e: wm.ScrollEvent, node: wm.Node)
---@field on_hover? fun(e: wm.HoverEvent, node: wm.Node)
---@field on_drop? fun(e: wm.DropEvent, node: wm.Node) A dragged node was released on this one.
---@field drag? string|number The node can be dragged; the node that it is dropped on gets this as `e.data`.
---@field drag_mods? ("cmd"|"alt"|"ctrl"|"shift")[] One of these keys must be held to start the drag. Default none.
---@field popup? wm.Node A click opens this tree in a panel that grows out of the bar. Only when the node is made.
---@field closes? boolean A click on this node, in a popup, closes the popup.

---@class (exact) wm.ContainerSpec: wm.NodeStyle
---@field [integer] wm.Node The children.

---@class (exact) wm.TextSpec: wm.NodeStyle
---@field text? string|number|boolean

---@class (exact) wm.IconSpec: wm.NodeStyle
---@field symbol? wm.Symbol The name of an SF Symbol.
---@field app? string A bundle id: the icon of that app.
---@field text? string A glyph, when there is no symbol.

---@class (exact) wm.ImageSpec: wm.NodeStyle
---@field path? string An image file.

---@class (exact) wm.SliderSpec: wm.NodeStyle
---@field value? number 0 to 100.
---@field on_change? fun(e: wm.ChangeEvent, node: wm.Node) The slider was moved, by a click or a drag.

---@class (exact) wm.ChangeEvent
---@field value integer 0 to 100.

---@class (exact) wm.AliasSpec: wm.NodeStyle
---@field item? string The `id` of a menu extra of `wm.query("tray")`.

---@class (exact) wm.MenuExtra
---@field id string
---@field app string Bundle id of the owner.
---@field app_name string
---@field name string "wifi", "battery", "clock" and the like for an icon of macOS, else what the app says about its icon (often empty).

---@class (exact) wm.DropEvent
---@field data string The `drag` of the node that was dropped.
---@field after boolean The pointer was in the second half of the node (right, or bottom in a vertical bar).

---@class (exact) wm.ClickEvent
---@field button "left"|"right"|"middle"
---@field x? number The node on screen, in points from the top left. A click from `wm bar trigger` has none.
---@field y? number
---@field w? number
---@field h? number

---@class (exact) wm.ScrollEvent
---@field delta integer 1 for a scroll up or left, -1 for down or right.

---@class (exact) wm.HoverEvent
---@field inside boolean

---@class wm.Node
---@field id? string
---@field set fun(self: wm.Node, props: table) Changes props; an item also takes `icon`, `label`, `icon_color` and `label_color`.
---@field add fun(self: wm.Node, child: wm.Node): wm.Node
---@field clear fun(self: wm.Node) Removes the children.
---@field remove fun(self: wm.Node)

---@class wm.Item: wm.Node
---@field output? string The output of the last run of `command`.
---@field refresh fun() Runs `script` (and `command`) now.

---@class (exact) wm.ItemSpec: wm.NodeStyle
---@field icon? wm.Icon "sf:<symbol name>", or a glyph.
---@field label? string|number
---@field icon_color? wm.Color
---@field label_color? wm.Color
---@field command? string A shell command; its output is the label, or goes to `script`.
---@field script? fun(item: wm.Item, payload: any, status?: integer) Runs at load, every `update` seconds and on `events`.
---@field update? number Seconds between two runs of `script` or `command`.
---@field events? (wm.EventName|string)[] Also the names of `wm bar trigger`.

---@class (exact) wm.BarSettings
---@field position? "top"|"bottom"|"left"|"right" Default "top".
---@field size? number The height of a horizontal bar, the width of a vertical one. Default 32.
---@field margin? number The space to the edges of the screen.
---@field displays? "all"|"main"|"secondary"|"tertiary"|string|integer A monitor selector, as in `wm.rule`. Default "all".
---@field reserve? boolean Windows stay out of the bar. Default true.
---@field blur? number The radius, 0 to 100, of the blur behind a see-through `background`, popups too. Not with `material`. Default 0.
---@field spacing? number
---@field padding? number|number[]
---@field radius? number
---@field background? wm.Color With `material`, the tint of the glass.
---@field material? "glass"|"clear" A glass bar, as macOS draws it; its popups too. Default: a solid bar.
---@field color? wm.Color
---@field border_color? wm.Color
---@field border_width? number
---@field font? string
---@field font_size? number
---@field font_weight? "regular"|"medium"|"semibold"|"bold"

---@alias wm.WidgetName "apple"|"theme"|"notifications"|"workspaces"|"indicator"|"front_app"|"clock"|"battery"|"volume"|"wifi"|"cpu"|"memory"|"now_playing"|"tray"|string

--- The keys of an item, which replace those of the widget, and the keys of a widget.
---@class wm.WidgetSpec: wm.ItemSpec
---@field format? string `clock`: a format of date-fns, with other zones as in Calendr: "HH:mm | HH:mm@GMT-5 'work'" (see `wm.date`). Default "HH:mm". A format with `%` is one of `os.date`.
---@field interface? string `wifi`: default "en0".
---@field native? boolean `wifi`, `battery`, `volume`: `true` (default) opens the menu of macOS under the widget; `false` opens a popup of wm.
---@field icons? table<string, wm.Icon> The icon of each state, in place of the built-in one. `battery`: charging, full, high, half, low, empty. `volume`: muted, low, medium, high. `wifi`: connected, disconnected, off. `tray`: an app name, a bundle id or an icon name = an icon in place of its picture.
---@field collapsed? boolean `tray`: all the icons go to the panel of the button. Default false.
---@field inline? string[] `tray`: the apps or icon names that stay in the bar; the others go to the panel of a button. Default all.
---@field order_file? string `tray`: where the order of a drag is kept. Default `$XDG_STATE_HOME/wm/<id>-order.txt`, else `~/.local/state/wm/<id>-order.txt`.
---@field limit? integer `tray`: at most this many icons stay in the bar, the first ones from the left; the others go to the panel of a button. Default 5.
---@field only? string[] `tray`: the apps or icon names to show. Default all.
---@field exclude? string[] `tray`: the apps or icon names to leave out.
---@field active? { background?: wm.Color, color?: wm.Color, border_color?: wm.Color, border_width?: number } `workspaces`, `indicator`: the look of the one in focus.
---@field always? (string|integer)[] `workspaces`: workspaces that show even when empty.

---@class wm.Bar
---@field left fun(self: wm.Bar, build: fun()) What `build` adds to the bar goes to the left group. The default.
---@field center fun(self: wm.Bar, build: fun())
---@field right fun(self: wm.Bar, build: fun())
---@field top fun(self: wm.Bar, build: fun()) The same as `left`, for a vertical bar.
---@field bottom fun(self: wm.Bar, build: fun()) The same as `right`, for a vertical bar.
---@field add fun(self: wm.Bar, node: wm.Node): wm.Node
---@field item fun(self: wm.Bar, id: string, spec?: wm.ItemSpec): wm.Item
---@field tray fun(self: wm.Bar, spec?: wm.WidgetSpec): wm.Node The same as `widget("tray", spec)`.
---@field widget fun(self: wm.Bar, name: wm.WidgetName, spec?: wm.WidgetSpec): wm.Node A built-in widget of `wm.ui.widgets`.

--- Adds a bar. Only while the config file loads.
---@param spec? wm.BarSettings
---@return wm.Bar
function wm.bar(spec) end

---@class wm.Ui
---@field row fun(spec?: wm.ContainerSpec): wm.Node
---@field column fun(spec?: wm.ContainerSpec): wm.Node
---@field box fun(spec?: wm.ContainerSpec): wm.Node A row in a horizontal bar, a column in a vertical one.
---@field text fun(spec?: wm.TextSpec): wm.Node
---@field icon fun(spec?: wm.IconSpec): wm.Node
---@field image fun(spec?: wm.ImageSpec): wm.Node
---@field alias fun(spec?: wm.AliasSpec): wm.Node A picture of a menu bar icon.
---@field slider fun(spec?: wm.SliderSpec): wm.Node A track with a knob, for a value from 0 to 100.
---@field spacer fun(spec?: wm.NodeStyle): wm.Node Takes the free space of its container.
---@field find fun(id: string): wm.Node?
---@field widgets table<string, fun(bar: wm.Bar, spec: wm.WidgetSpec): wm.Node> Add your own, or replace a built-in one.


--- Writes to the wm log (`wm logs`, level info, source `lua`). Arguments are joined with a space.
---@param ... any
function wm.log(...) end

--- A time as text, in a format of date-fns (https://date-fns.org/docs/format): `EEE d MMM HH:mm`, `do MMMM`, `PPpp`.
--- `HH:mm@GMT-5` (or `@UTC+5:30`, `@America/New_York`) shows the text before the `@`, up to a space, at that zone.
--- Text in single quotes is shown as it is. An unknown zone is an error.
---@param format string
---@param time? number Seconds, as `os.time()` gives them. Default now.
---@return string
function wm.date(format, time) end
