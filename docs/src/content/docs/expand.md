---
title: "Text expansion"
description: "Type a trigger and wm puts text in its place: text, a Lua function, a command or a form. In Lua, or in the YAML files of Espanso."
group: Features
order: 3
---
Type `;mail`, and wm puts your address in its place, in any app. The matches are in the Lua config, in [YAML files](#yaml-files) in the format of Espanso, or in both.

```lua
wm.expand(";mail", "me@example.com")
wm.expand("teh", "the", { word = true, propagate_case = true })
wm.expand(";up", function() return wm.date("yyyy-MM-dd") end)
```

- A trigger works as soon as its last character is typed. The text is then deleted and the replacement goes in.
- Keys that you type while the replacement goes in come after it. For a slow command they wait up to 1 second.
- Backspace right after an expansion takes it back and gives you the trigger again.
- `$|$` in a replacement is where the cursor goes: `"[$|$](https://)"`.
- While a password field has the keyboard (Secure Input), wm sees no keys and expands nothing.
- wm keeps only the last characters you typed, in memory. It never writes what you type to the log.

## Lua functions

`replace` can be a function. It runs when the trigger matches, and what it returns goes in the app.

```lua
-- ;d[3] is the date in 3 days.
wm.expand {
  regex = ";d\\[(?P<days>-?\\d+)\\]",
  label = "Date in N days",
  replace = function(e)
    return wm.date("dd/MM/yyyy", os.time() + tonumber(e.vars.days) * 86400)
  end,
}

-- Without a result the trigger goes away and nothing is typed: a trigger can be a command.
wm.expand(";tile", function() wm.dispatch("layout set tiling") end)
```

- `e.trigger` is what was typed. `e.vars` has the named groups of the regex and the [variables](#variables); a form is a table: `e.vars.form.name`.
- Return text, or a table with one of `text`, `html`, `markdown` and `image_path`.
- A function has 2 seconds. When it fails, the trigger comes back and the error is in `wm logs`.

## YAML files

wm reads the match files of [Espanso](https://espanso.org/docs/matches/basics/) from the `match` folder next to `init.lua`. No line in `init.lua` is necessary.

```yaml
# ~/.config/wm/match/base.yml
global_vars:
  - name: today
    type: date
    params:
      format: "%d/%m/%Y"

matches:
  - trigger: ";mail"
    replace: "me@example.com"

  - triggers: [";sig", ";bye"]
    replace: |
      Regards,
      Ann, {{today}}

  - trigger: teh
    replace: the
    word: true
    propagate_case: true
```

- It takes every `.yml` and `.yaml` file in `match/` and its subfolders. A file whose name starts with `_` loads only when another file names it in `imports`. A path in `imports` is relative to the file that has it.
- A match has the same [keys](#match-keys) and [variables](#variables) as in Lua, except a function. `global_vars` work in every file.
- Packages of Espanso go in `match/packages/`. `%CONFIG%`, `%PACKAGES%` and `%HOME%` work in commands, scripts and picture paths; `%CONFIG%` is the folder of `init.lua`.
- wm loads the files again when you save them, also an imported file outside the config folder.
- `wm config check` and `wm doctor` say how many expansions the config has. When a file adds none, look at its place: wm does not read `~/.config/espanso`.
- An error stops the config load and names the file, and wm keeps the config that it had. `wm config check` finds it too.
- The options are those of [`wm.config`](#options): wm does not read the `config` folder of Espanso here.

## In the Settings window

The **Text Expansion** page of the [Settings window](/docs/config#the-settings-window) (`wm settings expand`) adds, changes and deletes matches without a file to edit. It lists the matches of `wm.expand` and of your other YAML files too, with a button that opens the file.

- It saves in `match/wm.yml`, in the format above, and writes that file again at each change: comments in it are not kept. Your other files are never changed.
- A match with keys that the form does not have shows **Open File** in place of the edit button.

## Move from Espanso

To keep your matches in YAML, copy the `match` folder of Espanso to `~/.config/wm/`. To have them in Lua, with the options of Espanso too, use the command below. Do only one of the two: a trigger that is in both opens a list.

`wm migrate espanso` turns the YAML files of [Espanso](https://espanso.org) into Lua, once. After that the config of wm is the one that counts.

```sh
wm migrate espanso --dry-run    # prints the Lua and changes nothing
wm migrate espanso              # writes it
espanso stop && espanso service unregister
```

- It writes `expand.lua` next to `init.lua` and adds a line to `init.lua` that loads it. The two files are yours to edit.
- It reads the folder that Espanso uses (`$ESPANSO_CONFIG_DIR`, `~/.config/espanso` or `~/Library/Application Support/espanso`), with packages, imports, global variables and options. `wm migrate espanso <folder>` reads another one. The YAML files stay as they are.
- A YAML file that is imported from outside that folder is often private, so its matches stay out of the config folder: `~/.shortcuts.yml` becomes `~/.shortcuts.lua`, and `expand.lua` loads it when it is there. Run `wm daemon reload` after a change in such a file.
- It says what is not the same: a match with a mistake, a toggle key, a list of matches for one app.
- When the new config does not load, every file goes back to what it was. A second run needs `--force`, which replaces `expand.lua`.
- Quit Espanso after it. While both run, each trigger expands twice; `wm expand` warns about that.

## Match keys

They work in the table of `wm.expand` and in its options: `wm.expand(trigger, replace, options)`.

| Key | Meaning |
|---|---|
| `trigger`, `triggers` | The text to type, or a list of them. |
| `regex` | A regular expression, in place of a trigger. It must match the end of what was typed (the last 50 characters). `(?P<name>...)` makes the variable `name`. |
| `replace` | The text, with [placeholders](#placeholders), or a [function](#lua-functions). |
| `prefix`, `body`, `description` | A [snippet of VS Code](#vs-code). `prefix` is a trigger or a list of them, and `description` is the `label`. |
| `html`, `markdown`, `image_path` | Rich text or a picture, in place of `replace`. They are pasted. |
| `form`, `form_fields` | A form whose text is the replacement: `"Dear [[name]],"`. |
| `vars` | The variables of the text, see below. |
| `word`, `left_word`, `right_word` | Only as a whole word, or only at its start or its end. The character that ends the word stays. |
| `propagate_case` | `Teh` gives `The` and `TEH` gives `THE`. |
| `uppercase_style` | What `TEH` gives: `uppercase`, `capitalize` or `capitalize_words`. |
| `force_mode` | `clipboard` pastes, `keys` types. Paste code: an app with smart quotes changes `"` in typed text. `force_clipboard = true` pastes too. |
| `label`, `search_terms` | The name in the list of `wm expand search`, and more words to find it. |

When several matches have the same trigger, wm shows a list to choose from.

## Placeholders

The text of a match takes the [dynamic placeholders of Raycast](https://manual.raycast.com/dynamic-placeholders) and the [variables of VS Code snippets](https://code.visualstudio.com/docs/editing/userdefinedsnippets), in Lua and in YAML.

```lua
wm.expand(";quote", "> {clipboard | trim}{cursor}")
wm.expand(";due", 'Due {date format="yyyy-MM-dd" offset="+7d"}')
wm.expand(";hi", 'Dear {argument name="who" default="team"},')
wm.expand { prefix = ";for", body = { "for (const ${2:item} of ${1:items}) {", "\t$0", "}" }, description = "For loop" }
```

```yaml
matches:
  - trigger: ";quote"
    replace: "> {clipboard | trim}{cursor}"
  - prefix: ";for"
    body:
      - "for (const ${2:item} of ${1:items}) {"
      - "\t$0"
      - "}"
    description: For loop
```

In YAML, put a text that starts with `{` in quotes.

### Raycast

| Placeholder | Value |
|---|---|
| `{clipboard}`, `{clipboard offset=1}` | The text that you copied last, or one before it. An offset needs `palette = { clipboard_history = true }`. |
| `{selection}` | The selected text, for `wm expand search` and `wm expand run`. When you type a trigger, it takes the place of the selection first. |
| `{cursor}` | Where the cursor goes, as `$|$`. |
| `{date}`, `{time}`, `{datetime}`, `{day}` | With `offset="+1d -2h"` (`m`, `h`, `d`, `M`, `y`), and `format="yyyy-MM-dd"` or `locale="fr-FR"`. |
| `{uuid}` | A new UUID. |
| `{snippet name="..."}` | The text of the match with this label or trigger. |
| `{argument}` | Asks for a text. `name`, `default` and `options="a, b"` work, and one name is asked once. |

`{clipboard | trim | uppercase}` changes the value: `uppercase`, `lowercase`, `trim`, `percent-encode`, `json-stringify` and `raw`. wm has no `{calculator}` and no `{browser-tab}`: they stay as text.

### VS Code

`replace`, `html` and `markdown` take the named variables (`$CLIPBOARD`, `${CLIPBOARD:default}`, `${TM_FILENAME/(.*)\..+$/$1/}`) and `${1:name}` or `${1|a,b|}`. A bare `$1`, `$0` or `$HOME` is text there, so a price or a shell command stays as it is.

`body` takes the whole syntax of VS Code and nothing of Raycast, so you can copy a snippet into it. It is a text or a list of lines.

- wm cannot move Tab through the text of another app. It asks for `$1`, `${2:name}` and `${3|a,b|}` in one form first, in the order of the numbers, and `$0` is where the cursor goes. A placeholder inside another one is part of its text.
- `TM_SELECTED_TEXT`, `CLIPBOARD`, `UUID`, `RANDOM`, `RANDOM_HEX` and all the `CURRENT_...` variables work. `TM_FILENAME`, `TM_FILENAME_BASE`, `TM_DIRECTORY` and `TM_FILEPATH` need an app that tells macOS the file of its window.
- The line, the workspace and the comment marks of an editor (`TM_LINE_NUMBER`, `WORKSPACE_NAME`, `LINE_COMMENT`) have no value: `body` puts their default or nothing.
- A name that is not a variable gives the name itself in `body`, as in VS Code.

### The text itself

- `\{clipboard}` and `\$CLIPBOARD` are the texts `{clipboard}` and `$CLIPBOARD`. In `body`, use `\$`. In a Lua string with quotes, write the backslash twice.
- A name or an option that wm does not know leaves the whole placeholder as text.
- What a placeholder puts in is not read again: a copied `{date}` stays `{date}`.
- Placeholders do not work in the `params` of a variable or in what a Lua function returns. Use [variables](#variables) there.

## Variables

A variable gets its value when the trigger matches. `{{name}}` puts it in the text, and in the parameters of the variables after it.

```lua
wm.expand {
  trigger = ";url",
  replace = "{{clean}}",
  vars = {
    { name = "clipboard", type = "clipboard" },
    { name = "clean", type = "shell", params = { cmd = 'my-cleaner "$WM_VAR_CLIPBOARD"' } },
  },
}
```

| Type | `params` |
|---|---|
| `shell` | `cmd`, `shell` (`sh`, `bash`, `zsh`, `fish`, `nu`, `pwsh`; default your login shell), `trim` |
| `script` | `args`: the program and its arguments; `trim` |
| `date` | `format` (as in `strftime`: `%d/%m/%Y`), `offset` in seconds, `locale`, `tz` |
| `clipboard` | |
| `random` | `choices` |
| `choice` | `values`: text, or `{ id, label }`. A list opens. |
| `form` | `layout` with `[[field]]`, and `fields`: `{ type = "choice", values = { ... } }`, `{ multiline = true }`, `default` |
| `echo` | `echo` |
| `match` | `trigger`: the text of another match |

- A command gets every variable before it in its environment: `$WM_VAR_CLIPBOARD`, `$WM_VAR_N` for a group `N`, `$WM_VAR_FORM_NAME` for a field of a form. The names of Espanso (`$ESPANSO_N`) work too, for scripts that use them.
- **Use these in a command, in double quotes, and not `{{clipboard}}`.** `{{...}}` becomes part of the command itself, so a copied text such as `$(rm -rf ~)` would run.
- A command runs with the `PATH` of your login shell (`.zprofile`, not `.zshrc`), in your home folder, and is stopped after 30 seconds.
- When a command fails, or you cancel a form, the trigger comes back.
- Starting a program takes 50 ms or more, and a Lua function takes none. For a date, a UUID or a small change to the text, use a [function](#lua-functions). `wm logs` says how long each text took (source `expand`, at debug level).

## Commands

| Command | Effect |
|---|---|
| `wm expand` | Whether it is on, and how many matches there are. |
| `wm expand on`, `off`, `toggle` | Turns text expansion on or off until the next reload. |
| `wm expand list [--json]` | Every match. |
| `wm expand search` | A list to search; Return inserts the match in the app in front. |
| `wm expand run ';mail'` | Inserts the replacement of a trigger. |
| `wm migrate espanso` | Makes `expand.lua` from the config of Espanso. |

```lua
wm.bind("hyper-e", "expand search")
wm.bind("hyper-shift-e", "expand toggle")
wm.bind("hyper-u", "expand run ;uuid")
```

A `wm://` URL cannot run `expand`, because a match can run a command.
## Options

```lua
wm.config {
  expand = {
    backend = "auto",
    apps = {
      { app = "com.apple.Terminal", backend = "inject" },
      { title = "Vault", enabled = false },
    },
  },
}
```

| Key of `expand` | Default | Meaning |
|---|---|---|
| `enabled` | `true` | `false` turns text expansion off. |
| `backend` | `"auto"` | `auto` types text on one line of up to `clipboard_threshold` characters, and pastes the rest. `inject` always types and `clipboard` always pastes. |
| `clipboard_threshold` | `100` | |
| `preserve_clipboard` | `true` | After a paste, the clipboard gets its content back. |
| `undo_backspace` | `true` | Backspace right after an expansion takes it back. |
| `word_separators` | space, tab, Return, `,` `.` `?` `!` | The characters that end a word. |
| `max_regex_buffer_size` | `50` | How many characters a `regex` sees. |
| `paste_delay` | `100` | Milliseconds from a paste to the next key. A web page pastes a moment after Cmd-V, and a key that comes too soon would go before the text. |
| `restore_clipboard_delay` | `300` | Milliseconds from a paste to the moment that the clipboard gets its content back. Your keys do not wait for it. |
| `pre_paste_delay`, `inject_delay`, `key_delay` | `10`, `0`, `0` | Milliseconds before a paste, between two pieces of typed text and between two key presses. Raise them for an app that loses keys. |
| `apps` | `{}` | Other options for some apps: `enabled`, `backend` and `clipboard_threshold`. `app` is a regular expression for the bundle id or the path, `title` one for the window title. The first entry that fits wins. |
