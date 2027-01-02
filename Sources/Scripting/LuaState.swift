import CLua
import Core
import Foundation

// The C macros are not imported into Swift.
private let registryIndex: Int32 = -1_001_000 // LUA_REGISTRYINDEX
private let maskCount: Int32 = 1 << 3 // LUA_MASKCOUNT
private let deadlineKey = "wm.deadline"
private let timeoutKey = "wm.timeout"

/// How long one call into Lua may run.
private enum TimeLimit {
    case script, layout

    var nanoseconds: Int64 { self == .script ? 2_000_000_000 : 50_000_000 }
    var message: String {
        self == .script ? "script ran longer than 2 seconds and was aborted" : "the function ran longer than 50 milliseconds and was aborted"
    }
}

private let prelude = """
local native, version, templates, theme = ...
-- `theme`: the colors of the theme that `wm theme` chose, or nil.
local wm = { version = version, templates = templates, theme = theme }
-- True once the config file has run (`wm.floating._install` sets it): `wm.profile` is for the config only.
local configLoaded = false

local function expect(ok, message)
  if not ok then error(message, 3) end
end
local function done(ok, err)
  if not ok then error(err, 3) end
end
-- The function of a `wm.layout` only computes: `name` changes something or waits for the app, so it raises an error there.
local function notInLayout(name)
  if native.in_layout() then error(name .. " does not work in a layout function: it only computes the cells", 3) end
end

function wm.config(options)
  expect(type(options) == "table", "wm.config expects a table")
  done(native.config(options))
end

function wm.bind(chord, action, options)
  expect(type(chord) == "string", "wm.bind expects a chord string like 'alt-h' or a sequence like 'ctrl-p>h'")
  expect(options == nil or type(options) == "table", "wm.bind: the options must be a table like { description = '...' }")
  done(native.bind("main", chord, action, options))
end

-- Binds the [[shortcut]] entries of shortcuts.toml (next to this file; the Shortcuts page of the Settings window writes it). A `wm.bind` made
-- after this call for the same keys replaces the shortcut, so call it first to let the config win, or last to let the file win.
function wm.shortcuts()
  local list, err = native.shortcuts()
  if not list then error(err, 2) end
  for _, shortcut in ipairs(list) do
    done(native.bind(shortcut.mode, shortcut.keys, shortcut.action, shortcut.options, "shortcuts"))
  end
end

-- Types `target` when `chord` is pressed: the key goes down, repeats and comes up with it.
function wm.remap(chord, target, options)
  expect(type(chord) == "string", "wm.remap expects a chord string like 'hyper-k'")
  expect(type(target) == "string", "wm.remap expects the key to type, like 'left' or 'cmd-right'")
  expect(options == nil or type(options) == "table", "wm.remap: the options must be a table like { description = '...' }")
  done(native.bind("main", chord, { remap = target }, options))
end

function wm.press(chord)
  expect(type(chord) == "string", "wm.press expects a key like 'play' or 'cmd-shift-4'")
  notInLayout("wm.press")
  return native.dispatch("key press " .. chord, nil)
end

function wm.mode(name, binds, options)
  expect(type(name) == "string" and name ~= "", "wm.mode expects a mode name")
  expect(type(binds) == "table", "wm.mode expects a table of chord = action")
  expect(options == nil or type(options) == "table", "wm.mode: the options must be a table like { once = true }")
  done(native.reset_mode(name, options or {}))
  for chord, action in pairs(binds) do
    -- A table is an action with options: { "focus left", description = "...", repeating = false },
    -- or a remap: { remap = "left", description = "..." }.
    if type(action) == "table" then
      local options = {}
      for key, value in pairs(action) do
        if key ~= 1 and key ~= "remap" then options[key] = value end
      end
      if action.remap ~= nil then
        done(native.bind(name, chord, { remap = action.remap }, options))
      else
        done(native.bind(name, chord, action[1], options))
      end
    else
      done(native.bind(name, chord, action))
    end
  end
end

function wm.gesture(spec)
  expect(type(spec) == "table", "wm.gesture expects a table like { mods = 'alt', direction = 'left', command = 'workspace prev' }")
  local options = {}
  for key, value in pairs(spec) do
    if key ~= "command" then options[key] = value end
  end
  done(native.gesture(options, spec.command))
end

function wm.rule(spec)
  expect(type(spec) == "table", "wm.rule expects a table")
  done(native.rule(spec))
end

function wm.workspace(name, spec)
  expect(type(name) == "string" or type(name) == "number", "wm.workspace expects a workspace name")
  expect(type(spec) == "table", "wm.workspace expects a table as its 2nd argument")
  done(native.workspace(tostring(name), spec))
end

-- A layout of your own: `fn(ctx)` returns one cell { x, y, width, height } for each window, as fractions of the screen.
function wm.layout(name, fn)
  expect(type(name) == "string", "wm.layout expects a name, like 'columns'")
  expect(type(fn) == "function", "wm.layout expects a function as its 2nd argument")
  done(native.layout(name, fn))
end

-- Types `replace` in place of `trigger`: `wm.expand(";mail", "me@example.com")`. `replace` can be a function, which gets
-- { trigger = ..., vars = ... } and returns the text. A table takes every key of a match.
function wm.expand(trigger, replace, options)
  local spec = {}
  if type(trigger) == "table" then
    expect(replace == nil and options == nil, "wm.expand takes one table, or a trigger, a replacement and options")
    for key, value in pairs(trigger) do spec[key] = value end
  else
    expect(type(trigger) == "string", "wm.expand expects a trigger like ';mail', or a table")
    expect(options == nil or type(options) == "table", "wm.expand: the options must be a table like { word = true }")
    for key, value in pairs(options or {}) do spec[key] = value end
    spec.trigger, spec.replace = trigger, replace
  end
  local fn
  if type(spec.replace) == "function" then fn, spec.replace = spec.replace, nil end
  done(native.expand(spec, fn))
end

function wm.on(event, filter, handler)
  if handler == nil then filter, handler = nil, filter end
  expect(type(event) == "string" and event ~= "", "wm.on expects an event name")
  expect(filter == nil or type(filter) == "table", "wm.on: the filter must be a table")
  expect(type(handler) == "function", "wm.on expects a function")
  notInLayout("wm.on")
  done(native.on(event, filter, handler))
end

function wm.dispatch(command, options)
  expect(type(command) == "string", "wm.dispatch expects a command string")
  notInLayout("wm.dispatch")
  expect(options == nil or type(options) == "table", "wm.dispatch: the options must be a table like { window = 123 }")
  local window
  if options ~= nil then
    for key in pairs(options) do
      expect(key == "window", "wm.dispatch: unknown option '" .. tostring(key) .. "'")
    end
    window = options.window
    -- A selector ("app:Notes", "title:^Inbox", "pid:412", "focused") goes to the command as `--window "<selector>"`.
    if type(window) == "string" and (window == "focused" or window:match("^app:.") or window:match("^title:.") or window:match("^pid:%d+$")) then
      command = '--window "' .. window .. '" ' .. command
      window = nil
    end
    expect(window == nil or (type(window) == "number" and window >= 0 and window <= 4294967295 and window == math.floor(window)),
      "wm.dispatch: 'window' must be a whole number >= 0, or a selector like 'app:Notes'")
  end
  return native.dispatch(command, window)
end

function wm.query(kind)
  expect(type(kind) == "string", "wm.query expects a string")
  notInLayout("wm.query")
  return native.query(kind)
end

function wm.exec(command, options)
  expect(type(command) == "string", "wm.exec expects a command string")
  notInLayout("wm.exec")
  expect(options == nil or type(options) == "table", "wm.exec expects a table as its 2nd argument")
  done(native.exec(command, options))
end

function wm.every(seconds, handler)
  expect(type(seconds) == "number" and seconds >= 0.1 and seconds <= 86400, "wm.every expects a number of seconds from 0.1 to 86400")
  expect(type(handler) == "function", "wm.every expects a function")
  notInLayout("wm.every")
  local id = native.every(seconds, handler)
  return {
    cancel = function()
      notInLayout("cancel")
      native.cancel(id)
    end,
  }
end

function wm.spawn(command, handler)
  expect(type(command) == "string", "wm.spawn expects a command string")
  expect(type(handler) == "function", "wm.spawn expects a function")
  notInLayout("wm.spawn")
  native.spawn(command, handler)
end

-- `time` is in seconds, as os.time gives it; the default is now.
function wm.date(format, time)
  expect(type(format) == "string", "wm.date expects a format, like 'HH:mm | HH:mm@GMT-5'")
  expect(time == nil or type(time) == "number", "wm.date expects a number of seconds as its 2nd argument")
  local text, problem = native.date(format, time)
  if not text then error(problem, 2) end
  return text
end

function wm.log(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
  native.log(table.concat(parts, " "))
end

-- Windows that start floating and centered without a rule of your own: popups and picture-in-picture windows of browsers,
-- Finder, Preview and small utilities. `wm.floating.defaultRules` is the list, in the shape of `wm.rule`, and every rule has a
-- `name`. The rules are added after the config has run, so a `wm.rule` of yours for the same window wins. Turn one off with
-- `wm.floating.disable("finder")`, all of them with `wm.floating.enabled = false`, or change the list itself.
wm.floating = {
  enabled = true,
  disabled = {},
  defaultRules = {
    -- A browser window has the name of the browser at the end of its title; a picture-in-picture window (Google Meet), the popup
    -- of an extension (Bitwarden) and an about:blank popup do not. An empty title is a dialog, and it floats already.
    { name = "helium-popups", app = "net.imput.helium", title = "^(?!.* - Helium).+", float = true, center = true },
    { name = "chrome-popups", app = "com.google.Chrome", title = "^(?!.* - Google Chrome).+", float = true, center = true },
    { name = "brave-popups", app = "com.brave.Browser", title = "^(?!.*Brave).+", float = true, center = true },
    { name = "chromium-popups", app = "org.chromium.Chromium", title = "^(?!.* - Chromium).+", float = true, center = true },
    -- Edge puts a zero-width space inside "Microsoft Edge" and Firefox uses a long dash ("... — Mozilla Firefox"), so these two only
    -- look for the name of the browser anywhere in the title. Firefox also names its picture-in-picture window "Picture-in-Picture".
    { name = "edge-popups", app = "com.microsoft.edgemac", title = "^(?!.*Edge).+", float = true, center = true },
    { name = "firefox-popups", app = "org.mozilla.firefox", title = "^(?!.*Firefox).+", float = true, center = true },
    { name = "finder", app = "com.apple.finder", float = true, center = true },
    { name = "preview", app = "com.apple.Preview", float = true, center = true },
    { name = "calculator", app = "com.apple.calculator", float = true, center = true },
    { name = "activity-monitor", app = "com.apple.ActivityMonitor", float = true, center = true },
    { name = "archive-utility", app = "com.apple.archiveutility", float = true, center = true },
    { name = "quicktime-player", app = "com.apple.QuickTimePlayerX", float = true, center = true },
    { name = "system-settings", app = "com.apple.systempreferences", float = true, center = true },
    { name = "raycast-settings", app = "com.raycast.macos", float = true, center = true },
  },
}

-- Turns default rules off by name: `wm.floating.disable("finder", "preview")` or `wm.floating.disable { "finder", "preview" }`.
function wm.floating.disable(...)
  local names = ...
  if type(names) ~= "table" then names = { ... } end
  for _, name in ipairs(names) do
    expect(type(name) == "string", "wm.floating.disable expects the names of default rules, like 'finder'")
    wm.floating.disabled[name] = true
  end
end

-- Runs when the config file has run (the app calls it): adds the default rules that are still on.
function wm.floating._install()
  configLoaded = true
  if not wm.floating.enabled then return end
  local known = {}
  for _, rule in ipairs(wm.floating.defaultRules) do
    if type(rule) == "table" and rule.name ~= nil then known[rule.name] = true end
  end
  local unknown = {}
  for name in pairs(wm.floating.disabled) do
    if not known[name] then unknown[#unknown + 1] = name end
  end
  table.sort(unknown)
  if #unknown > 0 then
    error("wm.floating.disable: there is no default rule named '" .. unknown[1] .. "' (see wm.floating.defaultRules)", 0)
  end
  for _, rule in ipairs(wm.floating.defaultRules) do
    if not (type(rule) == "table" and rule.name ~= nil and wm.floating.disabled[rule.name]) then wm.rule(rule) end
  end
end

-- Display profiles: `wm.profile(name, { monitors = { "DELL", "main" }, apply = function(monitors) ... end })`. A profile fits when the
-- number of connected monitors equals the number of selectors and every selector names a different monitor (a role, a number from
-- the left or part of the name, as in `wm.rule`). The first profile that fits, in the order of the calls, runs `apply` when the
-- displays change and when the config loads. It does not run again while it is the one that fits.
local profiles, appliedProfile = {}, nil

local function monitorMatches(selector, monitor)
  local text = tostring(selector):lower()
  if text == "main" or text == "secondary" or text == "tertiary" then return monitor.role == text end
  if text:match("^%d+$") then return tonumber(text) == monitor.index end
  return tostring(monitor.name):lower():find(text, 1, true) ~= nil
end

local function profileFits(profile, monitors)
  if #monitors ~= #profile.monitors then return false end
  local used = {}
  local function assign(i)
    if i > #profile.monitors then return true end
    for position, monitor in ipairs(monitors) do
      if not used[position] and monitorMatches(profile.monitors[i], monitor) then
        used[position] = true
        if assign(i + 1) then return true end
        used[position] = false
      end
    end
    return false
  end
  return assign(1)
end

local function applyProfile()
  local monitors = native.query("monitors")
  if type(monitors) ~= "table" then return end
  for _, profile in ipairs(profiles) do
    if profileFits(profile, monitors) then
      if profile.name ~= appliedProfile then
        appliedProfile = profile.name
        profile.apply(monitors)
      end
      return
    end
  end
  appliedProfile = nil
end

function wm.profile(name, spec)
  expect(not configLoaded, "wm.profile can only be called while the config file loads")
  expect(type(name) == "string" and name ~= "", "wm.profile expects a profile name")
  expect(type(spec) == "table", "wm.profile expects a table like { monitors = { 'main' }, apply = function(monitors) end }")
  expect(type(spec.monitors) == "table" and #spec.monitors > 0, "wm.profile '" .. name .. "': 'monitors' must be a list of selectors")
  for _, selector in ipairs(spec.monitors) do
    expect(type(selector) == "string" or type(selector) == "number",
      "wm.profile '" .. name .. "': a monitor selector is a role, a number or part of a name")
  end
  expect(type(spec.apply) == "function", "wm.profile '" .. name .. "': 'apply' must be a function")
  for _, profile in ipairs(profiles) do
    expect(profile.name ~= name, "wm.profile '" .. name .. "' is already defined")
  end
  profiles[#profiles + 1] = { name = name, monitors = spec.monitors, apply = spec.apply }
  if #profiles == 1 then
    wm.on("displays_changed", applyProfile)
    wm.on("config_reloaded", applyProfile)
  end
end

-- Would end the whole app.
function os.exit()
  error("os.exit is disabled in the wm config", 2)
end

_G.wm = wm
"""

/// One Lua state with the `wm` API. All methods run on the host's Lua queue.
final class LuaState {
    private struct Handler {
        let event: String
        let filter: [String: LuaValue]
        let ref: Int32
    }

    let generation: Int
    fileprivate let bridge: HostBridge
    fileprivate let L: OpaquePointer
    fileprivate var settings = Settings()
    fileprivate var binds: [String: [Chord: BindAction]] = ["main": [:]]
    fileprivate var sequences: [String: [[Chord]: BindAction]] = [:]
    fileprivate var releaseBinds: [String: [Chord: BindAction]] = [:]
    fileprivate var longPressBinds: [String: [Chord: BindAction]] = [:]
    fileprivate var holdBinds: [String: [Chord: BindAction]] = [:]
    /// Chords whose entry in `binds` is the action of a `repeating = true` bind, made because no plain bind exists. A plain
    /// bind, in any order, takes its place.
    fileprivate var pressFromHold: [String: Set<Chord>] = [:]
    fileprivate var noRepeat: [String: Set<[Chord]>] = [:]
    fileprivate var bindRecords: [BindRecord] = []
    fileprivate var overrides: [BindOverride] = []
    fileprivate var shortcutsImported = false
    /// The config file that runs: `wm.shortcuts()` reads the `shortcuts.toml` next to it.
    fileprivate var configURL: URL?
    fileprivate var gestures: [Gesture] = []
    fileprivate var modeOptions: [String: ModeOptions] = [:]
    fileprivate var longPressTimeouts: [String: [Chord: Double]] = [:]
    fileprivate var rules: [WindowRule] = []
    fileprivate var workspaceLayouts: [String: LayoutKind] = [:]
    fileprivate var workspaceRules: [String: WorkspaceRule] = [:]
    /// What `wm.config` set while `init.lua` ran, merged.
    fileprivate var luaConfig: [String: LuaValue] = [:]
    fileprivate var expansions: [ExpandMatch] = []
    private var handlers: [Handler] = []
    /// The `seconds` of the handlers of the `idle` event.
    fileprivate var idleThresholds: [Double] = []
    fileprivate unowned let host: LuaHost
    /// The function of each running `wm.every` timer, by its id.
    fileprivate var timerRefs: [Int: Int32] = [:]
    fileprivate var lastTimer = 0
    /// `wm.config`, `wm.bind`, `wm.mode`, `wm.rule`, `wm.workspace`, `wm.layout` and `wm.expand` work only while the config file runs.
    fileprivate var loading = true
    /// True while the function of a `wm.layout` runs: it only computes.
    fileprivate var inLayout = false
    fileprivate var layoutNames: [String] { Array(settings.scriptLayouts.keys) }

    init(bridge: HostBridge, generation: Int, host: LuaHost, theme: ColorTheme? = nil) throws {
        guard let state = luaL_newstate() else { throw ConfigError(message: "cannot create a Lua state") }
        self.L = state
        self.bridge = bridge
        self.generation = generation
        self.host = host
        if let theme { settings.apply(theme) }
        luaL_openlibs(L)
        try installAPI(theme: theme)
        if !bridge.runsConfigEffects { try disableEffects() }
    }

    /// For a config that is only checked, which can come from someone else: a program does not run, a file is not changed and no
    /// native module loads. The replacements answer like a failed call, so a config that tests the result still loads. The
    /// originals must stay out of reach of the config: a replacement uses only locals, and `debug` keeps only what
    /// gives no function and no local of one.
    private func disableEffects() throws {
        let sandbox = """
        local off = "off while the config is only checked"
        local error, tostring, package, traceback = error, tostring, package, debug.traceback
        local open, output, load, loadfile, searchpath = io.open, io.output, load, loadfile, package.searchpath
        local getinfo, mathtype = debug.getinfo, math.type
        local function refused() return nil, off end
        local function raises() error(off, 2) end

        os.execute = function(command) if command == nil then return false end return nil, "exit", 1 end
        os.remove, os.rename, os.tmpname, os.setlocale = refused, refused, raises, refused
        io.popen, io.tmpfile = refused, refused
        io.output = function(file) if file ~= nil then error(off, 2) end return output() end
        -- Only the modes that read. `~=` calls no function of the config for them.
        io.open = function(path, mode)
          if mode ~= nil and mode ~= "r" and mode ~= "rb" then return nil, off end
          return open(path, mode)
        end

        -- Text only: Lua does not check compiled code, and broken code can do anything to the process.
        _G.load = function(chunk, name, _, ...) return load(chunk, name, "t", ...) end
        _G.loadfile = function(path, _, ...) return loadfile(path, "t", ...) end
        dofile = function(path)
          local chunk, problem = loadfile(path, "t")
          if not chunk then error(problem, 0) end
          return chunk()
        end
        -- `require` finds the modules of `package.preload` and Lua files. The searchers of native modules are gone.
        package.searchers[2] = function(name)
          local path, problem = searchpath(name, package.path)
          if not path then return problem end
          local chunk, reason = loadfile(path, "t")
          if not chunk then error("error loading module '" .. tostring(name) .. "' from file '" .. path .. "':\\n\\t" .. reason, 0) end
          return chunk, path
        end
        package.searchers[3], package.searchers[4] = nil, nil
        package.cpath = ""
        package.loadlib = refused

        debug = { traceback = traceback, getinfo = function(level)
          if mathtype(level) ~= "integer" then return nil end
          -- Never the function itself. Not a tail call, which would change the level.
          local info = getinfo(level + 1, "Slnu")
          return info
        end }
        package.loaded.debug = debug
        """
        guard luaL_loadstring(L, sandbox) == LUA_OK else { throw ConfigError(message: popError()) }
        if let message = protectedCall(arguments: 0) { throw ConfigError(message: message) }
    }

    deinit { lua_close(L) }

    func run(configURL: URL) throws -> LoadedConfig {
        self.configURL = configURL
        let directory = configURL.deletingLastPathComponent().path
        // Native modules load into wm, which holds the Accessibility and Screen Recording permissions: by default only from the
        // folder of the config, as trusted as the config itself, not from shared folders such as /usr/local/lib/lua. A config
        // that wants another folder sets package.cpath itself.
        let setup = "local dir = ...; package.path = dir .. '/?.lua;' .. dir .. '/?/init.lua;' .. package.path; "
            + (bridge.runsConfigEffects ? "package.cpath = dir .. '/?.so'" : "package.cpath = ''")
        guard luaL_loadstring(L, setup) == LUA_OK else { throw ConfigError(message: popError()) }
        lua_pushstring(L, directory)
        if let message = protectedCall(arguments: 1) { throw ConfigError(message: message) }

        // `settings.toml` is the file that the Settings window and `wm config` write. Its settings go first, so that a
        // `wm.config` call in `init.lua` wins; its rules and workspaces go after the ones of `init.lua`.
        let file = try readSettings(at: settingsURL(for: configURL))
        if !file.config.isEmpty {
            var settings = settings
            // `init.lua` defines its layouts later: the names in the file are checked after it has run.
            settings.scriptLayouts = Dictionary(uniqueKeysWithValues: file.layoutNames.map { ($0, 0) })
            try applyConfig(.table(file.config), to: &settings)
            settings.scriptLayouts = [:]
            self.settings = settings
        }

        guard luaL_loadfilex(L, configURL.path, bridge.runsConfigEffects ? nil : "t") == LUA_OK else { throw ConfigError(message: popError()) }
        if let message = protectedCall(arguments: 0) { throw ConfigError(message: message) }
        try file.validate(scripts: layoutNames)
        let luaWorkspaces = Set(workspaceRules.keys)
        for rule in file.rules { rules.append(try parseRule(rule.spec, scripts: layoutNames)) }
        var fileWorkspaces: Set<String> = []
        for workspace in file.workspaces where !luaWorkspaces.contains(workspace.name) {
            let rule = try parseWorkspaceRule(name: workspace.name, workspace.spec, scripts: layoutNames)
            workspaceRules[workspace.name] = rule
            workspaceLayouts[workspace.name] = rule.layout
            fileWorkspaces.insert(workspace.name)
        }
        // The default floating rules go after the rules of the config, so that a rule of the user wins.
        guard luaL_loadstring(L, "wm.floating._install()") == LUA_OK else { throw ConfigError(message: popError()) }
        if let message = protectedCall(arguments: 0) { throw ConfigError(message: message) }

        try readCommands()

        loading = false
        var provenance = ConfigProvenance()
        provenance.lua = luaConfig
        provenance.file = file.config
        provenance.fileRuleCount = file.rules.count
        provenance.luaWorkspaces = luaWorkspaces
        provenance.fileWorkspaces = fileWorkspaces
        var loaded = LoadedConfig(
            settings: settings, binds: binds, rules: rules, workspaceLayouts: workspaceLayouts, workspaceRules: workspaceRules,
            sequences: sequences,
            releaseBinds: releaseBinds, longPressBinds: longPressBinds, holdBinds: holdBinds, noRepeat: noRepeat, bindRecords: bindRecords,
            gestures: gestures, modeOptions: modeOptions, longPressTimeouts: longPressTimeouts,
            overrides: overrides, shortcutsImported: shortcutsImported, idleThresholds: idleThresholds.sorted())
        loaded.provenance = provenance
        loaded.matchFiles = try readMatchFolder(nextTo: configURL)
        loaded.expansions = expansions + loaded.matchFiles.flatMap(\.matches)
        return loaded
    }

    /// `wm.commands = { ... }` is the same as `wm.config { commands = { ... } }`; it is read after the config file has run.
    private func readCommands() throws {
        pushWM()
        defer { lua_settop(L, -2) }
        pushField("commands")
        defer { lua_settop(L, -2) }
        guard lua_type(L, -1) != LUA_TNIL else { return }
        var settings = settings
        let commands = try ["commands": readValue(L, -1)]
        try applyConfig(.table(commands), to: &settings)
        self.settings = settings
        luaConfig = mergeConfigValues(luaConfig, commands)
    }

    func call(ref: Int32) {
        lua_rawgeti(L, registryIndex, lua_Integer(ref))
        if let message = protectedCall(arguments: 0) { bridge.logError("function failed: \(message)") }
        flushBars()
    }

    /// What the function of a `wm.layout` answers. It cannot change the bars, so they are not flushed.
    func layout(ref: Int32, _ request: ScriptRequest) -> ScriptAnswer {
        let top = lua_gettop(L)
        inLayout = true
        defer {
            inLayout = false
            lua_settop(L, top)
        }
        lua_rawgeti(L, registryIndex, lua_Integer(ref))
        pushValue(L, .table([
            "count": .number(Double(request.count)), "width": .number(request.width), "height": .number(request.height),
            "focused": request.focused.map { .number(Double($0)) } ?? .nil,
            "main_count": .number(Double(request.mainCount)), "main_ratio": .number(request.mainRatio),
        ]))
        if let message = protectedCall(arguments: 1, results: 1, limit: .layout) { return .failed("layout '\(request.name)': \(message)") }
        do {
            return .cells(try parseLayoutCells(readCells(L, count: request.count), count: request.count))
        } catch {
            return .failed("layout '\(request.name)': \(error)")
        }
    }

    /// What the function of a `wm.expand` returned: text, a table with one of `text`, `html`, `markdown` and `image_path`, or nothing.
    func expand(ref: Int32, _ call: ExpandCall) -> Result<ExpandContent?, ExpandError> {
        let top = lua_gettop(L)
        defer {
            lua_settop(L, top)
            flushBars()
        }
        lua_rawgeti(L, registryIndex, lua_Integer(ref))
        let vars = call.values.mapValues { value -> LuaValue in
            switch value {
            case .text(let text): .string(text)
            case .fields(let fields): .table(fields.mapValues(LuaValue.string))
            }
        }
        pushValue(L, .table(["trigger": .string(call.trigger), "vars": .table(vars)]))
        if let message = protectedCall(arguments: 1, results: 1) { return .failure(ExpandError(message)) }
        do {
            let value = try readValue(L, -1)
            if value == .nil { return .success(nil) }
            if let text = value.scalarText { return .success(.text(text)) }
            let fields = try Fields(value, owner: "the result of the function", allowed: ["text", "html", "markdown", "image_path"])
            let contents = [try fields.string("text").map(ExpandContent.text), try fields.string("html").map(ExpandContent.html),
                            try fields.string("markdown").map(ExpandContent.markdown), try fields.string("image_path").map(ExpandContent.image)]
                .compactMap(\.self)
            guard contents.count == 1 else { throw ConfigError(message: "the function must return text, or a table with one of text, html, markdown and image_path") }
            return .success(contents[0])
        } catch {
            return .failure(ExpandError("\(error)"))
        }
    }

    /// Gives the host the bars, when a call into Lua changed them.
    func flushBars() {
        pushFunction("_flush")
        if let message = protectedCall(arguments: 0) { bridge.logError("bar update failed: \(message)") }
    }

    func barEvent(key: Int, name: String, payload: [String: LuaValue]) {
        pushFunction("_event")
        pushValue(L, .number(Double(key)))
        pushValue(L, .string(name))
        pushValue(L, .table(payload))
        if let message = protectedCall(arguments: 3) { bridge.logError("bar \(name) handler failed: \(message)") }
        flushBars()
    }

    /// Returns the error message, or `nil` on success.
    func barSet(id: String, props: [String: LuaValue]) -> String? {
        pushFunction("_set")
        pushValue(L, .string(id))
        pushValue(L, .table(props))
        let message = protectedCall(arguments: 2)
        flushBars()
        return message
    }

    /// Pushes `wm.ui.<name>`, or nil when the config broke the table.
    private func pushFunction(_ name: String) {
        pushWM()
        pushField("ui")
        pushField(name)
        lua_rotate(L, -3, 1)
        lua_settop(L, -3)
    }

    private func pushWM() {
        lua_rawgeti(L, registryIndex, 2) // LUA_RIDX_GLOBALS
        pushField("wm")
        lua_rotate(L, -2, 1)
        lua_settop(L, -2)
    }

    /// Pushes the field of the value at the top. An error outside a protected call ends the process, so this one raises none: it
    /// calls no metamethod, and a value that is not a table has only nil.
    private func pushField(_ name: String) {
        guard lua_type(L, -1) == LUA_TTABLE else { return lua_pushnil(L) }
        lua_pushstring(L, name)
        lua_rawget(L, -2)
    }

    func tick(ref: Int32) {
        lua_rawgeti(L, registryIndex, lua_Integer(ref))
        if let message = protectedCall(arguments: 0) { bridge.logError("timer failed: \(message)") }
        flushBars()
    }

    func finishSpawn(ref: Int32, output: String, status: Int32) {
        lua_rawgeti(L, registryIndex, lua_Integer(ref))
        luaL_unref(L, registryIndex, ref)
        pushValue(L, .string(output))
        pushValue(L, .number(Double(status)))
        if let message = protectedCall(arguments: 2) { bridge.logError("function of wm.spawn failed: \(message)") }
        flushBars()
    }

    func fire(event: String, payload: [String: LuaValue]) {
        for handler in handlers where handler.event == event && handler.filter.allSatisfy({ payload[$0.key] == $0.value }) {
            lua_rawgeti(L, registryIndex, lua_Integer(handler.ref))
            pushValue(L, .table(payload))
            if let message = protectedCall(arguments: 1) {
                bridge.logError("handler for event '\(event)' failed: \(message)")
            }
        }
        flushBars()
    }

    func functionID(ref: Int32) -> Int { generation << 32 | Int(ref) }
    func functionID(timer id: Int) -> Int { generation << 32 | id }

    // MARK: Calls

    /// Calls the function below the arguments. Returns the error message, or `nil` on success.
    private func protectedCall(arguments: Int32, results: Int32 = 0, limit: TimeLimit = .script) -> String? {
        lua_sethook(L, timeoutHook, maskCount, 10_000)
        lua_pushinteger(L, now() + limit.nanoseconds)
        lua_setfield(L, registryIndex, deadlineKey)
        lua_pushstring(L, limit.message)
        lua_setfield(L, registryIndex, timeoutKey)
        guard lua_pcallk(L, arguments, results, 0, 0, nil) != LUA_OK else { return nil }
        return popError()
    }

    private func popError() -> String {
        defer { lua_settop(L, -2) }
        if lua_type(L, -1) == LUA_TSTRING { return readString(L, -1) ?? "unknown error" }
        return "error object is a \(String(cString: lua_typename(L, lua_type(L, -1)))) value"
    }

    // MARK: API

    private func installAPI(theme: ColorTheme?) throws {
        guard luaL_loadstring(L, prelude + "\n" + barPrelude + "\n" + barWidgets) == LUA_OK else { throw ConfigError(message: popError()) }
        let functions: [(String, lua_CFunction)] = [
            ("config", nativeConfig), ("bind", nativeBind), ("shortcuts", nativeShortcuts), ("gesture", nativeGesture), ("reset_mode", nativeResetMode), ("rule", nativeRule), ("workspace", nativeWorkspace),
            ("layout", nativeLayout), ("expand", nativeExpand), ("in_layout", nativeInLayout),
            ("on", nativeOn), ("dispatch", nativeDispatch), ("query", nativeQuery), ("exec", nativeExec), ("log", nativeLog),
            ("every", nativeEvery), ("cancel", nativeCancel), ("spawn", nativeSpawn),
            ("bar_check", nativeBarCheck), ("bar_commit", nativeBarCommit), ("date", nativeDate),
        ]
        lua_createtable(L, 0, Int32(functions.count))
        let owner = Unmanaged.passUnretained(self).toOpaque()
        for (name, function) in functions {
            lua_pushlightuserdata(L, owner)
            lua_pushcclosure(L, function, 1)
            lua_setfield(L, -2, name)
        }
        lua_pushstring(L, LuaHost.apiVersion)
        pushValue(L, builtInTemplates)
        pushValue(L, theme.map { theme in
            LuaValue.table(Dictionary(uniqueKeysWithValues: theme.roles.map { ($0.0, LuaValue.string($0.1)) })
                .merging(["name": .string(theme.name), "dark": .bool(theme.isDark)]) { first, _ in first })
        } ?? .nil)
        if let message = protectedCall(arguments: 4) { throw ConfigError(message: message) }
    }

    /// A chord cannot be bound by itself and also start a sequence, and a sequence cannot start a longer one.
    /// The check looks both ways, so the order of the `wm.bind` calls does not matter.
    fileprivate func checkConflicts(mode: String, chords: [Chord]) throws {
        func name(_ chords: [Chord]) -> String { chords.map(\.description).joined(separator: ">") }
        func conflict(_ message: String) -> ConfigError { ConfigError(message: "mode '\(mode)': \(message)") }
        let existing = (sequences[mode] ?? [:]).keys.filter { $0 != chords }

        if chords.count == 1 {
            if let sequence = existing.filter({ $0[0] == chords[0] }).min(by: { name($0) < name($1) }) {
                throw conflict("'\(name(chords))' is bound by itself and is also the first step of the sequence '\(name(sequence))'")
            }
            return
        }
        if binds[mode]?[chords[0]] != nil {
            throw conflict("'\(name([chords[0]]))' is bound by itself and is also the first step of the sequence '\(name(chords))'")
        }
        if let longer = existing.filter({ $0.starts(with: chords) }).min(by: { name($0) < name($1) }) {
            throw conflict("the sequence '\(name(chords))' is the start of the sequence '\(name(longer))'")
        }
        if let shorter = existing.filter({ chords.starts(with: $0) }).min(by: { name($0) < name($1) }) {
            throw conflict("the sequence '\(name(shorter))' is the start of the sequence '\(name(chords))'")
        }
    }

    fileprivate func addHandler(event: String, filter: [String: LuaValue], ref: Int32) {
        handlers.append(Handler(event: event, filter: filter, ref: ref))
    }
}

/// `wm.templates`: the built-in tile templates by their Lua name, in the shape that `templates` in `wm.config` takes.
private let builtInTemplates: LuaValue = {
    let templates: [(String, SplitTemplate)] = [
        ("two", .two), ("three", .three), ("four", .four), ("five", .five), ("six", .six),
        ("stack_left", .stackLeft), ("stack_right", .stackRight),
        ("two_thirds", .twoThirds), ("three_quarters", .threeQuarters), ("one_quarter", .oneQuarter),
        ("two_rows", .twoRows), ("two_thirds_tall", .twoThirdsTall), ("three_rows", .threeRows),
        ("one_over_two", .oneOverTwo), ("two_over_one", .twoOverOne), ("sidebars", .sidebars),
        ("corner_top_left", .cornerTopLeft), ("corner_bottom_left", .cornerBottomLeft),
        ("centered", .centered),
    ]
    return .table(Dictionary(uniqueKeysWithValues: templates.map { id, template in
        var fields: [String: LuaValue] = [
            "name": .string(template.name), "title": .string(template.title),
            "cells": .array(template.cells.map { .array([.number($0.minX), .number($0.minY), .number($0.width), .number($0.height)]) }),
        ]
        if let key = template.key { fields["key"] = .string(key) }
        if template.area != SplitTemplate.unit {
            let area = template.area
            fields["area"] = .array([.number(area.minX), .number(area.minY), .number(area.width), .number(area.height)])
        }
        return (id, .table(fields))
    }))
}()

// MARK: - Native functions
//
// These never call `lua_error`: a longjmp across Swift frames is unsafe. They return `true`, or `nil, message`,
// and the Lua prelude raises the error with the position of the user's call.

private func owner(_ L: OpaquePointer?) -> LuaState {
    Unmanaged<LuaState>.fromOpaque(lua_touserdata(L, registryIndex - 1)!).takeUnretainedValue()
}

private func reply(_ L: OpaquePointer?, loadingOnly name: String? = nil, _ body: (LuaState) throws -> Void) -> Int32 {
    let state = owner(L)
    do {
        if let name, !state.loading { throw ConfigError(message: "\(name) can only be called while the config file loads") }
        try body(state)
        lua_pushboolean(L, 1)
        return 1
    } catch {
        lua_pushnil(L)
        lua_pushstring(L, "\(error)")
        return 2
    }
}

private func nativeConfig(_ L: OpaquePointer?) -> Int32 {
    reply(L, loadingOnly: "wm.config") { state in
        var settings = state.settings
        let value = try readValue(L, 1)
        try applyConfig(value, to: &settings)
        state.settings = settings
        if case .table(let table) = value { state.luaConfig = mergeConfigValues(state.luaConfig, table) }
    }
}

/// The Lua function at stack `index` as a bind action. It stays in the registry, so it can be called later.
private func functionAction(_ L: OpaquePointer?, at index: Int32, _ state: LuaState) -> BindAction {
    lua_pushvalue(L, index)
    return .function(state.functionID(ref: luaL_ref(L, registryIndex)))
}

extension Gesture {
    /// The line that `wm list binds` shows for the swipe.
    public var bindRecord: BindRecord {
        BindRecord(mode: "gesture", keys: label, trigger: .press, action: action.recordText, options: BindOptions(description: description))
    }
}

private extension BindAction {
    /// What `wm list binds` shows: the command, or `function`.
    var recordText: String {
        switch self {
        case .command(let command): command
        case .function: "function"
        case .remap(let target): "remap \(target)"
        }
    }
}

/// The shortcuts of the `shortcuts.toml` next to the config file, as a Lua array, or `nil, message`.
private func nativeShortcuts(_ L: OpaquePointer?) -> Int32 {
    let state = owner(L)
    do {
        guard state.loading, let configURL = state.configURL else {
            throw ConfigError(message: "wm.shortcuts can only be called while the config file loads")
        }
        let list = try readShortcuts(at: shortcutsURL(for: configURL))
        state.shortcutsImported = true
        pushValue(L, .array(list.map(\.luaValue)))
        return 1
    } catch {
        lua_pushnil(L)
        lua_pushstring(L, "\(error)")
        return 2
    }
}

private func nativeBind(_ L: OpaquePointer?) -> Int32 {
    reply(L, loadingOnly: "wm.bind") { state in
        guard let mode = readString(L, 1), lua_type(L, 1) == LUA_TSTRING else { throw ConfigError(message: "wm.bind: the mode name must be a string") }
        guard lua_type(L, 2) == LUA_TSTRING, let text = readString(L, 2) else {
            throw ConfigError(message: "mode '\(mode)': a chord must be a string like \"alt-h\"")
        }
        let chords: [Chord]
        do { chords = try parseChordSequence(text) } catch { throw ConfigError(message: "mode '\(mode)': \(error)") }
        var options = BindOptions()
        var trigger = BindTrigger.press
        var longPressTimeout: Double?
        switch lua_type(L, 4) {
        case LUA_TNIL, LUA_TNONE:
            break
        case LUA_TTABLE:
            let fields = try Fields(readValue(L, 4), owner: "wm.bind", allowed: ["description", "repeating", "release", "long_press", "universal", "submap_universal", "hidden"])
            options.description = try fields.string("description")
            options.repeating = try fields.bool("repeating")
            // `submap_universal` is the name that Hyprland uses.
            options.universal = try fields.bool("universal") ?? fields.bool("submap_universal") ?? false
            options.hidden = try fields.bool("hidden") ?? false
            let release = try fields.bool("release") ?? false
            // `long_press = 0.8` is a long press that waits 0.8 seconds, whatever `binds.long_press_timeout` says.
            var longPress = false
            switch fields.values["long_press"] {
            case nil: break
            case .bool(let flag)?: longPress = flag
            case .number(let seconds)?:
                guard (0.1...3).contains(seconds) else {
                    throw ConfigError(message: "mode '\(mode)': 'long_press' for '\(text)' must be between 0.1 and 3 seconds")
                }
                longPress = true
                longPressTimeout = seconds
            default:
                throw ConfigError(message: "mode '\(mode)': 'long_press' for '\(text)' must be true, false or a number of seconds")
            }
            if release && longPress { throw ConfigError(message: "mode '\(mode)': '\(text)' cannot be both 'release' and 'long_press'") }
            trigger = release ? .release : longPress ? .longPress : .press
            if trigger != .press, chords.count > 1 {
                throw ConfigError(message: "mode '\(mode)': '\(text)' is a key sequence; 'release' and 'long_press' need a single chord")
            }
            if trigger != .press, options.repeating != nil {
                throw ConfigError(message: "mode '\(mode)': 'repeating' applies to binds that run when the key goes down, not to '\(text)'")
            }
            // `repeating = true` on a single chord is a hold bind: it runs for each repeat of the held key. On a sequence it
            // stays as it always was (the option has no effect there).
            if trigger == .press, options.repeating == true, chords.count == 1 { trigger = .hold }
            if trigger != .press, chords[0].isDoubleTap {
                throw ConfigError(message: "mode '\(mode)': '\(text)' is a double tap; 'release', 'long_press' and 'repeating = true' need a key")
            }
        default:
            throw ConfigError(message: "mode '\(mode)': the options for '\(text)' must be a table")
        }
        let target = options.universal ? universalMode : mode
        // `wm.shortcuts()` passes "shortcuts" as the fifth argument: the bind comes from `shortcuts.toml`.
        let source: BindSource = lua_type(L, 5) == LUA_TSTRING && readString(L, 5) == "shortcuts" ? .shortcuts : .lua
        if trigger == .press || trigger == .hold {
            do { try state.checkConflicts(mode: target, chords: chords) } catch let error as ConfigError {
                // A conflict always shares the first chord. Say when the other bind may be in the TOML file.
                let first = chords[0].description
                let fromFile = source == .shortcuts || state.bindRecords.contains {
                    $0.mode == target && $0.source == .shortcuts && $0.keys.split(separator: ">").first.map(String.init) == first
                }
                throw fromFile ? ConfigError(message: "\(error.message) (one of the binds is in \(shortcutsFileName))") : error
            }
        }

        let action: BindAction
        switch lua_type(L, 3) {
        case LUA_TSTRING:
            let command = readString(L, 3) ?? ""
            action = .command(command.trimmingCharacters(in: .whitespaces).isEmpty ? "noop" : command)
        case LUA_TFUNCTION:
            action = functionAction(L, at: 3, state)
        case LUA_TTABLE:
            let fields = try Fields(readValue(L, 3), owner: "wm.remap", allowed: ["remap"])
            guard let keyText = try fields.string("remap") else { throw ConfigError(message: "mode '\(mode)': the action for chord '\(text)' needs a 'remap' key") }
            guard chords.count == 1, trigger == .press, options.repeating != true else {
                throw ConfigError(message: "mode '\(mode)': '\(text)' is a remap; it needs a single chord that runs when the key goes down")
            }
            let target: Chord
            do { target = try parseChord(keyText, allowMedia: true) } catch { throw ConfigError(message: "mode '\(mode)': remap of '\(text)': \(error)") }
            guard !target.modifiers.contains(.hyper) else {
                throw ConfigError(message: "mode '\(mode)': remap of '\(text)': 'hyper' is not a key that wm can type")
            }
            action = .remap(target)
        default:
            throw ConfigError(message: "mode '\(mode)': the action for chord '\(text)' must be a command string or a function")
        }
        switch trigger {
        case .press:
            if chords.count == 1 {
                state.binds[target, default: [:]][chords[0]] = action
                state.pressFromHold[target]?.remove(chords[0])
            } else {
                state.sequences[target, default: [:]][chords] = action
            }
            if options.repeating == false {
                state.noRepeat[target, default: []].insert(chords)
            } else {
                state.noRepeat[target]?.remove(chords)
            }
        case .hold:
            state.holdBinds[target, default: [:]][chords[0]] = action
            // Without a plain bind, the same action runs when the key goes down.
            if state.binds[target]?[chords[0]] == nil || state.pressFromHold[target]?.contains(chords[0]) == true {
                state.binds[target, default: [:]][chords[0]] = action
                state.pressFromHold[target, default: []].insert(chords[0])
            }
        case .release:
            state.releaseBinds[target, default: [:]][chords[0]] = action
        case .longPress:
            state.longPressBinds[target, default: [:]][chords[0]] = action
            state.longPressTimeouts[target, default: [:]][chords[0]] = longPressTimeout
        }
        // The canonical text, so the label can read the chords back: `alt-h`, `ctrl-p>h`.
        let keys = chords.map(\.description).joined(separator: ">")
        if let previous = state.bindRecords.first(where: { $0.mode == target && $0.keys == keys && $0.trigger == trigger }), previous.source != source {
            state.overrides.append(BindOverride(mode: target, keys: keys, trigger: trigger, kept: source, replacedAction: previous.action))
        }
        state.bindRecords.removeAll { $0.mode == target && $0.keys == keys && $0.trigger == trigger }
        state.bindRecords.append(BindRecord(mode: target, keys: keys, trigger: trigger, action: action.recordText, options: options, source: source))
    }
}

private func nativeGesture(_ L: OpaquePointer?) -> Int32 {
    reply(L, loadingOnly: "wm.gesture") { state in
        let fields = try Fields(readValue(L, 1), owner: "wm.gesture", allowed: ["mods", "fingers", "zone", "direction", "threshold", "description"])
        let fingers = try fields.integer("fingers", min: 3)
        if let fingers, fingers > 4 { throw ConfigError(message: "wm.gesture: 'fingers' must be 3 or 4") }
        let mods = try fields.string("mods")
        let zone = try fields.choice("zone", GestureZone.allCases.map(\.rawValue)).flatMap(GestureZone.init(rawValue:)) ?? .anywhere
        if zone == .titleBar {
            guard mods == nil, fingers == nil else { throw ConfigError(message: "wm.gesture: a gesture with zone = \"title_bar\" takes no 'mods' and no 'fingers'") }
        } else {
            guard mods != nil || fingers != nil else {
                throw ConfigError(message: "wm.gesture: needs 'mods', for example mods = \"alt\", or 'fingers' (3 or 4)")
            }
        }
        var modifiers: Modifiers = []
        if let mods {
            do { modifiers = try parseModifiers(mods) } catch { throw ConfigError(message: "wm.gesture: 'mods' \(error)") }
        }
        guard let name = try fields.choice("direction", GestureDirection.allCases.map(\.rawValue)), let direction = GestureDirection(rawValue: name) else {
            throw ConfigError(message: "wm.gesture: needs a 'direction' (left, right, up or down; pinch-in or pinch-out with zone = \"title_bar\")")
        }
        if direction.isPinch, zone != .titleBar { throw ConfigError(message: "wm.gesture: 'direction' \(direction.rawValue) needs zone = \"title_bar\"") }
        let threshold = try fields.number("threshold", min: 10, max: 2000) ?? 100
        let action: BindAction
        switch lua_type(L, 2) {
        case LUA_TSTRING:
            let command = readString(L, 2) ?? ""
            guard !command.trimmingCharacters(in: .whitespaces).isEmpty else { throw ConfigError(message: "wm.gesture: 'command' must not be empty") }
            action = .command(command)
        case LUA_TFUNCTION:
            action = functionAction(L, at: 2, state)
        default:
            throw ConfigError(message: "wm.gesture: needs a 'command', a command string or a function")
        }
        let description = try fields.string("description")
        state.gestures.removeAll { $0.modifiers == modifiers && $0.fingers == fingers && $0.zone == zone && $0.direction == direction }
        let gesture = Gesture(modifiers: modifiers, fingers: fingers, zone: zone, direction: direction, action: action, threshold: threshold, description: description)
        state.gestures.append(gesture)
        // `wm list binds` shows it next to the keys.
        state.bindRecords.removeAll { $0.mode == "gesture" && $0.keys == gesture.label }
        state.bindRecords.append(gesture.bindRecord)
    }
}

private func nativeResetMode(_ L: OpaquePointer?) -> Int32 {
    reply(L, loadingOnly: "wm.mode") { state in
        let mode = readString(L, 1) ?? ""
        if mode == universalMode { throw ConfigError(message: "wm.mode: '*' is reserved for binds with universal = true") }
        if mode == "back" { throw ConfigError(message: "wm.mode: 'back' is reserved: `mode back` goes to the mode before") }
        let fields = try Fields(readValue(L, 2), owner: "wm.mode", allowed: ["once", "swallow", "timeout"])
        // `timeout` is in milliseconds, as in `wm.commands`.
        let options = ModeOptions(
            once: try fields.bool("once") ?? false, swallow: try fields.bool("swallow") ?? false,
            timeout: try fields.number("timeout", min: 100, max: 10_000).map { $0 / 1000 })
        state.modeOptions[mode] = options == ModeOptions() ? nil : options
        state.longPressTimeouts[mode] = nil
        state.binds[mode] = [:]
        state.sequences[mode] = nil
        state.releaseBinds[mode] = nil
        state.longPressBinds[mode] = nil
        state.holdBinds[mode] = nil
        state.pressFromHold[mode] = nil
        state.noRepeat[mode] = nil
        state.bindRecords.removeAll { $0.mode == mode }
    }
}

private func nativeRule(_ L: OpaquePointer?) -> Int32 {
    reply(L, loadingOnly: "wm.rule") { state in
        state.rules.append(try parseRule(readValue(L, 1), scripts: state.layoutNames))
    }
}

private func nativeWorkspace(_ L: OpaquePointer?) -> Int32 {
    reply(L, loadingOnly: "wm.workspace") { state in
        let name = readString(L, 1) ?? ""
        let rule = try parseWorkspaceRule(name: name, readValue(L, 2), scripts: state.layoutNames)
        state.workspaceRules[name] = rule
        state.workspaceLayouts[name] = rule.layout
    }
}

private func nativeLayout(_ L: OpaquePointer?) -> Int32 {
    reply(L, loadingOnly: "wm.layout") { state in
        let name = readString(L, 1) ?? ""
        guard name.range(of: "^[A-Za-z][A-Za-z0-9_-]*\\z", options: .regularExpression) != nil else {
            throw ConfigError(message: "wm.layout: a name has letters, digits, '-' and '_', and starts with a letter, not '\(name)'")
        }
        guard LayoutKind(rawValue: name) == nil else { throw ConfigError(message: "wm.layout '\(name)' has the name of a built-in layout") }
        guard state.settings.scriptLayouts[name] == nil else { throw ConfigError(message: "wm.layout '\(name)' is already defined") }
        lua_pushvalue(L, 2)
        state.settings.scriptLayouts[name] = state.functionID(ref: luaL_ref(L, registryIndex))
    }
}

private func nativeExpand(_ L: OpaquePointer?) -> Int32 {
    reply(L, loadingOnly: "wm.expand") { state in
        let spec = try readValue(L, 1)
        var function: Int?
        if lua_type(L, 2) == LUA_TFUNCTION {
            lua_pushvalue(L, 2)
            function = state.functionID(ref: luaL_ref(L, registryIndex))
        }
        state.expansions.append(try parseExpandMatch(spec, function: function))
    }
}

private func nativeInLayout(_ L: OpaquePointer?) -> Int32 {
    lua_pushboolean(L, owner(L).inLayout ? 1 : 0)
    return 1
}

private func nativeOn(_ L: OpaquePointer?) -> Int32 {
    reply(L) { state in
        var filter: [String: LuaValue] = [:]
        switch try readValue(L, 2) {
        case .nil: break
        case .table(let table):
            for (key, value) in table {
                switch value {
                case .string, .number, .bool: break
                default: throw ConfigError(message: "wm.on: filter '\(key)' must be a string, number or boolean")
                }
            }
            filter = table
        default:
            throw ConfigError(message: "wm.on: the filter must be a table of key = value")
        }
        let event = readString(L, 1) ?? ""
        if event == "idle" {
            // The idle time is read by wm, so it needs to know the thresholds before the config runs its handlers.
            guard filter.count == 1, case .number(let seconds)? = filter["seconds"], seconds.isFinite, (1...604_800).contains(seconds) else {
                throw ConfigError(message: "wm.on: 'idle' needs a filter { seconds = N } with N from 1 to 604800")
            }
            if !state.idleThresholds.contains(seconds) { state.idleThresholds.append(seconds) }
        }
        lua_pushvalue(L, 3)
        state.addHandler(event: event, filter: filter, ref: luaL_ref(L, registryIndex))
    }
}

private func nativeDispatch(_ L: OpaquePointer?) -> Int32 {
    let window = lua_type(L, 2) == LUA_TNUMBER ? UInt32(exactly: lua_tointegerx(L, 2, nil)) : nil
    let result = owner(L).bridge.dispatch(readString(L, 1) ?? "", window: window)
    if result.exitCode == 0 {
        lua_pushstring(L, result.stdout)
        return 1
    }
    lua_pushnil(L)
    lua_pushstring(L, result.stderr.isEmpty ? "command failed with exit code \(result.exitCode)" : result.stderr)
    return 2
}

private func nativeQuery(_ L: OpaquePointer?) -> Int32 {
    pushValue(L, owner(L).bridge.query(readString(L, 1) ?? ""))
    return 1
}

private func nativeExec(_ L: OpaquePointer?) -> Int32 {
    reply(L) { state in
        let command = readString(L, 1) ?? ""
        if let options = try parseExecOptions(readValue(L, 2), scripts: state.layoutNames) {
            state.bridge.exec(command, options: options)
        } else {
            state.bridge.exec(command)
        }
    }
}

/// The prelude checks the arguments of the next three. A config that is only checked starts nothing.
private func nativeEvery(_ L: OpaquePointer?) -> Int32 {
    let state = owner(L)
    state.lastTimer += 1
    let id = state.lastTimer
    if state.bridge.runsConfigEffects {
        lua_pushvalue(L, 2)
        let ref = luaL_ref(L, registryIndex)
        state.timerRefs[id] = ref
        state.host.startTimer(state.functionID(timer: id), interval: lua_tonumberx(L, 1, nil), ref: ref)
    }
    lua_pushinteger(L, lua_Integer(id))
    return 1
}

private func nativeCancel(_ L: OpaquePointer?) -> Int32 {
    let state = owner(L)
    let id = Int(lua_tointegerx(L, 1, nil))
    if let ref = state.timerRefs.removeValue(forKey: id) {
        state.host.cancelTimer(state.functionID(timer: id))
        luaL_unref(L, registryIndex, ref)
    }
    return 0
}

private func nativeSpawn(_ L: OpaquePointer?) -> Int32 {
    let state = owner(L)
    guard state.bridge.runsConfigEffects, let command = readString(L, 1) else { return 0 }
    lua_pushvalue(L, 2)
    state.host.spawn(command, generation: state.generation, ref: luaL_ref(L, registryIndex))
    return 0
}

private func nativeBarCheck(_ L: OpaquePointer?) -> Int32 {
    reply(L) { _ in
        let kind = readString(L, 1) ?? ""
        if kind == "bar" {
            _ = try parseBarSettings(readValue(L, 2))
        } else if let kind = BarNode.Kind(rawValue: kind) {
            _ = try parseBarProps(kind: kind, readValue(L, 2))
        } else {
            throw ConfigError(message: "wm.ui: there is no node '\(kind)'")
        }
    }
}

private func nativeBarCommit(_ L: OpaquePointer?) -> Int32 {
    reply(L) { state in
        state.bridge.updateBars(try parseBars(readValue(L, 1)), generation: state.generation)
    }
}

/// The text, or nil and the problem.
private func nativeDate(_ L: OpaquePointer?) -> Int32 {
    let date = lua_type(L, 2) == LUA_TNUMBER ? Date(timeIntervalSince1970: lua_tonumberx(L, 2, nil)) : Date()
    do {
        lua_pushstring(L, try DateFormat.render(readString(L, 1) ?? "", date: date))
        return 1
    } catch is DateFormat.InvalidTime {
        lua_pushnil(L)
        lua_pushstring(L, "wm.date: the time is not a date: it is a number of seconds from -8.64e12 to 8.64e12")
        return 2
    } catch let error as DateFormat.UnknownZone {
        lua_pushnil(L)
        lua_pushstring(L, "wm.date: there is no time zone '\(error.name)'; use GMT-5, UTC+5:30 or a name like America/New_York")
        return 2
    } catch {
        lua_pushnil(L)
        lua_pushstring(L, "wm.date: \(error)")
        return 2
    }
}

private func nativeLog(_ L: OpaquePointer?) -> Int32 {
    owner(L).bridge.log(readString(L, 1) ?? "")
    return 0
}

// MARK: - Value conversion

private func readString(_ L: OpaquePointer?, _ index: Int32) -> String? {
    var length = 0
    guard let bytes = lua_tolstring(L, index, &length) else { return nil }
    return String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
}

/// The list of cells at the top of the stack. The time limit of the function has ended, so only what `count` cells need is read,
/// however large the table is. Anything that is not a cell of four numbers becomes a value that `parseLayoutCells` refuses.
private func readCells(_ L: OpaquePointer?, count: Int) throws -> LuaValue {
    guard lua_type(L, -1) == LUA_TTABLE else { return .nil }
    let length = lua_rawlen(L, -1)
    if length == 0, count > 0 {
        lua_pushnil(L)
        // Named fields only, which is not a list.
        if lua_next(L, -2) != 0 { return .nil }
    }
    guard length == count else { throw ConfigError(message: "the function returned \(length) cells for \(count) windows") }
    return .array((0..<count).map { row in
        lua_rawgeti(L, -1, lua_Integer(row + 1))
        defer { lua_settop(L, -2) }
        guard lua_type(L, -1) == LUA_TTABLE else { return .nil }
        guard lua_rawlen(L, -1) == 4 else { return .array([]) }
        return .array((1...4).map { column in
            lua_rawgeti(L, -1, lua_Integer(column))
            defer { lua_settop(L, -2) }
            return lua_type(L, -1) == LUA_TNUMBER ? .number(lua_tonumberx(L, -1, nil)) : .nil
        })
    })
}

/// Converts the Lua value at `index` for settings and rules. A table with keys 1...n becomes an array.
/// Leaves extra values on the stack when it throws: call it only inside a native function.
private func readValue(_ L: OpaquePointer?, _ index: Int32, depth: Int = 0) throws -> LuaValue {
    let index = lua_absindex(L, index)
    switch lua_type(L, index) {
    case LUA_TNIL, LUA_TNONE:
        return .nil
    case LUA_TBOOLEAN:
        return .bool(lua_toboolean(L, index) != 0)
    case LUA_TNUMBER:
        return .number(lua_tonumberx(L, index, nil))
    case LUA_TSTRING:
        return .string(readString(L, index) ?? "")
    case LUA_TTABLE:
        guard depth < 16, lua_checkstack(L, 4) != 0 else { throw ConfigError(message: "table is nested too deeply") }
        var integerKeys: [Int: LuaValue] = [:]
        var named: [String: LuaValue] = [:]
        lua_pushnil(L)
        while lua_next(L, index) != 0 {
            let value = try readValue(L, -1, depth: depth + 1)
            switch lua_type(L, -2) {
            case LUA_TSTRING:
                named[readString(L, -2) ?? ""] = value
            case LUA_TNUMBER where lua_isinteger(L, -2) != 0:
                integerKeys[Int(lua_tointegerx(L, -2, nil))] = value
            default:
                throw ConfigError(message: "table keys must be strings or whole numbers")
            }
            lua_settop(L, -2)
        }
        guard named.isEmpty, !integerKeys.isEmpty, integerKeys.keys.min()! == 1, integerKeys.keys.max()! == integerKeys.count else {
            return .table(named.merging(integerKeys.map { (String($0.key), $0.value) }) { first, _ in first })
        }
        return .array((1...integerKeys.count).map { integerKeys[$0]! })
    default:
        let name = String(cString: lua_typename(L, lua_type(L, index)))
        throw ConfigError(message: "a \(name) value is not allowed here")
    }
}

private func pushValue(_ L: OpaquePointer?, _ value: LuaValue) {
    guard lua_checkstack(L, 4) != 0 else {
        lua_pushnil(L)
        return
    }
    switch value {
    case .nil:
        lua_pushnil(L)
    case .bool(let flag):
        lua_pushboolean(L, flag ? 1 : 0)
    case .number(let number):
        // Whole numbers become Lua integers so that `tostring(7)` is "7", not "7.0".
        if number == number.rounded(), abs(number) < 9e15 {
            lua_pushinteger(L, lua_Integer(number))
        } else {
            lua_pushnumber(L, number)
        }
    case .string(let text):
        lua_pushstring(L, text)
    case .array(let items):
        lua_createtable(L, Int32(items.count), 0)
        for (offset, item) in items.enumerated() {
            pushValue(L, item)
            lua_rawseti(L, -2, lua_Integer(offset + 1))
        }
    case .table(let table):
        lua_createtable(L, 0, Int32(table.count))
        for (key, item) in table {
            pushValue(L, item)
            lua_setfield(L, -2, key)
        }
    }
}

// MARK: - Time limit

private func now() -> Int64 { Int64(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) }

private func deadlinePassed(_ L: OpaquePointer?) -> Bool {
    lua_getfield(L, registryIndex, deadlineKey)
    let deadline = lua_tointegerx(L, -1, nil)
    lua_settop(L, -2)
    return now() > deadline
}

/// Count hook. After the deadline it fires on every instruction, so a script cannot catch the error
/// with `pcall` and keep looping. It holds no Swift objects because `lua_error` jumps out with longjmp.
private func timeoutHook(_ L: OpaquePointer?, _ debug: UnsafeMutablePointer<lua_Debug>?) {
    guard deadlinePassed(L) else { return }
    lua_sethook(L, timeoutHook, maskCount, 1)
    lua_getfield(L, registryIndex, timeoutKey)
    _ = lua_error(L)
}
