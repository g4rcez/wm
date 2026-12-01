---
title: "Sidebar and window groups"
description: "A sidebar with the workspaces and their windows, sorted into named groups."
group: Features
order: 2
---

The sidebar sits at one edge of a screen. It is a source list, like the sidebar of Finder, in two sections: **Workspaces**, and the **Windows** of the focused workspace, sorted into **groups**. Each workspace has its own groups. The selected row is the focused window (the workspace in front when it has none), and the icon of that workspace is filled.

```sh
wm sidebar          # open or close; also: wm sidebar open, wm sidebar close
```

```lua
wm.bind("alt-s", "sidebar")
wm.config { sidebar = { open = true, side = "left", width = 240 } }
```

| Key | Effect | Default |
|---|---|---|
| `sidebar.open` | open when wm starts; a reload does not open or close it | `false` |
| `sidebar.side` | `"left"` or `"right"` | `"left"` |
| `sidebar.width` | width in points, 120 to 600; never more than half the screen | `240` |

The tiled windows make room for the sidebar, as they do for a [bar](/docs/bar) that reserves room. It is drawn by macOS: Liquid Glass on macOS 26 (the sidebar material before it), the system fonts and accent color, SF Symbols, and the "Sidebar icon size" of System Settings. Of the [overlay appearance](/docs/config) it takes `theme` (light or dark) and `background` (a tint). It stays on the display that had the focus when it opened (on the main display while that one is not connected), and shows the workspace of the focused monitor.

## Mouse

| Action | Effect |
|---|---|
| click a window | focus it |
| click a workspace | show it |
| click a group | focus the window of the group that you used last |
| click the arrow of a group or section | collapse or expand it |
| click **New Group** | make an empty group |
| right-click a group → **Delete Group** | delete it; its windows stay |

### Drag and drop

Drag a **row** of a window, or the **window itself** onto the sidebar: by its title bar, or with [`mouse.move_modifier`](/docs/features#mouse).

| Drop on | Effect |
|---|---|
| a window | join its group; two windows without one make a new group |
| a group | join the group |
| **New Group** or the empty room under the rows | start a new group with it |
| the **Windows** header | leave its group |
| a workspace | send it there; your view stays |

While you drag, the row that takes the drop is highlighted and the bottom of the sidebar says what a release does, such as *Add to “web”*. A row follows the pointer as its shadow; a dragged window shows as a row under the pointer while it is over the sidebar, and the layout stays as it was. A window that you release on the sidebar goes back to its tile, or to where it was when it floats, unless the drop sends it to another workspace. A window from another monitor moves to the workspace that the sidebar shows.

macOS does not tell wm what you drag, so a drag by the title bar counts only when it starts in the top strip of the window. When the macOS option "Drag windows to screen edges to tile" is on, keep the pointer off the very edge of the screen.

The panel does not take the keyboard. From the keyboard, use the commands.

## Commands

```sh
wm group new web                  # an empty group on the focused workspace
wm group add web                  # the focused window joins it (made when missing); --window picks another
wm group remove                   # the focused window leaves its group
wm group rename "Group 1" docs
wm group delete docs
wm group focus web                # also: wm group focus next, wm group focus prev
```

`new`, `rename`, `delete` and `focus` act on the focused workspace; `add` and `remove` on the workspace of the window. The names `next` and `prev` cannot be used.

## What groups do and do not do

- A group only sorts the list and gives you a way to focus its windows. It does not change the layout, and every window stays on screen.
- A window is in one group at most. A window that moves to another workspace leaves its group. A group stays when it is empty, until you delete it.
- Groups are saved with the state of wm: they come back after a restart of wm, after a reboot (for the windows that wm matches again) and with [`wm session open`](/docs/features#sessions).
- These are not the **float groups** of `wm window group` and `wm window ungroup`, which stack floating windows as tabs in one frame.
- The `group_changed` event (`workspace`) fires when the groups of a workspace change.
