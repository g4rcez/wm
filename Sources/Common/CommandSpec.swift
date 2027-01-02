import Foundation

public struct CommandSpec: Sendable, Equatable {
    public let path: String
    public let args: String
    public let flags: String
    public let summary: String
    public let details: String?
    public let example: String?

    public init(_ path: String, _ args: String = "", _ flags: String = "", _ summary: String, details: String? = nil, example: String? = nil) {
        self.path = path
        self.args = args
        self.flags = flags
        self.summary = summary
        self.details = details
        self.example = example
    }

    public var words: [String] { path.split(separator: " ").map(String.init) }

    public var signature: String { [path, args].filter { !$0.isEmpty }.joined(separator: " ") }

    public var usage: String { ["wm", path, args, flags].filter { !$0.isEmpty }.joined(separator: " ") }
}

public struct CommandSection: Sendable {
    public let title: String
    public let specs: [CommandSpec]
}

public let commandSections: [CommandSection] = [
    CommandSection(title: "Focus and move", specs: [
        CommandSpec(
            "focus", "<dir>", "[--wrap]", "Focus the window in that direction; --wrap goes around.",
            details: "The nearest tiled window in that direction gets the focus. The floating windows come after the tiled ones: right and\ndown go on to the first floating window from the last tiled one, and then through them; left and up go back. Without\n--wrap the focus stops at the edge (and moves on to the monitor next to it); with it, it goes around to the other side.",
            example: "wm focus left --wrap"),
        CommandSpec(
            "focus back", "", "", "Focus the previous window.",
            details: "The window that had the focus before this one on the workspace. It fails when there is none.",
            example: "wm focus back"),
        CommandSpec(
            "focus urgent", "", "", "Focus the window of the app that asks for attention.",
            details: "An app asks for attention when the badge on its Dock icon appears or grows while you are in another app, as for new mail\nor a message. The app that asked last wins, and it stops asking when you go to it. wm reads the Dock every 2 seconds\n(`urgent` in the config). It fails when no app with a window asks. A Dock bounce without a badge cannot be seen.",
            example: "wm focus urgent"),
        CommandSpec(
            "focus urgent-or-last", "", "", "Focus the urgent window, or else the one used before.",
            details: "Like `focus urgent`; when no app asks for attention, it goes back to the window that had the focus before this one, on any\nworkspace (`focus back` only looks at this workspace).",
            example: "wm focus urgent-or-last"),
        CommandSpec(
            "focus next", "", "[--wrap]", "Focus the next window in layout order.",
            details: "The order is the tiled windows as the layout lists them (columns from left to right), then the floating windows.\nWith --wrap, or wrap_focus in the config, the last window goes on to the first."),
        CommandSpec("focus prev", "", "[--wrap]", "Focus the previous window in layout order."),
        CommandSpec("focus mark", "<name>", "", "Focus the window that has this mark.", example: "wm focus mark mail"),
        CommandSpec(
            "focus app", "<name>", "[--launch]", "Focus a window of the app, or start it (run or raise).",
            details: "`name` is the name or the bundle id of the app, as `--window app:<name>` takes it. The most recent window of the app gets the\nfocus; when the focus is on the app already, the next window of it (so a key pressed again walks through them). With --launch an\napp without a window starts.",
            example: "wm focus app Safari --launch"),
        CommandSpec(
            "focus column", "<first|last|n>", "", "Focus a column of the strip (scrolling).",
            details: "The number counts from 1; a number that is too large means the last column. The window that had the focus last\nin that column gets it.",
            example: "wm focus column 2"),
        CommandSpec(
            "focus stack", "<first|last|n>", "", "Focus a window of this column (scrolling).",
            example: "wm focus stack first"),
        CommandSpec(
            "focus tab", "<next|prev|1-9>", "", "Focus another tab of this tile or column.",
            details: "It works in a tab group of the tiling layout and in a tabbed column of the scrolling layout. next and prev go around.\nIt fails when the window is not in tabs, or when there is no tab with that number.",
            example: "wm focus tab next"),
        CommandSpec(
            "focus strip", "<horizontal|vertical|other>", "", "Focus the other strip (scrolling).",
            details: "It takes the window of that strip that had the focus last, or its first one. `other` is the strip that the focused\nwindow is not in. It fails when the strip has no window.",
            example: "wm focus strip other"),
        CommandSpec("focus window", "<id>", "", "Focus a window by id (see `wm list windows`).", example: "wm focus window 3042"),
        CommandSpec(
            "focus monitor", "<monitor>", "", "Focus another monitor.",
            details: "The monitor is a direction, next, prev, last (the one that had the focus before), a role (main, secondary,\ntertiary), a number (1 is the leftmost) or part of the name. main is the display with the menu bar.",
            example: "wm focus monitor last"),
        CommandSpec(
            "focus layer", "[floating|tiling]", "", "Switch focus between floating and tiling windows.",
            details: "Without an argument it goes to the other layer than the one of the focused window. The window of that layer on this\nworkspace that had the focus last gets it; the command fails when the layer has no window.",
            example: "wm focus layer floating"),
        CommandSpec(
            "move", "<dir> [points]", "[--wrap]", "Move the window; at the edge it goes to the next monitor.",
            details: "A floating window moves by `points` (40 if you leave it out) and stops at the edge of its monitor. With --wrap, or wrap_focus in the\nconfig, a tiled window at the edge goes around to the other end of the workspace instead of to the next monitor."),
        CommandSpec(
            "swap", "<dir>", "[--wrap]", "Exchange places with the window in that direction.",
            details: "With --wrap, or wrap_focus in the config, the window at the edge trades places with the window at the other end."),
        CommandSpec(
            "resize", "<width|height|smart> <+n|-n>", "", "Grow or shrink the window by n points.",
            details: "`width`, `height` and `smart` change the size. A floating window keeps its top left corner for `width` and `height`; `smart` changes both\naround its center (bigger and smaller). A side\n(`left`, `right`, `up` or `down`, as `wm resize left +50`) moves the edge on that side: +n pushes it outward, -n pulls it inward, and the other edges stay.\nA tiled window moves the divider on that side, so a side at the edge of the screen fails (use the opposite side). A floating window stays on its monitor.\n`resize dir <direction> <n>` moves the nearest divider on that axis n points toward the direction, so a window on the far side grows and one on the near side shrinks. It passes on to the next split when one is at its limit, and fails when there is no divider on that axis. A floating window grows for right and down and shrinks for left and up.",
            example: "wm resize width +50"),
    ]),
    CommandSection(title: "Windows", specs: [
        CommandSpec(
            "window close", "", "", "Close the window.",
            details: "It presses the close button of the window, so the app can still ask to save. Use --window to close another one.",
            example: "wm --window app:Safari window close"),
        CommandSpec(
            "window kill", "", "", "End the process of the window at once, as `kill -9`.",
            details: "For an app that does not answer. The whole app ends, with all its windows, and what it did not save is lost: it is not asked, and wm does not ask you either. `window close` is the polite way.",
            example: "wm --window app:Safari window kill"),
        CommandSpec(
            "window float", "[on|off]", "", "Float the window and center it, or tile it again.",
            details: "Without an argument it switches between floating and tiled. `on` and `off` set the state, so running them again\nchanges nothing: the right choice for a script.",
            example: "wm window float on"),
        CommandSpec(
            "window center", "", "", "Float the window (a tiled one first), centered.",
            details: "The size stays; only the place changes. It fails for a window that is minimized or in native fullscreen.",
            example: "wm window center"),
        CommandSpec(
            "window sticky", "", "", "Show the window on every workspace of its monitor.",
            details: "A tiled window floats first. The window follows the workspace that the monitor shows (also a special workspace). Again\nto end it; the window then stays floating on the workspace that it is on. Tiling the window also ends it. `window remember` keeps it.",
            example: "wm window sticky"),
        CommandSpec(
            "window on-top", "[on|off|toggle]", "", "Keep the window above all others, on every workspace.",
            details: "A tiled window floats first. It is `window sticky` and `window layer 0` in one: the window keeps its place when the\nworkspace changes, and stays in front when another window has the focus. `toggle`, or no argument, switches. `off` leaves the\nwindow floating on the workspace that is shown. Tiling the window also ends it. `window remember` keeps it.",
            example: "wm window on-top"),
        CommandSpec(
            "window layer", "<n|none>", "", "Keep the window above the windows without a layer.",
            details: "0 is the front. A higher number is further back, up to 2147483647, but still above every window without a layer. In one\nlayer, the window that had the focus last is in front. `none` ends it: the focus decides again. A tiled window floats first.",
            example: "wm window layer 1"),
        CommandSpec(
            "window pip", "[on|off|toggle]", "[--corner=<corner>] [--all]", "Show a small live picture of the window.",
            details: "The picture floats on every workspace. By default it hides while the window itself is on screen (`pip.hide_when_visible`).\nDrag it to another corner, click it to focus the window, right-click it to close it. `corner` is top-left, top-right,\nbottom-left or bottom-right. It closes with its window. Up to 4 at once. Needs the Screen Recording permission.",
            example: "wm window pip --corner=top-right"),
        CommandSpec(
            "window private", "[on|off|toggle]", "", "Hide the window from screen sharing and recordings.",
            details: "You still see the window and work in it; a share or a recording of the whole display shows what is\nbehind it, as if it did not exist. Its menus are hidden too. It does not hide the window when you share that window itself.\nIt stays on until `off`, also when wm restarts. Needs the Screen Recording permission.",
            example: "wm window private on"),
        CommandSpec(
            "window snap", "<place>", "", "Float the window into a part of the screen.",
            details: "`place` is left, right, top, bottom, top-left, top-right, bottom-left, bottom-right, top-center, bottom-center or center. A floating window fills that part of the work area inside the gaps. A tiled window\nstays tiled: it moves one slot toward that side (`center` does nothing), like `move`. The same place again goes on to the next size: half, a third, two thirds\n(center: 60%, 80%, 40%).",
            example: "wm window snap left"),
        CommandSpec(
            "window place", "<pattern> <n>", "", "Float the window into cell n of a tile pattern.",
            details: "`pattern` is one of `layout tile` (2, 2+1, 2/3, 1-over-2, corner-tl ...), or a template of your config. Cells count from 1, in reading\norder. A floating window fills the cell inside the gaps. A tiled window stays tiled and swaps places with the window at position n of the layout.\n`workspace float-all <pattern>` places all the windows at once.",
            example: "wm window place 2+1 2"),
        CommandSpec(
            "window move-to", "<x> <y>", "", "Move the floating window to a point of the work area.",
            details: "x and y are points from the top left corner of the work area, or a percent of its width and height (`50%`). The size stays\nand the window stays inside the area, so a point near the edge moves it the least that fits. A tiled window floats first.",
            example: "wm window move-to 40 80"),
        CommandSpec(
            "window minimize", "", "", "Minimize the window.",
            details: "It sets the minimized state of the window, as the yellow button does. A minimized window has no place in the layout:\nit ends its fullscreen, and the focus does not go back to it until it shows again.",
            example: "wm window minimize"),
        CommandSpec(
            "window swipe", "<left|right|up|down>", "", "What a swipe on the title bar does.",
            details: "A floating window snaps to the left or right half (`window snap`), or fills the screen (up, `window fullscreen`). A tiled\nwindow moves in its layout (`move`), or is maximized (up, `window maximize`). Down minimizes both. The built-in title bar\ngestures run this command; see `trackpad.title_bar`.",
            example: "wm window swipe left"),
        CommandSpec("window fullscreen", "", "", "Fill the work area with no gaps, or go back."),
        CommandSpec("window maximize", "", "", "Fill the work area inside the gaps, or go back."),
        CommandSpec("window raise-floating", "", "", "Bring the floating windows to the front."),
        CommandSpec("window rescue", "", "", "Move floating windows that are off screen back onto it."),
        CommandSpec(
            "window center-all", "", "", "Gather every window here, floating and centered.",
            details: "For windows that went missing. Every window of every workspace comes to the workspace of the focused monitor, floats (a tiled one first),\nkeeps its size and goes to the middle of that monitor; a window larger than the work area starts at its corner. They pile up in the middle, and\nfullscreen and maximize on this workspace end so that nothing covers them. It needs no focused window. A minimized window, one in native\nfullscreen or one of a hidden app is left alone. `workspace float-all off` tiles the windows again.",
            example: "wm window center-all"),
        CommandSpec(
            "window native-fullscreen", "", "", "Enter or leave macOS fullscreen.",
            details: "The window goes to a Space of its own and wm leaves it out of the layout. When it leaves fullscreen it comes back\nto its workspace."),
        CommandSpec(
            "window mark", "<name>", "", "Give the window a name.",
            details: "A name belongs to one window; marking another window with it moves the mark. Marks last until the window closes\nand are saved with the layout. `wm --window mark:<name> ...` and `wm focus mark <name>` find the window.",
            example: "wm window mark mail"),
        CommandSpec(
            "window unmark", "[name]", "", "Remove one mark, or all marks of the window.",
            details: "A name that is a mark of another window is an error: the mark stays where it is."),
        CommandSpec(
            "window remember", "", "[--title]", "Keep this window's state for the next window of the app.",
            details: "Keeps the workspace and monitor, floating or tiled, the place and size of a floating window, maximized, pseudo, the column width and\nstrip, and the marks. When a window of the same app opens later, it gets them and the focus. With --title the window must\nalso have this exact title. Remembering again replaces the entry. Windows that are open when wm starts are not moved.\n`wm memory list` shows the entries and `wm memory forget` removes one.",
            example: "wm window remember --title"),
        CommandSpec("window forget", "", "[--title]", "Forget what `window remember` kept for this app.", example: "wm window forget"),
        CommandSpec(
            "window pseudo", "", "", "Keep the window's own size, centered in its tile.",
            details: "The window keeps the size it has now. A tile that is smaller than that cuts it down. Run it again to tile the\nwindow normally."),
        CommandSpec(
            "window group", "<next|prev>", "", "Show the next or previous tab of the float group.",
            details: "Floating windows make a group when you hold Cmd and drop one on the middle of another: they share one frame, and one\nof them shows. Dragging the window that shows out of the group takes it out.",
            example: "wm window group next"),
        CommandSpec("window ungroup", "", "", "Take the window out of its float group."),
        CommandSpec(
            "group new", "<name>", "", "Make an empty window group on the workspace.",
            details: "A group is a named set of windows of one workspace, listed together in `wm sidebar`. It changes nothing in the layout, and every\nwindow stays on screen. A window is in one group at most. Groups are saved across restarts. They are not the float groups of\n`window group`. The names next and prev cannot be used.",
            example: "wm group new web"),
        CommandSpec(
            "group add", "<name>", "", "Put the window in a group, which is made when missing.",
            example: "wm group add web"),
        CommandSpec("group remove", "", "", "Take the window out of its group."),
        CommandSpec(
            "group rename", "<old> <new>", "", "Rename a group of the workspace.",
            example: "wm group rename \"Group 1\" web"),
        CommandSpec("group delete", "<name>", "", "Delete a group; its windows stay, in no group."),
        CommandSpec(
            "group focus", "<name|next|prev>", "", "Focus the window of a group that you used last.",
            details: "next and prev go from the group of the focused window to the next or previous group that has a window, and wrap around.",
            example: "wm group focus next"),
        CommandSpec(
            "window send workspace", "<name>", "[--stay] [--tile] [--column]", "Send the window to a workspace; --stay keeps the view.",
            details: "The name can also be next, prev or empty (see `wm help workspace`). On an empty workspace the window arrives maximized until another window is tiled there; on one that has windows it joins the layout and the\nlayout is balanced. With --tile it only joins the layout. `special:<name>` is a special workspace.\nWith --column the whole column goes (scrolling), with its stack, width and tabs, and joins the layout like --tile.\nThe workspace that the window is on already changes nothing.",
            example: "wm window send workspace 3 --stay"),
        CommandSpec(
            "window send monitor", "<monitor>", "[--tile] [--column]", "Send the window to another monitor and follow it.",
            details: "The monitor is the same as in `wm help focus monitor`. --column sends the whole column (see `wm help window send workspace`).",
            example: "wm window send monitor main"),
        CommandSpec("window send strip", "<horizontal|vertical>", "", "Move the window to the other strip (scrolling)."),
    ]),
    CommandSection(title: "Workspaces", specs: [
        CommandSpec(
            "workspace", "<name|back>", "", "Show a workspace on the focused monitor.",
            details: "Names with a meaning: back (the previous workspace), next and prev (the workspaces in use, wrapping around)\nand empty (the lowest free number).\nWith workspaces = \"native\" this switches to the macOS desktop of the workspace, and makes the desktop first when it does not exist\n(before macOS 27, Mission Control shows for a moment); next and prev walk the desktops of the focused display.\nA name needs more than spaces. With a `workspaces` limit in the config, a number is 1 to that limit.\nFloating windows keep their place relative to the monitor: on another monitor they move along.",
            example: "wm workspace next"),
        CommandSpec(
            "workspace all", "<layout>", "", "Give every workspace this layout.",
            details: "`layout` is scrolling, tiling, master, monocle, grid or floating, or the name of a `wm.layout`, as in `layout set`. It converts every workspace, special\nones too, and the workspaces that open later get it as well, until a reload of the config says another default. Into\n`floating`, the windows float where they are.",
            example: "wm workspace all scrolling"),
        CommandSpec(
            "workspace move monitor", "<monitor>", "", "Move this workspace to another monitor.",
            details: "That monitor shows the workspace from now on, and this monitor shows the lowest free workspace number. A workspace\nthat a wm.workspace rule binds to a monitor stays there. The monitor is the same as in `wm help focus monitor`.\nNot available with workspaces = \"native\": a desktop stays on its display.",
            example: "wm workspace move monitor right"),
        CommandSpec(
            "workspace float-all", "[off|pattern]", "", "Float every window of this workspace, or tile them again.",
            details: "It acts on the workspace that the focused monitor shows. Each window floats where it is, as `window float on` does. `off` tiles\nthem all again. With a pattern of `layout tile` (2, 2+1, 2/3, 1-over-2, center ...) the windows float into its cells, the tiled ones in\nlayout order first; a window past the last cell stays where it is. All of them set the state, so running them twice changes nothing.\nA minimized window or one in native fullscreen is left alone.",
            example: "wm workspace float-all 2+1"),
        CommandSpec(
            "workspace special", "[name]", "[--next] [--prev]", "Show or hide a special workspace (default: special).",
            details: "--next shows one window of it at a time: first the one that you used last, then the next one, around the end. --prev goes the\nother way. The same command without an option hides it.",
            example: "wm workspace special term --next"),
        CommandSpec(
            "workspace swap", "<name>", "", "Exchange the windows of this workspace with another one.",
            details: "The windows of the two workspaces change places, with their layouts, and the monitor stays on this workspace. next, prev, empty\nand back work too. `layout undo` does not take it back: run it again.",
            example: "wm workspace swap 3"),
        CommandSpec(
            "workspaces balance", "[count]", "", "Spread the windows evenly over the workspaces.",
            details: "With as many workspaces as windows, or more, each workspace gets one window. With more windows, no workspace gets more than one window\nabove another. A window moves only when it has to. The workspaces are 1 to `count` (at most 999), or to the `workspaces` limit of the config when\nthere is no count (an error when neither is set). With workspaces = \"native\" they are the first desktops. Sticky, minimized and\nspecial-workspace windows stay.",
            example: "wm workspaces balance 4"),
        CommandSpec(
            "window card", "[open|close|toggle]", "", "Show a card with keys for the window under the pointer.",
            details: "The window under the pointer dims, and a card with its app shows over it. A digit sends the window to that workspace (0 is the tenth), + to the first empty workspace, f floats it or tiles it, s makes it sticky, m maximizes it, p shows it as a picture, an arrow swaps it with its neighbor, and any other key closes the card. The view stays where it is. The buttons of the card do the same with a click. `card.hold` in the config opens the card when you hold some modifiers alone, for example \"alt-shift\".",
            example: "wm window card"),
        CommandSpec(
            "window send-tab", "workspace <name>", "[--follow]", "Send the active tab of the window to a workspace.",
            details: "Presses \"Move Tab to New Window\" in the menus of the app (Safari, Finder, Terminal, Ghostty, Chrome and others with native tabs), and the window that this opens goes to the workspace. The view stays where it is, unless --follow shows the workspace and focuses the window. A window with one tab, or an app with no such item, goes whole, as with `window send workspace`.",
            example: "wm window send-tab workspace 2"),
        CommandSpec(
            "app send", "<app> workspace <name>", "[--follow]", "Send every window of an app to a workspace.",
            details: "The app is its name or its bundle id. The windows only join the layout of the workspace. The view stays where it is, unless --follow shows the workspace and focuses the app. Sticky windows stay. `layout undo` takes the move back.",
            example: "wm app send Slack workspace 3"),
        CommandSpec(
            "app kill", "<app>", "", "End every process of an app at once, as `killall -9`.",
            details: "The app is its name or its bundle id, with or without a window: an app of the menu bar works too. What it did not save is lost. The command fails when no such app runs.",
            example: "wm app kill Slack"),
        CommandSpec(
            "workspaces list", "", "[--json]", "List the workspaces that settings.toml defines.",
            details: "It reads the file, so it works without the daemon. `wm list workspaces` shows the workspaces that exist now.",
            example: "wm workspaces list"),
        CommandSpec(
            "workspaces assign", "<name> <monitor>", "", "Open a workspace on a monitor.",
            details: "Saves `monitor` of the [[workspace]] in settings.toml, and adds the workspace when it is not there. The monitor is main, secondary, tertiary, a number, or a part of the name of a display. A workspace that init.lua defines with wm.workspace is not changed by the file.",
            example: "wm workspaces assign 3 secondary"),
        CommandSpec(
            "workspaces launch", "<name> <app>...", "[--clear]", "Start apps on a workspace when wm starts.",
            details: "Saves `launch` of the [[workspace]] in settings.toml: when wm starts, each app that does not run starts, and its first window opens on this workspace. An app is a name or a bundle id. --clear removes the list.",
            example: "wm workspaces launch 2 Slack com.apple.Notes"),
        CommandSpec(
            "workspaces clear", "<name>", "", "Remove a workspace from settings.toml.",
            details: "The workspace stays, with the layout and the monitor that init.lua or the defaults give it.",
            example: "wm workspaces clear 3"),
    ]),
    CommandSection(title: "Layout", specs: [
        CommandSpec(
            "layout set", "<layout>", "", "Switch the layout of the workspace.",
            details: "`layout` is scrolling, tiling, master, monocle, grid or floating, or the name of a `wm.layout` in init.lua. The layout belongs to the workspace: the other workspaces keep theirs. `wm list workspaces` shows each one.\n`floating` floats every window where it is, and a window that opens floats in the frame that tiling would give it. A window that\nthe old layout hid (monocle, a column scrolled away) floats on the screen. A switch to another layout leaves the windows floating;\nonly the windows that open later are tiled. The layout that the workspace already has changes nothing.",
            example: "wm layout set master"),
        CommandSpec(
            "layout set toggle", "<layout> <layout> ...", "", "Switch to the next layout of a list.",
            details: "Each run takes the layout after the current one, and goes around. A workspace with a layout that is not in the list takes the\nfirst one. Name two or more, each once.",
            example: "wm layout set toggle scrolling master"),
        CommandSpec(
            "layout master promote", "", "", "Swap the window with the master.",
            details: "The focused window and the first master change places. When the focused window is the master, the first window of the stack\ntakes its place."),
        CommandSpec(
            "layout master count", "<n>", "", "Set how many windows are masters (master layout).",
            details: "A `wm.layout` gets the number as `main_count`.\n`n` sets the count (1 or more); +n and -n change it. With more masters than windows they all share the master area.",
            example: "wm layout master count +1"),
        CommandSpec(
            "layout master ratio", "<ratio>", "", "Set the share of the master area (master layout).",
            details: "A `wm.layout` gets the ratio as `main_ratio`.\nA ratio from 0.1 to 0.9 sets it; +0.05 and -0.05 change it. `resize width` and the mouse change it too.",
            example: "wm layout master ratio 0.6"),
        CommandSpec(
            "layout master orientation", "[place]", "", "Move the master area (master layout).",
            details: "`place` is left, right, top, bottom, center or next. left, right, top and bottom put the master on that side. center puts it in the middle with the stack on both sides.\nWithout a name, or with next, it goes to the next one in that order.",
            example: "wm layout master orientation center"),
        CommandSpec(
            "layout strip orientation", "<way>", "", "Turn the strip of the workspace (scrolling).",
            details: "`way` is horizontal, vertical, auto (vertical on a monitor taller than wide) or toggle. It wins over\n`scrolling.orientation` on this workspace until it takes another layout or wm stops without saving its state.",
            example: "wm layout strip orientation toggle"),
        CommandSpec(
            "layout strip side", "<left|right|toggle>", "", "Move the zone of the second strip (scrolling).",
            details: "It wins over `scrolling.vertical.side` on this workspace. When the main strip runs vertically, left is the top of the\nscreen and right is the bottom.",
            example: "wm layout strip side toggle"),
        CommandSpec(
            "layout balance", "", "", "Give every window (or column) an equal share.",
            details: "It acts on the whole workspace, so no window has to be in focus (a floating window, or the desktop, is fine). It also ends maximize and fullscreen on that workspace, and a maximized scrolling column takes its share with the others. In scrolling, every column of both strips fits on screen, the windows of a stack get equal heights (or widths)\nand the vertical zone goes back to its configured width. It writes the size and position of every tiled window again, so a window that you or its app resized goes back to its share. Floating windows are brought fully onto the screen. An app that refuses its share keeps its size and moves inside the screen."),
        CommandSpec(
            "layout undo", "[workspace]", "", "Go back to the layout before the last change.",
            details: "A change is what a command or the mouse did to the arrangement of a workspace: a swap, a move, a resize, balance,\na tile pattern, floating a window, maximize, another layout. A `batch` and a drag count as one. Opening, closing and sending\na window to another workspace are not changes: undo never moves a window between workspaces. wm keeps 50 steps for each\nworkspace until it stops. Without a name it acts on the focused workspace.",
            example: "wm layout undo"),
        CommandSpec("layout redo", "[workspace]", "", "Do again what `layout undo` took back."),
        CommandSpec(
            "layout rotate", "[cw|ccw]", "", "Move every window one slot around the layout.",
            details: "cw (the default) moves each window to the next slot, ccw to the previous one.",
            example: "wm layout rotate ccw"),
        CommandSpec("layout flip", "", "", "Turn every split from side by side to stacked (tiling)."),
        CommandSpec(
            "layout tile", "[pattern|chain]", "", "Arrange windows in a pattern; no pattern opens a picker.",
            details: "Patterns: 2, 3, 4, 5, 6, 2+1, 1+2, 2/3, 3/4 (big window on the left), 1/4 (big window on the right), center (tiling: the windows share the middle two thirds, any number of them). `chain` goes back to the plain layout. A config can list its own patterns with `templates` in `tiling` and `scrolling`.\nScrolling: the window and the next ones fill one screen. Tiling: all tiled windows take the pattern. Extra windows float; with fewer windows they tile the part of the pattern that fits them (or float into the first cells), and the rest stays empty. Scrolling with too few windows in the strip floats them into the first cells.",
            example: "wm layout tile 2+1"),
        CommandSpec("layout split", "<toggle|swap>", "", "Flip the window's split, or swap its two sides (tiling)."),
        CommandSpec("layout split root", "", "", "Make the window a child of the root: half the screen."),
        CommandSpec(
            "layout split ratio", "<0.1-0.9|+n|-n>", "", "Set or change the share of the window in its split.",
            example: "wm layout split ratio 0.7"),
        CommandSpec(
            "layout preselect", "<dir>", "", "The next window opens on that side, once (tiling).",
            example: "wm layout preselect down"),
        CommandSpec("layout column width", "<fraction|cycle>", "", "Set the column width (scrolling).", example: "wm layout column width 0.5"),
        CommandSpec("layout column match", "", "", "Give every column the width of this one (scrolling)."),
        CommandSpec("layout column expand", "", "", "Grow this column into the free room (scrolling)."),
        CommandSpec("layout column center", "", "", "Scroll the strip to center this column (scrolling)."),
        CommandSpec("layout column center-visible", "", "", "Center the columns that are fully on screen (scrolling)."),
        CommandSpec(
            "layout column move", "<first|last|n>", "", "Move this column to a place in the strip (scrolling).",
            example: "wm layout column move first"),
        CommandSpec(
            "layout stack", "<join|leave|tabs|equalize>", "", "Make stacks (scrolling) or tab groups (tiling).",
            details: "join and leave take a side: `layout stack join right` puts the window at the bottom of the column on its right,\n`layout stack leave left` puts it in a new column on its left. Without a side, join goes left and leave goes right.\nIn the vertical strip left and right mean up and down.\n`tabs` shows the column as tabs; a column with one window takes in the column before it, or the next one.\n`equalize` evens out the heights. Maximized windows stay maximized in their group.\nTiling: `join` makes the window a tab of the tile on that side, and `leave` gives the tab its own tile on that side of the group.\n`tabs` makes one group of the tile and the tiles that share its split, or splits a group into tiles again. They fail when\nthere is nothing to join, leave or group. `equalize` and `height` are for scrolling only. `focus tab` goes to another tab.",
            example: "wm layout stack join left"),
        CommandSpec("layout stack height", "<fraction|cycle>", "", "Set the height of the window in its stack (scrolling).", example: "wm layout stack height 0.5"),
    ]),
    CommandSection(title: "Interface", specs: [
        CommandSpec(
            "switcher", "[next|prev|commit|cancel]", "[--all]", "Open the Alt+Tab window switcher.",
            details: "It shows the windows of the workspace. With --all it lists the windows of every workspace, most recent first, and\nchoosing one shows its workspace. Cmd-W closes the selected window; the panel stays open without it.",
            example: "wm switcher --all"),
        CommandSpec(
            "zen", "[on|off]", "", "Show only the focused window, centered; hide the others.",
            details: "The other windows of the workspace are moved off screen, like the windows of a hidden workspace; the layout is not changed.\nFocusing another window shows that one instead. `zen.width` in the config sets the width (default 0.7 of the work area).\nWithout an argument it turns the mode on or off. A fullscreen window wins over it.",
            example: "wm zen"),
        CommandSpec(
            "sidebar", "[open|close|toggle]", "", "Show workspaces and window groups at a screen edge.",
            details: "It lists every workspace, and the windows of the focused one sorted by their groups (see `wm help group new`). A click focuses a\nwindow, shows a workspace or focuses a group. Drag a row, or a window itself, onto a window to group the two, onto a group to\njoin it, onto New Group to start one, onto the Windows header to leave its group, or onto a workspace to send it there. The\nright click on a group deletes it. The tiled windows make room for it. It stays on the display that had the focus when it\nopened. `sidebar` in the config sets the side, the width and whether it is open at start.",
            example: "wm sidebar"),
        CommandSpec(
            "overview", "[open|close|toggle|spread]", "", "Show all workspaces; type to find a window or app.",
            details: "Every workspace is a small copy of its screen, in one column that scrolls; yours is in the middle. Typing searches, the\narrows move, Return focuses, Cmd-W closes the selected window, and dragging a window onto another workspace moves it there.\nThe search also finds the installed apps that have no window: Tab goes to them after the windows, up and down choose the workspace, and\nReturn opens the app there.\nWithout an argument it opens or closes the overview; `open` and `close` do only that (the swipes of 4 fingers use them).\n`spread` shows every window of every workspace in one grid instead, each with a label: typing it focuses the window. h j k l and\nthe arrows move there.",
            example: "wm overview spread"),
        CommandSpec(
            "hints", "[all|window] [open|close|toggle]", "[--wait]", "Label every clickable element; type a label to click it.",
            details: "`all` (the default) labels every window that shows on the screen; `window` only the focused window. Every button, link, field and tab (web pages too), the menu bar, the menu extras and the Dock gets a\nlabel of two letters, as in the flash plugin of Neovim. Typing the label clicks the element; Shift on the second letter\nright-clicks and Cmd Cmd-clicks. / starts a search as in fzf: words in any order, each with its letters in order (`sv as` finds\nSave As). The matches keep their labels, and a letter that could continue the word is never the first letter of a label.\nBackspace undoes a letter. Return clicks the focused (Tab, Down, Ctrl-N) or only match, and again soon after double-clicks.\nEscape closes. With --wait the search starts at once, a label only highlights its element (so does the first match), and\nReturn clicks it, Shift-Return right-clicks, Cmd-Return Cmd-clicks.",
            example: "wm hints window --wait"),
        CommandSpec(
            "scroll", "[open|close|toggle]", "", "Scroll the focused window with h j k l.",
            details: "The scroll areas of the focused window get numbers; the largest one is active, and the pointer moves to it. h j k l scroll,\nShift makes them dash, d and u go half a page, gg and G go to the top and the bottom. Tab, the arrows, Ctrl-N and Ctrl-P, or\na digit, change the area. Escape closes.",
            example: "wm scroll toggle"),
        CommandSpec(
            "jump", "[open|close|toggle]", "[--swap] [--close]", "Number the visible windows; type a number to pick one.",
            details: "Every window on the workspaces that the monitors show gets a giant number in its middle: 1, 2, 3… from left to right over the\ndisplays, then from top to bottom. Typing the number focuses the window. With ten windows or more, 1 waits for a second digit;\nReturn picks the shorter number, and Backspace undoes a digit. With --swap the window trades places with the focused one (two\ntiled windows of one workspace; any other pair just moves the focus). With --close the window closes. Escape or a click\ncloses the mode.",
            example: "wm jump --swap"),
        CommandSpec(
            "select", "[open|close|toggle]", "", "Search the text on the screen; copy it or right-click it.",
            details: "Reads the text of the windows on the focused display. Typing searches it: case and accents do not count, and the places\nof the text are highlighted. Tab, the arrows, Ctrl-N and Ctrl-P change the focused one, and Return selects it. Then the keys\nare commands: h l move by a character, w b e by a word, j k by a line, 0 and $ go to the ends of the line, and v extends the\nselection. The two letters of a label take the selection to that match, and a second label extends it to there. y, Cmd-C or\nReturn copies, Shift-Return right-clicks, / goes back to the search and Escape closes. `wm.config { select = { keys = ... } }` changes\nthese keys.",
            example: "wm select"),
        CommandSpec(
            "palette", "[list]", "[--cmdtab] [--reverse]", "Search apps, windows, tabs, commands and menu items.",
            details: "One text field over a list. It starts with your favorites, what ran last and the running apps with their windows. Typing finds\nthe windows, the apps of the Mac, the tabs of Chromium browsers, of Rex and of tmux, and the wm commands. A sum such as 12*1.5\nshows its result, which Return copies.\nThe filters under the field show one kind: a click, Option-Left and Option-Right, or the arrows without text change it.\n`>` is the filter of the commands (Tab completes one, and after a command it lists what can follow), `/` of the menu items of\nthe app that was in front, and `;` of the texts that you copied (with `palette = { clipboard_history = true }` in the config).\nUp and down (or Ctrl-J and Ctrl-K) move, Return or a double click runs the row and Escape closes. Cmd-K lists what else the row\ncan do, Shift-Cmd-F makes it a favorite, Cmd-1 to Cmd-9 run the favorites and Cmd-, opens the settings.\nThe list to start in is windows, apps, tabs, commands, menu or clipboard. The tabs list holds the tabs of\nbrowsers, Rex and tmux, and the windows of the apps that have no tabs: a window is the tab of such an app.\n--cmdtab works like the Cmd+Tab of macOS: it lists the running apps, selects the previous one, Tab and Shift+Tab move while you hold\nthe modifier, and letting go of it switches to the app. wm swallows those keys, so the macOS switcher does not open.\n--reverse starts from the last app (bind it to cmd-shift-tab).",
            example: "wm palette --cmdtab"),
        CommandSpec(
            "cheatsheet", "[tui|gui|cli]", "", "Show the keys of the config, grouped, with a filter.",
            details: "Every key bind of the config, in sections (focus, windows, workspaces ...), with the keys as caps. Binds that only differ in a\ndirection or a number are one row (`✦ ←↑↓→`, `✦ 1–9`). A mode other than `main` has its own page. A bind with `hidden = true`\nis left out, as in the key panel. Typing filters the rows; Escape clears the filter, and closes the sheet when there is none.\ntui draws in the terminal (←/→ change the mode, ↑/↓ scroll). Without a terminal on stdout it prints the sheet as text, and when\nwm does not run it reads the config file. cli prints every bind as plain text, one per line (`alt+shift+H  # Swap left  [focus swap left]`), with no colors or columns, for grep, less, more and cat. gui opens a panel over the screen (run it again to close it). Without a word it is tui\nin a terminal and gui everywhere else, so a bind such as `wm.bind(\"hyper-k\", \"cheatsheet\")` opens the panel.",
            example: "wm cheatsheet gui"),
        CommandSpec(
            "choose", "", "[--prompt=<text>]", "Choose one line of the standard input, as dmenu does.",
            details: "It shows the lines in the panel of the palette, waits, and prints the line that you choose. Typing filters: the letters in order are enough. When no line matches, Return prints the text that you typed. A tab in a line starts a dimmer detail, and the whole line is printed. Blank lines are left out. The exit code is 1 when you close the panel without a choice. It takes up to 10000 lines and 1 MB, and shows the first 1000 that match. A second `choose` closes the first. It only works from the command line or a script, not from a bind, `batch` or Lua: bind `exec` with a script.",
            example: "git branch --format='%(refname:short)' | wm choose --prompt='Switch to' | xargs git switch"),
        CommandSpec("palette clear", "", "", "Forget the texts copied before."),
        CommandSpec(
            "palette forget", "", "", "Forget what ran in the palette.",
            details: "The palette remembers the apps and commands that you run in it, and what you typed to find them: they are the Recent list, and\ncome first among equal matches. This forgets both. The favorites stay.",
            example: "wm palette forget"),
        CommandSpec(
            "palette reset", "", "", "Put the palette back at its first place on the screen.",
            details: "The palette opens where you last dragged it. This forgets that spot: the palette opens centered, a little above the\nmiddle, again. Cmd-0 does the same while the palette is open.",
            example: "wm palette reset"),
        CommandSpec(
            "menu", "[apple|wm]", "", "Show the menus of the app, of Apple or of wm.",
            details: "It reads the menu bar of the app of the window (the focused app) and shows it as a menu at the mouse pointer. An item\nthat you choose runs in that app. It shows what the app gives to the Accessibility API; an app that fills its menus\nonly when you open them can show fewer items. `wm menu apple` shows the Apple menu, as the `apple` widget of the bar does.\n`wm menu wm` shows the menu of the wm icon (tile windows, reload, doctor, quit), as the `indicator` widget does.",
            example: "wm menu"),
        CommandSpec(
            "mode", "<name|back>", "", "Switch the binding mode (`back`: the one before).",
            details: "A mode is a set of key binds that the config defines. `wm list binds` shows them. The command fails for a mode that\ndoes not exist, and then lists the modes.",
            example: "wm mode resize"),
        CommandSpec(
            "pointer", "<window|monitor>", "", "Move the mouse pointer to the center of the target.",
            details: "`window` is the window that the command acts on; `monitor` is the work area of the focused monitor.",
            example: "wm pointer monitor"),
        CommandSpec(
            "exec", "[options] <command>", "", "Run a shell command (--window sets $WM_WINDOW_ID).",
            details: "Options make a rule for the window that the command opens: --float, --tile, --center, --maximize, --no-focus,\n--workspace <w>, --monitor <m>, --width <f>, --size <w>,<h>, --layout <kind>. End them with `--`. The window is found by\nprocess, so the program itself works as it is. For `open -a`, or an app that hands the work to a copy that already runs, add\n--app <bundle id or name>: the first new window of that app takes the options. The options wait 15 seconds for the window, or\n--timeout <seconds> (1 to 600). --app and --timeout need an option for the window too. A `--verbose` after `exec` belongs to the shell command.",
            example: "wm exec --float --center --size 0.5,0.5 -- /Applications/Foo.app/Contents/MacOS/foo"),
        CommandSpec(
            "batch", "<commands>", "", "Run commands in order; stops at the first error.",
            details: "Separate the commands with `;` (quote a `;` that belongs to a command). They run in order, all on the window that\n--window names. The first one that fails stops the batch: its error and its exit code are the answer. A batch cannot\nhold another batch.",
            example: "wm batch 'workspace 2; layout set tiling'"),
        CommandSpec(
            "animations", "[on|off] [kind]", "[--json]", "Show the animations, or switch them on or off.",
            details: "With no word it lists the kinds of animation and whether each one runs: windows (moves and resizes), workspaces and\nspecial (the slide of a workspace switch and of a special workspace toggle) and overlays (the fades of the switcher, the overview\nand the cheatsheet). `off` and `on` switch every animation, or only `kind`, until the next reload; the config keys are\n`animations.enabled` and `animations.<kind>.enabled`.",
            example: "wm animations off overlays"),
        CommandSpec(
            "set", "<key> <value>", "", "Change a config value until the next reload.",
            details: "The key is the config path, for example gaps.inner or tiling.split_ratio. Lists are comma-separated\n(scrolling.presets 0.3,0.5,1). `workspaces` and `url` only change in the config file.",
            example: "wm set gaps.inner 4"),
        CommandSpec(
            "menubar set", "<text>", "", "Show this text in the menu bar icon.",
            details: "The icon shows the text as it is, in place of the workspaces, until `wm menubar reset` or a restart. It is for the\nLua config: a `wm.on` handler can build the text from `wm.query` and call `wm.dispatch(\"menubar set ...\")`.\nThe automatic text is set with `menubar` in `wm.config`.",
            example: "wm menubar set 'build: ok'"),
        CommandSpec("menubar reset", "", "", "Go back to the automatic menu bar text."),
        CommandSpec(
            "volume", "<0-100|mute|unmute|toggle>", "", "Set the volume of the output device, or its mute.",
            details: "macOS shows its volume panel, as for the volume keys. A level above 0 also unmutes. A device without a volume of its own (an HDMI display, for one) cannot be set.",
            example: "wm volume 40"),
        CommandSpec(
            "expand", "[on|off|toggle]", "", "Show the state of text expansion, or switch it.",
            details: "Text expansion puts text in the place of a trigger that you type: the matches of `wm.expand` in the config, and those of\nthe YAML files in the `match` folder next to it. on, off and toggle last until the next reload.",
            example: "wm expand toggle"),
        CommandSpec("expand list", "", "[--json]", "List the triggers of text expansion.", example: "wm expand list --json"),
        CommandSpec(
            "expand search", "", "", "Search the text expansions, and insert one.",
            details: "A list with a filter over the labels, the triggers and the search terms. Return inserts the match in the app in front.",
            example: "wm expand search"),
        CommandSpec(
            "expand run", "<trigger>", "", "Insert the replacement of a trigger.",
            details: "It goes in the app in front, as if the trigger had just been typed. A text that matches a `regex` works too. In a shell, put\nthe trigger in quotes.",
            example: "wm expand run ';date'"),
        CommandSpec(
            "theme", "[list | set <name|none> | pick]", "", "Show, list, set or pick the color theme.",
            details: "A theme gives the colors of the bar, the overlays, the window border, the tab indicator and the hints\nthat the config does not set, and of other apps with `theme.apps` and `theme.templates`. `pick` opens the picker; `none` goes back to the colors of the config alone.\nThe choice is kept in $XDG_STATE_HOME/wm/theme and survives a restart.",
            example: "wm theme set catppuccin-mocha"),
        CommandSpec(
            "bar set", "<id> <key=value> ...", "", "Change a node of a bar made with `wm.bar`.",
            details: "The keys are those of the node, for example `label`, `color` or `hidden`. `true`, `false` and numbers are read as such;\nany other value is text. The change lasts until the next reload.",
            example: "wm bar set build label=ok color='#a6e3a1'"),
        CommandSpec(
            "bar press", "<id> ... [--at x] [url]", "", "Click a menu bar icon, as `bar:tray` does.",
            details: "An id is the `id` of an entry of `wm.query(\"tray\")`. The first id that macOS shows is clicked. It needs Accessibility.\nWith --at and menubar.hide_native, the real icon moves to that x first, so its menu opens there.\n--button right sends a right click.\nWhen macOS shows none of them, the url opens, for example a pane of System Settings.",
            example: "wm bar press com.apple.menuextra.wifi"),
        CommandSpec(
            "bar trigger", "<event> [key=value ...]", "", "Send an event of your own to Lua.",
            details: "For a script that tells the bar that something changed. The event reaches `wm.on(\"<event>\", ...)` and the items that\nname it in `events`. The keys become fields of the event.",
            example: "wm bar trigger mail unread=3"),
        CommandSpec(
            "notify", "<text>", "[--type=wm|native] [--seconds=n]", "Show a message on screen, or a notification of macOS.",
            details: "A message of wm stays for 2 seconds (or n). With --type=native it is a notification of macOS, which stays in Notification\nCenter. The first one asks for permission, and it needs wm.app.",
            example: "wm notify --type=native 'build done'"),
        CommandSpec(
            "key send", "<chord>", "", "Send a key to the window's app, without focusing it.",
            details: "Use --window to choose the app. For a global hotkey of an app: bind a chord to this command.",
            example: "wm --window app:OBS key send cmd-shift-r"),
        CommandSpec(
            "key press", "<chord>", "", "Type a key, as if you pressed it.",
            details: "A chord such as cmd-shift-4, or a media key: volume_up, volume_down, mute, play, next, previous,\nbrightness_up, brightness_down. In Lua: wm.press(\"play\").",
            example: "wm key press play"),
    ]),
    CommandSection(title: "Inspect", specs: [
        CommandSpec(
            "list", "[what]", "[--focused] [--json]", "List windows, workspaces, monitors, keyboards or binds.",
            details: "With no argument it lists the workspaces and their windows. `what` picks one kind of thing:\n  windows     every window that wm manages\n  workspaces  the workspaces, their layout and their windows\n  monitors    the monitors, with their frame and work area\n  keyboards   the keyboards, and whether the config enables each one\n  memory      the entries that `window remember` keeps\n  binds       every key bind, with its description\nUse --json when a script reads the answer.",
            example: "wm list windows --json"),
        CommandSpec(
            "query", "[what]", "[--focused] [--json]", "The same as `list`.",
            details: "`wm query keyboards` shows the keyboards: name, `vendor:product` id, transport, whether the config enables it\n(`keyboards` in `wm.config`) and whether CapsLock is the hyper key on it now. Use the name or the id in the config.",
            example: "wm query keyboards"),
        CommandSpec(
            "pick", "", "[--json]", "Click a window and print what wm knows about it.",
            details: "Waits for your next left click and swallows it, so the app under the pointer does not get it. Escape or a right click cancels,\nand so does waiting 30 seconds. It prints the id, app, bundle id, pid, title, role, workspace, state and frame, the `--window`\nselectors that find it and a `wm.rule` table. It works for windows that wm does not manage too. --json prints the same as one object.\nIt only works from the command line, not from a bind, `batch` or Lua.",
            example: "wm pick --json"),
        CommandSpec(
            "subscribe", "[--snapshot] [event ...]", "", "Print one JSON event per line until stopped.",
            details: "With event names, only those events. With --snapshot, the first line is the state of wm now (`event` is\n`snapshot`, `state` is `wm list --json`). The events: " + subscribableEvents.joined(separator: ", ") + ".",
            example: "wm subscribe --snapshot window_focus workspace_changed"),
        CommandSpec(
            "logs", "", "[--lines=n] [--follow] [--output=otel|json]", "Show the log of the daemon.",
            details: "Short forms: -n, -f, -o. The default output is text in the OpenTelemetry log data model: time, severity, message,\nattributes. -o json prints one JSON object per line (time, level, message, source). It shows the last 100 records;\n-n 0 shows all. --follow waits for new records. It reads the log file ($XDG_STATE_HOME/wm/wm.log, else\n~/.local/state/wm/wm.log), so it works when the daemon is not running.",
            example: "wm logs -f -o json"),
    ]),
    CommandSection(title: "Memory", specs: [
        CommandSpec(
            "memory list", "", "[--json]", "List the entries that `window remember` kept.",
            details: "One line for each entry: the app, the title (`-` for an entry of the whole app), the workspace, the monitor, the mode and the\nframe. `wm memory` alone does the same. The entries are in memory.json, next to state.json.",
            example: "wm memory list --json"),
        CommandSpec(
            "memory forget", "<app>", "[--title=<text>] [--all]", "Remove the entry of an app, with no window needed.",
            details: "`app` is the name or the bundle id of the app, as `wm memory list` shows it (the case does not matter). Without options it removes the\nentry of the whole app. --title removes the entry that has this exact title, and --all every entry of the app. A window that is\nopen is not moved; the next window of the app opens as if nothing was remembered.",
            example: "wm memory forget com.superlogical.rex"),
        CommandSpec(
            "memory clear", "", "", "Remove every entry.",
            details: "It forgets all the entries that `window remember` kept, for every app. It does not touch the places that floating windows keep\nin float-memory.json.",
            example: "wm memory clear"),
    ]),
    CommandSection(title: "Sessions", specs: [
        CommandSpec(
            "session save", "<name>", "", "Save the open windows and their layouts under a name.",
            details: "Keeps the app and title of every window, its workspace, layout, floating place, marks and sticky state, and which workspace\neach monitor shows. Saving a name again replaces it. Minimized, hidden, native fullscreen and swallowed windows are left out.\nThe name takes letters, digits, `.`, `_` and `-`. The files are in sessions/, next to state.json.",
            example: "wm session save dev"),
        CommandSpec(
            "session open", "<name>", "[--no-launch]", "Put the windows back as the session saved them.",
            details: "Open windows take their saved places, by app and title. wm starts the apps that have no window (--no-launch does not) and\nplaces their windows as they open, for 60 seconds. An app that already has a window is not asked for more. Windows that are\nnot in the session stay where they are.",
            example: "wm session open dev"),
        CommandSpec(
            "session list", "", "[--json]", "List the saved sessions.",
            details: "`wm session` alone does the same.", example: "wm session list --json"),
        CommandSpec("session delete", "<name>", "", "Delete a saved session.", example: "wm session delete dev"),
    ]),
    CommandSection(title: "Pause", specs: [
        CommandSpec(
            "pause", "[toggle]", "", "Stop tiling and bring the hidden windows back.",
            details: "wm leaves the windows where they are, puts the windows of the other workspaces back on screen, and ignores the commands that change windows, layouts and workspaces until `wm resume`. The layouts stay in memory: `wm resume` puts every window back where it was. The menu bar icon says \"paused\", and the menu has Pause Tiling and Resume Tiling. `toggle` pauses, or resumes when wm is paused. With `pause_on_builtin_display` wm pauses by itself while only the laptop screen is connected; a pause with this command lasts until `wm resume`, whatever the displays do.",
            example: "wm pause toggle"),
        CommandSpec(
            "resume", "", "", "Start tiling again after `wm pause`.",
            details: "It also ends the pause of `pause_on_builtin_display`, until an external display has come and gone.",
            example: "wm resume"),
    ]),
    CommandSection(title: "Settings", specs: [
        CommandSpec(
            "settings", "[page]", "", "Open the Settings window.",
            details: "The window changes the settings of wm.config, the window rules, the workspaces, the shortcuts and the text expansions, and saves each change at once; the Settings… item of the wm menu opens it too. A setting that init.lua sets has a lock: init.lua wins. The page is general, layout, appearance, animations, mouse, rules, workspaces, shortcuts, expand, setup or doctor. It needs the daemon.",
            example: "wm settings rules"),
        CommandSpec(
            "config show", "", "[--json]", "Show the settings that init.lua and settings.toml set.",
            details: "One line for each setting, with the file that sets it. init.lua wins over settings.toml, so a setting that both set shows init.lua. A setting that none of them sets is at its default and is not listed. It works without the daemon.",
            example: "wm config show"),
        CommandSpec(
            "config get", "<key>", "[--json]", "Show one setting and the file that sets it.",
            details: "The key is a path like gaps.inner. A key that is a table (gaps) shows every setting under it. It exits with 1 when nothing sets the key: wm uses the default then.",
            example: "wm config get gaps.inner"),
        CommandSpec(
            "config set", "<key> <value>", "", "Save a setting in settings.toml.",
            details: "The value is checked like in init.lua, and the file is not changed when it is wrong. A value is true or false, a number, a list of numbers (0.3,0.5) or of strings ([\"a\", \"b\"]), or text. The comments of the file stay. wm loads the file again at once. When init.lua sets the same key, it wins: the command says so. It works without the daemon. `wm set` changes a value until the next reload only.",
            example: "wm config set gaps.inner 12"),
        CommandSpec(
            "config reset", "<key>", "", "Remove a setting from settings.toml.",
            details: "The key goes back to what init.lua or the default says. A key that is a table (gaps) removes every setting under it.",
            example: "wm config reset gaps"),
        CommandSpec("config path", "", "", "Print the path of settings.toml.", example: "wm config path"),
        CommandSpec(
            "rules list", "", "[--json]", "List the rules of settings.toml.",
            details: "The number in front of a rule is the one that `wm rules remove` takes. The rules of init.lua are not listed: wm.rule there is yours to edit.",
            example: "wm rules list"),
        CommandSpec(
            "rules add", "", "[--app <app>] [--title <re>] [--workspace <w>] [--float] [--tile]", "Save a window rule in settings.toml.",
            details: "A rule needs a match (--app, --title, --role, --subrole or --identifier) and an action (--workspace, --float, --tile, --layout, --monitor, --center, --maximize, --focus, --no-focus, --width or --size). It is the same as a wm.rule. A rule with the same match changes in place. The rules of init.lua are checked first, then these, then the default floating rules.",
            example: "wm rules add --app Slack --workspace 3"),
        CommandSpec(
            "rules remove", "[number]", "[--app <app>]", "Remove rules from settings.toml.",
            details: "Give the number that `wm rules list` shows, or --app to remove every rule of the file for that app.",
            example: "wm rules remove 2"),
    ]),
    CommandSection(title: "Daemon", specs: [
        CommandSpec("daemon start", "", "", "Start wm in the background.", details: "When an older build already runs, it says so and points to `wm daemon reload`."),
        CommandSpec(
            "daemon stop", "", "", "Stop wm. Hidden windows come back on screen.",
            details: "It returns when wm has quit, so `wm daemon stop && wm daemon start` restarts it. It fails when wm does not quit within 10 seconds."),
        CommandSpec(
            "daemon status", "", "[--json]", "Show whether wm runs and its state (exit 1 if not).",
            details: "The exit code tells a script whether wm runs: 0 when it does, 1 when it does not.",
            example: "wm daemon status || wm daemon start"),
        CommandSpec(
            "daemon reload", "", "", "Load the config; when another build is installed, run it.",
            details: "Reads init.lua again. A value that `wm set` changed goes back to what the config says. When the running wm is an older build than this `wm`, it restarts wm from the new one instead: the Accessibility and Screen Recording permissions stay. A wm of a version after 1.2.5 that Homebrew upgraded does that by itself (it sees that its files were replaced); this command is for the others. The upgrade from wm 1.2.5 or older stops the old wm, and `wm daemon start` starts the new one. When this `wm` is older than the running wm (an old copy earlier in PATH),\nit refuses: that would go back to the old version.",
            example: "wm daemon reload"),
        CommandSpec(
            "doctor", "", "[--json]", "Check the config, the daemon and the permissions.",
            details: "The `gestures` line lists the trackpad swipes that are off because macOS uses them.\nOne line for each check: ok, warn, fail or skip, and a hint when it is not ok. It exits with 1 when a check\nfailed (a warning is not a failure). It works without the daemon: the checks that need it are skipped.",
            example: "wm doctor"),
        CommandSpec(
            "doctor show", "", "", "Open the Doctor page of the Settings window.",
            details: "The page shows the checks and has a button that repairs them, the same as `wm settings doctor`. It needs the\ndaemon: without it, run `wm doctor fix`.",
            example: "wm doctor show"),
        CommandSpec(
            "doctor fix", "", "[--dry-run] [--json] [--show]", "Repair the known problems that wm can repair by itself.",
            details: "It starts or restarts wm when it does not run, is another build or does not read the keys; loads the config again when the\nlogin item does not match; and ejects a disk image that holds a wm with another signature. When Accessibility is not\ngranted, it removes the old entry of wm (and of Screen Recording, when that is not granted either), starts wm, opens\nSystem Settings and, on a terminal, waits up to 60 seconds for you to turn the switch on. It does not edit your config,\nchange a setting of macOS or delete a file: it prints what is left for you. It exits with 1 when a check still fails.",
            example: "wm doctor fix --dry-run"),
        CommandSpec(
            "migrate espanso", "[folder]", "[--dry-run] [--force]", "Turn the config of Espanso into Lua.",
            details: "It writes the matches and the options of the YAML files to expand.lua, next to init.lua, and adds a line to init.lua that\nloads it. Without a folder it reads the one that Espanso uses. The matches of a file outside that folder go in a Lua file next to\nit, because it is often private. The YAML files stay as they are. When the new config does not load, nothing is changed. Quit\nEspanso after it, or each trigger expands twice.",
            example: "wm migrate espanso --dry-run"),
        CommandSpec(
            "config check", "[path]", "", "Load the config without applying it.",
            details: "Runs the config file (default: the config path, see ENVIRONMENT) in a new Lua state. Nothing is applied and nothing\nstarts: wm.exec and wm.dispatch do nothing, and wm.query finds nothing. os.execute, io.popen, file writes, native\nmodules and compiled Lua are off too, so a config from someone else is safe to check. A script that needs a query result at load time\nfails here. It prints the error with the file and the line, and exits with 1. It works without the daemon.",
            example: "wm config check ~/dotfiles/wm/init.lua"),
        CommandSpec(
            "lsp", "", "[--write] [--force]", "Set up autocomplete for the config in your editor.",
            details: "Prints the folder of the type stubs and the .luarc.json that lua-language-server needs, and the .taplo.toml that\ngives shortcuts.toml completion in Taplo. --write saves them next to the config file; --force replaces the files that are\nalready there. It works without the daemon.",
            example: "wm lsp --write"),
        CommandSpec(
            "init", "[template]", "[--mod=<alt|cmd|ctrl|hyper>] [--lua] [--force]", "Write a starter config for the keys of a system.",
            details: "The template is omarchy, osx, windows, i3, hyprland or niri, and follows the keys of that system. Omarchy is the default, when you give no name. The mod key is the main modifier of the binds (the Super key of Linux): without --mod, wm asks for it on a terminal, and uses the default of the template (cmd for omarchy, ctrl for osx, alt for the others) in a script. The omarchy template takes alt, cmd or ctrl, not hyper. The binds go to shortcuts.toml, next to the config path (see ENVIRONMENT), and init.lua keeps the settings, the modes and the line `wm.shortcuts()`. With --lua everything is in init.lua, as Lua. When a file exists, wm prints the template and leaves the files as they are; --force replaces them. It works without the daemon.",
            example: "wm init niri --mod=alt"),
        CommandSpec(
            "completion", "<zsh|bash>", "", "Print the shell completion script.",
            details: "It completes the commands, their arguments and options, and (when the daemon runs) window ids, workspaces and modes.\nLoad it when the shell starts. The script itself works without the daemon.",
            example: "eval \"$(wm completion zsh)\""),
        CommandSpec(
            "skills", "", "", "Print a skill that teaches an AI agent to use wm.",
            details: "Prints a SKILL.md: the rules for an agent, how to choose a window, and every command with its usage. The command list is built from\nthe same table as `wm help`, so it is always the list of this version. Save it where your agent reads skills. It works without the daemon.",
            example: "wm skills > ~/.claude/skills/wm/SKILL.md"),
        CommandSpec(
            "version", "", "", "Print the version and the commit it was built from.",
            details: "A release prints `wm 1.2.2 (commit 3b1c9ad04f2e)`: the commit is the one that the tag `v1.2.2` points to, so `git rev-parse v1.2.2`\nstarts with it. `-dirty` after the hash marks a build with changes that were not committed. A build outside a git checkout prints only the version.\n`wm daemon status` shows the commit of the running daemon, which is older than this `wm` until `wm daemon reload`.",
            example: "wm version"),
    ]),
]

public let commandSpecs: [CommandSpec] = commandSections.flatMap(\.specs)

public let commandNames: Set<String> = Set(commandSpecs.compactMap(\.words.first))

public func usageLines(for prefix: String) -> [String] {
    let wanted = prefix.split(separator: " ").map(String.init)
    return commandSpecs.filter { Array($0.words.prefix(wanted.count)) == wanted }.map(\.usage)
}

private let globalOptions: [CommandOption] = [
    CommandOption("--window <w>", "Act on that window, not the focused one.\nA window is an id, focused, app:<name>, title:<re>, mark:<name> or pid:<n>."),
    CommandOption("--json", "Machine-readable output (list, query, pick, daemon status)."),
    CommandOption("-v, --verbose", "Print the state after the command."),
    CommandOption("-h, --help", "Show the help of a command."),
]

private let usageRows: [(String, String)] = [
    ("wm <command> [args]", "Run a command on the focused window."),
    ("wm --window <w> <command>", "Run it on another window."),
    ("wm help [command]", "The list below, or the details and examples of one command."),
    ("open \"wm://<command>/<args>\"", "The same commands as a URL, from any app or page."),
]

private let exampleRows: [(String, String)] = [
    ("wm focus left --wrap", "Move the focus; go around at the edge."),
    ("wm window send workspace 3 --stay", "Send the window away and keep the view."),
    ("wm --window app:Safari window close", "Close a window that is not focused."),
    ("wm list windows --json", "The windows as JSON, for a script."),
]

private let urlRows: [(String, String)] = [
    ("wm://<command>/<arg>...", "open \"wm://workspace/2\""),
    ("wm://<command>?args=<args>", "open \"wm://window/send/workspace/3?args=--stay\""),
]

private let exitCodeRows: [(String, String)] = [
    ("0", "Done."),
    ("1", "The command could not run now: the daemon is off, no such window, nothing to act on."),
    ("2", "Wrong use: an unknown command or option, a missing argument."),
]

private let environmentRows: [(String, String)] = [
    ("WM_CONFIG", "The config file (default ~/.config/wm/init.lua)."),
    ("XDG_CONFIG_HOME", "The folder that holds wm/init.lua."),
    ("XDG_STATE_HOME", "The folder of the log and of the saved state."),
    ("NO_COLOR", "No colors in the help and in errors. CLICOLOR_FORCE=1 forces them."),
    ("WM_LOG_LEVEL", "Lowest log level: debug (default), info, warn, error. Set to debug: titles too."),
    ("WM_DEBUG", "Set for the daemon: `daemon status` shows the timings of the last animation."),
]

public func renderHelp(topic: String? = nil, style: HelpStyle = .plain) -> String? {
    guard let topic, !topic.isEmpty else { return overviewHelp(style: style) }
    let wanted = topic.split(separator: " ").map(String.init)
    let matches = commandSpecs.filter { Array($0.words.prefix(wanted.count)) == wanted }
    guard !matches.isEmpty else { return nil }
    var lines: [String] = []
    if let exact = matches.first(where: { $0.words == wanted }) {
        lines += commandPage(exact, style: style)
        let related = matches.filter { $0 != exact }
        if !related.isEmpty {
            lines += ["", style.heading("Related")]
            for spec in related { lines += ["  " + styledUsage(spec, style), "      " + spec.summary] }
        }
    } else {
        lines.append(style.heading(topic))
        for spec in matches { lines += ["  " + styledUsage(spec, style), "      " + spec.summary] }
        lines += ["", style.dim("Run `wm help <command>` for the details and examples of one command.")]
    }
    if matches.contains(where: { $0.args.contains("<dir>") || $0.args.contains("[dir]") }) {
        lines += ["", style.dim("<dir> is left, right, up or down.")]
    }
    return lines.joined(separator: "\n") + "\n"
}

private func styledUsage(_ spec: CommandSpec, _ style: HelpStyle) -> String {
    ["wm", style.command(spec.path), style.argument(spec.args), style.option(spec.flags)].filter { !$0.isEmpty }.joined(separator: " ")
}

private func commandPage(_ spec: CommandSpec, style: HelpStyle) -> [String] {
    var lines = [styledUsage(spec, style), "", "  " + spec.summary]
    if let details = spec.details { lines += [""] + reflow(details, width: 98).map { "  " + $0 } }
    if let options = commandOptions[spec.path], !options.isEmpty {
        lines += ["", style.heading("Options")] + optionLines(options, style: style)
    }
    if let example = spec.example { lines += ["", style.heading("Example"), "  " + style.example(example)] }
    return lines
}

func reflow(_ text: String, width: Int) -> [String] {
    var lines: [String] = []
    var paragraph: [Substring] = []
    func flush() {
        var line = ""
        for word in paragraph.flatMap({ $0.split(separator: " ") }) {
            if !line.isEmpty, line.count + 1 + word.count > width {
                lines.append(line)
                line = ""
            }
            line += (line.isEmpty ? "" : " ") + word
        }
        if !line.isEmpty { lines.append(line) }
        paragraph = []
    }
    for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
        if line.hasPrefix(" ") {
            flush()
            lines.append(String(line))
        } else if line.isEmpty {
            flush()
            lines.append("")
        } else {
            paragraph.append(line)
        }
    }
    flush()
    return lines
}

private func optionLines(_ options: [CommandOption], style: HelpStyle) -> [String] {
    let width = options.map(\.flag.count).max() ?? 0
    return options.flatMap { option -> [String] in
        let text = option.text.split(separator: "\n").map(String.init)
        let first = "  " + style.option(option.flag) + String(repeating: " ", count: width - option.flag.count) + "  " + (text.first ?? "")
        return [first] + text.dropFirst().map { "  " + String(repeating: " ", count: width) + "  " + style.dim($0) }
    }
}

private func rows(_ pairs: [(String, String)], paint: (String) -> String) -> [String] {
    let width = pairs.map(\.0.count).max() ?? 0
    return pairs.map { "  " + paint($0.0) + String(repeating: " ", count: width - $0.0.count) + "  " + $0.1 }
}

private func overviewHelp(style: HelpStyle) -> String {
    let width = commandSpecs.map(\.signature.count).max() ?? 0
    var lines = [style.command("wm") + "  a tiling window manager for macOS", ""]
    lines.append(style.heading("USAGE"))
    lines += rows(usageRows, paint: style.command)
    lines += ["", style.heading("EXAMPLES")]
    lines += rows(exampleRows, paint: style.example)
    for section in commandSections {
        lines += ["", style.heading(section.title.uppercased())]
        for spec in section.specs {
            let args = spec.args.isEmpty ? "" : " " + style.argument(spec.args)
            let padding = String(repeating: " ", count: width - spec.signature.count)
            lines.append("  " + style.command(spec.path) + args + padding + "  " + spec.summary)
        }
    }
    lines += ["", style.heading("GLOBAL OPTIONS")] + optionLines(globalOptions, style: style)
    lines += ["", style.heading("URL SCHEME")] + rows(urlRows, paint: style.command)
    lines.append("  " + style.dim("URLs only move the view, the focus and the layout; `url.allow` lists more commands."))
    lines += ["", style.heading("EXIT CODES")] + rows(exitCodeRows, paint: style.command)
    lines += ["", style.heading("ENVIRONMENT")] + rows(environmentRows, paint: style.command)
    lines += ["", style.dim("Run `wm help <command>` for details and examples, for example `wm help window`."), style.dim("<dir> is left, right, up or down.")]
    return lines.joined(separator: "\n") + "\n"
}

public func unknownCommandHint(_ word: String) -> String? {
    if let renamed = renamedCommands[word] { return "'\(word)' is now `wm \(renamed)`" }
    let limit = word.count <= 4 ? 1 : 2
    let near = commandNames.map { ($0, editDistance(word, $0)) }.filter { $0.1 <= limit }.min { $0.1 < $1.1 }
    return near.map { "did you mean `wm \($0.0)`?" }
}

public let renamedCommands: [String: String] = [
    "focus-back": "focus back",
    "focus-window": "focus window <id>",
    "focus-monitor": "focus monitor <monitor>",
    "movetomonitor": "window send monitor <monitor>",
    "movetoworkspace": "window send workspace <name>",
    "togglespecialworkspace": "workspace special [name]",
    "togglefloating": "window float",
    "fullscreen": "window fullscreen",
    "close": "window close",
    "balance": "layout balance",
    "balance-sizes": "layout balance",
    "togglesplit": "layout split toggle",
    "swapsplit": "layout split swap",
    "column-width": "layout column width <fraction|cycle>",
    "match-width": "layout column match",
    "center": "layout column center",
    "equalize-stack": "layout stack equalize",
    "stack": "layout stack join",
    "unstack": "layout stack leave",
    "toggletabs": "layout stack tabs",
    "send-to-horizontal": "window send strip horizontal",
    "send-to-vertical": "window send strip vertical",
    "tile": "layout tile [pattern|chain]",
    "rotate-clockwise": "layout rotate cw",
    "rotate-counterclockwise": "layout rotate ccw",
    "rotate-layout": "layout flip",
    "move-mouse": "pointer <window|monitor>",
    "status": "daemon status",
    "start": "daemon start",
    "stop": "daemon stop",
    "reload": "daemon reload",
    "quit": "daemon stop",
    "ping": "daemon status",
]

func editDistance(_ a: String, _ b: String) -> Int {
    let a = Array(a), b = Array(b)
    var previous = Array(0...b.count)
    for (i, x) in a.enumerated() {
        var row = [i + 1]
        for (j, y) in b.enumerated() {
            row.append(min(previous[j + 1] + 1, row[j] + 1, previous[j] + (x == y ? 0 : 1)))
        }
        previous = row
    }
    return previous[b.count]
}
