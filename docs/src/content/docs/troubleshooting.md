---
title: "Troubleshooting and limits"
description: "Fixes for common problems, and what wm cannot do."
group: Guides
order: 1
---
## Troubleshooting

Run `wm doctor` first. It checks the config, `shortcuts.toml`, the daemon and the permissions, and says what to do for each check that is not ok. `wm config check` loads the config alone and shows the line of an error.

### Without a terminal

Choose **Settings…** in the wm menu bar menu, then **Doctor** (or run `wm doctor show`, which you can bind to a key). The page shows the same checks, with their hints. **Fix Problems** runs `wm doctor fix`; the page lists what it will do before you press it. When a fix restarts wm, the page opens again. **Copy Report** copies the checks for a bug report. When wm resets a permission, it opens System Settings and not the page. The output of the last fix is in `~/.local/state/wm/doctor.log`.

The menu needs the wm icon: when macOS hides it, switch on `wm` in System Settings > Menu Bar, or open the page with `wm doctor show`.

### wm doctor fix

`wm doctor fix` runs the repairs below, one at a time, and looks again after each. `--dry-run` only lists them.

| Problem | What it does |
| --- | --- |
| wm does not run | Starts it |
| The running wm is another build (after an upgrade) or does not answer | Restarts it from this build |
| Accessibility is not granted | Quits wm, removes its old Accessibility entry (`tccutil reset`; Screen Recording too, when that is not granted), starts it, opens System Settings and waits up to 60 seconds on a terminal. You turn the switch on: no program can do that for you |
| Accessibility is granted and no key bind works | Restarts wm |
| The login item does not match `start_at_login` | Loads the config again |
| A mounted disk image holds a wm with another signature | Ejects the disk image |

It does not edit your config, change a setting of macOS, quit another app or delete a file. A config error, secure input, the menu bar switch, the desktop settings, another window manager and a copy of wm.app on the disk stay in the report, each with its hint. A permission that is granted is never reset.

### Common problems

- **Nothing happens when I press a key.** Check that wm has Accessibility permission and that `wm daemon status` says it runs. Without a config, wm has no key binds (`wm init`).
- **The Setup page asks for no permission.** macOS shows its prompt once for each app signature. When the permission is still missing a moment after you press Grant, wm opens the matching pane of System Settings > Privacy & Security and shows a small panel with the wm icon. Drag the icon into the list and switch `wm` on. The panel closes when the permission is granted. `wm doctor` shows what is still missing.
- **I rebuilt and macOS asks for permissions again.** The build was signed ad hoc. See [Signing](/docs/getting-started#signing). The Homebrew release is signed with the project's Developer ID and keeps the permissions through `brew upgrade wm`; if it asked once at the update from 0.5.1 or older, that is the change from the older signature: run `wm daemon stop`, `tccutil reset Accessibility local.wm`, `wm daemon start` and grant again. If it asks at every update, you have another copy of wm.app (for example `/Applications/wm.app`) with another signature: stop wm, remove that copy, run `tccutil reset Accessibility local.wm` and start wm.
- **The keyboard and the mouse stopped responding after a permission change.** macOS blocks all input when an app that listens for keys loses the Accessibility permission (`tccutil reset`, or `wm` switched off or removed in System Settings). wm now watches the permission: it lets go of the keys, and gives macOS back Cmd+Tab and CapsLock, as soon as the permission is gone, and listens again when you grant it, with no restart. An older wm does not: end it from another machine with `ssh <your-mac> pkill wmd`, or hold the power button to turn the Mac off. Then upgrade, and run `wm daemon stop` before you change the permission.
- **The menu bar icon is missing.** Switch on `wm` in System Settings > Menu Bar. `wm daemon status` says `menu bar: hidden by macOS` when the icon is not on screen.
- **The switcher shows icons and not pictures, or `wm select` finds no text in a terminal.** Grant Screen Recording.
- **The `blur` of the bar does not show.** Give the bar a see-through `background`, such as `"#1e1e2e80"`: an opaque color hides the [blur](/docs/bar#blur).
- **The config says `'blur' is for a bar without 'material'`.** [Glass](/docs/bar#glass) has its own blur, at a level that cannot change. Remove `material` to choose the level with `blur`, or remove `blur` to keep the glass.
- **The tray shows app icons instead of the menu bar icons, or some icons are missing.** Grant Screen Recording and restart wm. macOS also hides icons to make room for the menus of the front app: `wm doctor` names them. See [Tray](/docs/bar#tray).
- **My windows are gone from the screen, but App Exposé still shows them.** wm hides the windows of a workspace that no monitor shows by moving them to a corner. Run `wm window center-all`: every window comes to the workspace of the focused monitor, floating and centered, and `wm workspace float-all off` tiles them again. It needs no focused window, so bind it or run it from a terminal. If the windows are on a workspace that you can still switch to, `wm workspace <name>` shows them. A display that arrives as another leaves (a dock, a KVM, a wake) takes over the workspace of the one that went, so after such a change the windows should stay on screen; if they do not, run `wm logs` and report it.
- **A window floats or stays out of the layout.** Dialogs and palettes float by design. Use `wm window float` to toggle one, or add a rule.
- **A shortcut from the Settings window does nothing.** `wm doctor` says why in its `shortcuts` line: `init.lua` does not call `wm.shortcuts()`, `init.lua` binds the same keys later (it wins), or `shortcuts.toml` has an error.
- **The triggers of a YAML file do nothing.** The file must be in `~/.config/wm/match/` (wm does not read `~/.config/espanso`), and the daemon must be 1.7.0 or newer: `wm daemon status`. `wm config check` says how many text expansions the config has. A trigger that is also in Lua opens a list. See [YAML files](/docs/expand#yaml-files).
- **`wm doctor` says that this wm is older than the daemon.** An old copy of `wm` comes first in PATH, for example a link to an old `/Applications/wm.app` next to a newer Homebrew install. `which -a wm` lists every copy. Use the newer one, or remove the old copy. `wm daemon reload` refuses to run from the older copy, because it would replace the daemon with the old version.
- **After `brew upgrade` the keys and the clicks of the whole Mac stopped (the pointer still moves).** This is wm 1.2.5 or older: its event taps stayed on while the upgrade replaced its files. The upgrade that brings the fix stops that wm before it replaces any file, so you do not have to do anything before it; run `wm daemon start` after it. The wm of the versions after that notices the new build, removes the taps and restarts itself, and a watchdog switches the taps off when wm does not answer for two seconds. To get out of a freeze that is happening now, log in from another machine (`ssh`) and run `pkill -x wmd`; the pointer works, so System Settings also opens, and removing wm from Accessibility there frees the keys. `~/.local/state/wm/wm.log` has the lines `the files of this daemon were replaced` and `the event taps went off` when wm acted.
- **A command such as `wm workspaces balance` says the daemon does not know it.** The daemon started before you upgraded wm and still runs the old version (`wm doctor` shows both versions). Run `wm daemon reload`: it restarts wm from the new build and keeps the permissions.
- **A remap works here but not on the Mac I control (Universal Control, a software KVM).** The other Mac gets the keys that the keyboard sends, not the ones wm types, or gets them before wm can change them. Do this:
  1. Run wm with `WM_LOG_LEVEL=debug`, put the cursor on the other Mac, press the chord (`hyper-l`) and read `wm logs`. wm logs only the keys that a bind or a remap used. No line means the tool takes the keys before wm sees them: no setting of wm can change what the other Mac gets, and only a virtual keyboard driver (what Karabiner-Elements installs) can.
  2. A line means wm sees the key. Set `binds = { event_level = "hid" }`, run `wm daemon reload` and try again. wm then listens before the session tap and types its keys as if a keyboard sent them. `wm doctor` warns when macOS refuses that tap.
  The hyper key is CapsLock turned into F18 by the keyboard mapping, so a remote Mac that gets keys before wm sees F18 and `L`, not a remapped Left.
- **Binds stop working while I type a password, and a lock shows in the menu bar.** macOS Secure Event Input is on: while a password field has focus, or an app has *Secure Keyboard Entry* on (Terminal, iTerm2), macOS hides the keys from wm. wm cannot work around it, so leave the password field. If the lock stays on after that, an app still holds it: the menu and `wm doctor` name it, so turn off *Secure Keyboard Entry* there or quit it. When the lock goes away, wm resets its key state and the binds work.
- **The desktop slide still plays when I switch workspaces (`workspaces = "native"`).** macOS draws that slide, not wm. With `animations.enabled = false` (or `animations.workspaces.enabled = false`) wm sends the Dock a swipe that jumps to the end, which makes the slide short or gone on some macOS versions. If it stays, try another velocity (`WM_SPACE_INSTANT_VELOCITY=5000 wmd`, or 60000), turn on *Reduce motion* in System Settings > Accessibility > Display (a short fade), or use `workspaces = "emulated"`, where wm moves the windows itself and no slide plays.
- **Animations stutter.** Set `animations = { windows = { native = true } }`, so each app draws its own moves (see [Native moves](/docs/config#native-moves)). To measure the frame-by-frame animations, start wm with `WM_DEBUG=1`: run `wm daemon stop`, then `open --env WM_DEBUG=1 -a wm`, move some windows and run `wm daemon status`. Its `animation` row shows the last animation: `ticks` and `slow` (frames that came late), `work` (the time of wm's own work per frame) and `relayouts`, `replaced` (frames that an app was too slow to take), and the time that each app took for a frame. A large `work` is wm; a large time for one app is that app: Chromium and Electron apps take a few milliseconds to resize a window. For a slow app, `animations = { windows = { pictures = true } }` slides pictures of the windows and asks the app for one frame only (see [Smooth moves with pictures](/docs/config#smooth-moves-with-pictures); the windows then show as still pictures, stretched while their size changes), and a higher `animations.rate` makes the moves shorter. `animations = { windows = { enabled = false } }` turns off the window animations.
- **A tiled window stops short of the edge (a gap at the bottom of the screen).** macOS or the app changed the window after wm placed it, for example after a display change or a wake from sleep. wm puts it back on the next refresh (a focus change, a window that opens or closes, a display change, a wake). An app that refuses the size (a minimum size, a terminal that rounds to whole lines) keeps its own size after two tries. `WM_LOG_LEVEL=debug` shows each resend in `wm logs`.
- **My config has an error.** The old config stays active. The message is in the menu bar, in the output of `wm daemon reload` and in `wm logs`.
- **`workspace N` says the workspace has no desktop (`workspaces = "native"`).** wm makes the desktop on macOS 27 and later, so either this macOS is older (add desktops in Mission Control), macOS refused (the limit is 16 desktops for each display), or the name is not a number and has no `space` in its `wm.workspace` rule. `wm doctor` lists the workspaces without a desktop.
- **Workspace 2 is not desktop 2 any more (`workspaces = "native"`).** macOS reordered the desktops. Turn off *Automatically rearrange Spaces based on most recent use* in System Settings > Desktop & Dock > Mission Control.
- **The cursor jumps to the other display for a moment when I switch workspaces (`workspaces = "native"`).** The Dock swipes the display under the cursor, so wm puts the cursor on the target display while it posts the swipe, and back.
- **`wm daemon start` fails with `error -600`, or says to grant Accessibility although it is granted.** wm 1.0.0 and older reported `wm daemon stop` and went on while wm was still quitting, so a `start` or a `reload` right after it could fail, and wm stayed stopped. The permissions are not lost: run `wm daemon start` again.
- **wm and another window manager fight.** Quit the other one. Quitting wm puts every hidden window back on screen.

## Limits

- By default animations move real windows through the Accessibility API, one call per frame, so slow apps (Electron) can stutter; with `animations.windows.native` the apps draw the moves. wm cannot blur, fade or shadow other apps' windows.
- `focus urgent` reads the Dock badge, so it works per app, only for apps that show a badge (Mail, Slack, Messages), and up to 2 seconds late. A Dock bounce without a badge cannot be seen. `urgent = { enabled = false }` stops the reading.
- A window with a minimum size larger than its tile overlaps its neighbours.
- Gestures with `mods` see a modifier and a scroll direction, not the finger count. Gestures with `fingers` use the private MultitouchSupport framework; if it cannot be loaded they stay off, and the log says so. A swipe that macOS uses does nothing in wm: turn the macOS gesture off in System Settings > Trackpad > More Gestures to use it (see [Swipes that macOS uses](/docs/config#swipes-that-macos-uses)).
- When a display goes away, its workspace keeps its windows hidden until the display comes back. Until then `wm workspace N` shows it on another monitor.
