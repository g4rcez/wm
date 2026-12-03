/// The widgets of `bar:widget`, written with the public API, so a config can copy one and change it. It follows
/// `barPrelude`.
let barWidgets = #"""
wm.ui.widgets = {}
local widgets = wm.ui.widgets

local function merge(defaults, spec)
  local result = copy(defaults)
  for key, value in pairs(spec) do result[key] = value end
  return result
end

-- Takes the key that belongs to the widget out of the spec of its item.
local function take(spec, key, default)
  local rest = copy(spec)
  local value = rest[key]
  rest[key] = nil
  if value == nil then value = default end
  return value, rest
end

local function item(bar, name, defaults, spec)
  local id, rest = take(spec, "id", name)
  return bar:item(id, merge(defaults, rest))
end

local function pane(name) return "x-apple.systempreferences:" .. name end

local function activityMonitor() wm.exec("open -a 'Activity Monitor'") end

-- The parts of the popups of the widgets: a column of lines, a title, and a line that does something when clicked.
local function panel(children)
  local column = wm.ui.column({ spacing = 6, padding = 12, radius = 12, align = "start", min_width = 220 })
  for _, child in ipairs(children) do column:add(child) end
  return column
end

local function title(text) return wm.ui.text({ text = text, font_weight = "semibold" }) end

local function action(text, run, keepsOpen)
  return wm.ui.text({ text = text, padding = { 3, 0 }, closes = not keepsOpen, on_click = run })
end

local function settings(text, name) return action(text, function() wm.exec("open '" .. pane(name) .. "'") end) end

-- A click on the real icon of the menu bar: the first of `ids` that macOS shows, else `fallback` opens. While the menu bar
-- of macOS is hidden, its menu opens under the node that was clicked.
local function press(e, ids, fallback)
  wm.dispatch("bar press " .. ids .. (e.x and (" --at " .. math.floor(e.x)) or "") .. " --button " .. (e.button == "right" and "right" or "left")
    .. (fallback and (" " .. fallback) or ""))
end

-- The icons of the states of a widget: the defaults, with those of `icons` in the spec in their place.
local function iconsOf(spec, defaults)
  local given, rest = take(spec, "icons", {})
  expect(type(given) == "table", "bar:widget: 'icons' must be a table of state = icon")
  for state in pairs(given) do
    expect(defaults[state] ~= nil, "bar:widget: there is no icon state '" .. tostring(state) .. "'; the states are listed in the docs")
  end
  return merge(defaults, given), rest
end

-- The Apple menu of the menu bar, at the pointer.
function widgets.apple(bar, spec)
  return item(bar, "apple", {
    icon = "sf:apple.logo",
    on_click = function() wm.dispatch("menu apple") end,
  }, spec)
end

-- The day of the month as its icon (unless the spec gives an icon) and the time in `format`, as in date-fns, where
-- `HH:mm@GMT-5` is the time at another zone (see wm.date). A format with `%` is one of os.date. A click opens the calendar
-- under it; `calendar = false` opens Notification Center, as the clock of the menu bar does.
function widgets.clock(bar, spec)
  local format, rest = take(spec, "format", "HH:mm")
  local calendar
  calendar, rest = take(rest, "calendar", true)
  expect(type(format) == "string", "bar:widget('clock'): 'format' must be a string, like 'HH:mm | HH:mm@GMT-5'")
  local legacy = format:find("%", 1, true) ~= nil
  local ok, problem = pcall(wm.date, format)
  expect(legacy or ok, "bar:widget('clock'): " .. tostring(problem))
  local dayIcon = rest.icon == nil
  return item(bar, "clock", {
    update = 1,
    script = function(self)
      local now = os.time()
      self:set({
        icon = dayIcon and ("sf:" .. tonumber(os.date("%d", now)) .. ".square") or nil,
        label = legacy and os.date(format, now) or wm.date(format, now),
      })
    end,
    on_click = function(e)
      if not calendar then return press(e, "com.apple.menuextra.clock") end
      local f = math.floor
      wm.dispatch(e.x and e.y and e.w and e.h and string.format("calendar --at %d %d %d %d", f(e.x), f(e.y), f(e.w), f(e.h)) or "calendar")
    end,
  }, rest)
end

function widgets.front_app(bar, spec)
  return item(bar, "front_app", {
    events = { "front_app_changed", "window_focus", "config_reloaded" },
    -- All the menus of the app, for a bar that takes the place of the menu bar.
    on_click = function() wm.dispatch("menu") end,
    script = function(self)
      local window = wm.query("focused")
      self:set({ label = window and window.app_name or "" })
    end,
  }, spec)
end

-- A button that opens the theme picker.
function widgets.theme(bar, spec)
  return item(bar, "theme", { icon = "sf:paintpalette", on_click = function() wm.dispatch("theme pick") end }, spec)
end

-- A click on the clock of the menu bar, which opens Notification Center.
function widgets.notifications(bar, spec)
  return item(bar, "notifications", {
    icon = "sf:clock",
    on_click = function(e) press(e, "com.apple.menuextra.clock") end,
  }, spec)
end

function widgets.battery(bar, spec)
  local icons, rest = iconsOf(spec, {
    charging = "sf:battery.100percent.bolt", full = "sf:battery.100percent", high = "sf:battery.75percent",
    half = "sf:battery.50percent", low = "sf:battery.25percent", empty = "sf:battery.0percent",
  })
  local native
  native, rest = take(rest, "native", true)
  local level, source, remaining, saver = wm.ui.text({}), wm.ui.text({}), wm.ui.text({}), wm.ui.text({})
  local popup = not native and panel({ title("Battery"), level, source, remaining, saver, settings("Battery Settings…", "com.apple.Battery-Settings.extension") }) or nil
  return item(bar, "battery", {
    command = "pmset -g batt; pmset -g | grep -i lowpowermode", update = 60, events = { "system_woke" }, popup = popup,
    on_click = native and function(e) press(e, "com.apple.menuextra.battery", pane("com.apple.Battery-Settings.extension")) end or nil,
    script = function(self, output)
      local percent = tonumber(output:match("(%d+)%%"))
      if not percent then return self:set({ hidden = true }) end
      local plugged = output:find("AC Power", 1, true) ~= nil
      local names = { [0] = "empty", [25] = "low", [50] = "half", [75] = "high", [100] = "full" }
      local icon = plugged and icons.charging or icons[names[math.floor((percent + 12) / 25) * 25]]
      self:set({ hidden = false, icon = icon, label = percent .. "%" })
      local state = output:match("%d+%%; ([%w ]+);") or ""
      local time = output:match("(%d+:%d+) remaining")
      level:set({ text = percent .. "%" .. (state ~= "" and (", " .. state) or "") })
      source:set({ text = "Power Source: " .. (plugged and "Power Adapter" or "Battery") })
      remaining:set({ text = time and time ~= "0:00" and (time .. " remaining") or "", hidden = not time or time == "0:00" })
      saver:set({ text = "Low Power Mode: " .. (output:match("lowpowermode%s+1") and "On" or "Off") })
    end,
  }, rest)
end

function widgets.volume(bar, spec)
  local icons, rest = iconsOf(spec, {
    muted = "sf:speaker.slash.fill", low = "sf:speaker.wave.1.fill", medium = "sf:speaker.wave.2.fill", high = "sf:speaker.wave.3.fill",
  })
  local native
  native, rest = take(rest, "native", true)
  local slider = wm.ui.slider({ width = 196, on_change = function(e) wm.dispatch("volume " .. e.value) end })
  local mute = action("Mute", function() wm.dispatch("volume toggle") end, true)
  local popup = not native and panel({ title("Sound"), slider, mute, settings("Sound Settings…", "com.apple.Sound-Settings.extension") }) or nil
  return item(bar, "volume", {
    events = { "volume_changed", "config_reloaded" }, popup = popup,
    script = function(self, event)
      local state = event and event.volume and event or wm.query("volume")
      if not state then return self:set({ hidden = true }) end
      local muted = state.muted or state.volume == 0
      local icon = muted and icons.muted or (state.volume < 34 and icons.low or state.volume < 67 and icons.medium or icons.high)
      self:set({ hidden = false, icon = icon, label = state.volume .. "%" })
      slider:set({ value = state.volume })
      mute:set({ text = state.muted and "Unmute" or "Mute" })
    end,
    -- A left click opens the Sound menu of the menu bar (Control Center when the menu bar has no Sound icon), or the
    -- popup with `native = false`. A right click mutes.
    on_click = function(e)
      if e.button == "right" then return wm.dispatch("volume toggle") end
      if native then press(e, "com.apple.menuextra.sound com.apple.menuextra.controlcenter") end
    end,
    on_scroll = function(e) wm.press(e.delta > 0 and "volume_up" or "volume_down") end,
  }, rest)
end

-- macOS gives the name of the network only to apps with the Location permission, so the popup may show the address instead.
function widgets.wifi(bar, spec)
  local interface, rest = take(spec, "interface", "en0")
  expect(type(interface) == "string" and interface:match("^%w+$") ~= nil, "bar:widget('wifi'): 'interface' is a name like 'en0'")
  local icons
  icons, rest = iconsOf(rest, { connected = "sf:wifi", disconnected = "sf:wifi.exclamationmark", off = "sf:wifi.slash" })
  local node
  local network = wm.ui.text({})
  local power = action("Turn Wi-Fi Off", function() end, true)
  local native
  native, rest = take(rest, "native", true)
  local popup = not native and panel({ title("Wi-Fi"), network, power, settings("Wi-Fi Settings…", "com.apple.wifi-settings-extension") }) or nil
  node = item(bar, "wifi", {
    on_click = native and function(e) press(e, "com.apple.menuextra.wifi", pane("com.apple.wifi-settings-extension")) end or nil,
    command = "networksetup -getairportpower " .. interface .. "; echo; ipconfig getifaddr " .. interface
      .. "; echo; ipconfig getsummary " .. interface .. " | awk -F ' SSID : ' '/ SSID : / { print $2 }'",
    update = 10, events = { "system_woke" }, popup = popup,
    script = function(self, output)
      local on = output:match("Power %b(): (%a+)") ~= "Off"
      local address = output:match("(%d+%.%d+%.%d+%.%d+)")
      local name
      for line in output:gmatch("[^\n]+") do
        if not line:find("Power", 1, true) and not line:match("^[%d%.]+$") and line ~= "<redacted>" then name = line end
      end
      self:set({ icon = not on and icons.off or address and icons.connected or icons.disconnected })
      network:set({ text = not on and "Off" or name or (address and ("Connected, " .. address)) or "Not connected" })
      power:set({
        text = on and "Turn Wi-Fi Off" or "Turn Wi-Fi On",
        on_click = function()
          wm.spawn("networksetup -setairportpower " .. interface .. (on and " off" or " on"), function() node.refresh() end)
        end,
      })
    end,
  }, rest)
  return node
end

function widgets.cpu(bar, spec)
  return item(bar, "cpu", {
    icon = "sf:cpu", update = 5, on_click = activityMonitor,
    command = [[LC_ALL=C ps -A -o %cpu= | awk -v n="$(sysctl -n hw.ncpu)" '{ s += $1 } END { printf "%d%%", s / n }']],
  }, spec)
end

function widgets.memory(bar, spec)
  return item(bar, "memory", {
    icon = "sf:memorychip", update = 10, on_click = activityMonitor,
    command = [[LC_ALL=C memory_pressure | awk '/free percentage/ { print (100 - ($NF + 0)) "%" }']],
  }, spec)
end

-- Spotify or Music. The first time, macOS asks whether wm may control the player.
function widgets.now_playing(bar, spec)
  local script = [[for app in Spotify Music; do pgrep -xq "$app" || continue
osascript -e "tell application \"$app\" to if player state is playing then return (artist of current track) & \" - \" & (name of current track)"
break; done]]
  return item(bar, "now_playing", {
    icon = "sf:music.note", max_width = 260, update = 5, command = script,
    script = function(self, output) self:set({ hidden = output == "", label = output }) end,
    on_click = function() wm.press("play") end,
  }, spec)
end

-- The text of the menu bar icon of wm, which a bar over the menu bar of macOS hides: the workspaces as `wm.config
-- { menubar }` writes them, a binding mode or "...". A click opens the menu of that icon. `active` is the look of the
-- piece on a background.
function widgets.indicator(bar, spec)
  local active, rest = take(spec, "active", {})
  local accent = wm.theme and wm.theme.accent or "#fab387"
  active = merge({
    padding = { 2, 6 }, radius = 7, background = accent .. "26", color = accent, border_color = accent, border_width = 1,
  }, active)
  local box = bar:add(wm.ui.box(merge({ id = "indicator", spacing = 0, on_click = function() wm.dispatch("menu wm") end }, rest)))
  local function draw()
    box:clear()
    for _, segment in ipairs(wm.query("menubar") or {}) do
      local look = segment.current and copy(active) or {}
      look.text = segment.text
      box:add(wm.ui.text(look))
    end
  end
  wm.on("menubar_changed", draw)
  wm.on("config_reloaded", draw)
  draw()
  return box
end

-- Each workspace with the icons of its windows: those that have windows, the one in focus and those of `always`. `active`
-- is the look of the one in focus.
function widgets.workspaces(bar, spec)
  local active, rest = take(spec, "active", {})
  local always
  always, rest = take(rest, "always", {})
  local accent = wm.theme and wm.theme.accent or "#fab387"
  local focused = (wm.theme and wm.theme.foreground or "#ffffff") .. "33"
  active = merge({ background = accent .. "26", color = accent, border_color = accent, border_width = 1 }, active)
  local box = bar:add(wm.ui.box(merge({ id = "workspaces", spacing = 4 }, rest)))

  local function icon(window)
    local look = {
      padding = 1, radius = 5, background = window.focused and focused or nil, drag = window.id,
      on_click = function() wm.dispatch("focus window " .. window.id) end,
    }
    if window.app and window.app ~= "" then
      look.app = window.app
      return wm.ui.icon(look)
    end
    -- A program without a bundle has no icon to look up.
    look.text = (window.app_name or ""):match(utf8.charpattern) or "?"
    return wm.ui.text(look)
  end

  local function draw()
    local windows, byId = wm.query("windows") or {}, {}
    for _, window in ipairs(windows) do byId[window.id] = window end
    local monitor = wm.query("monitor")
    local current = monitor and monitor.workspace
    local names, shown = {}, {}
    local function show(name)
      if not shown[name] and name ~= "special" and not name:match("^special:") then
        shown[name] = {}
        names[#names + 1] = name
      end
    end
    for _, name in ipairs(always) do show(tostring(name)) end
    if current then show(current) end
    for _, window in ipairs(windows) do show(window.workspace) end
    -- The windows in the order of the layout, then those that the layout does not hold (floating ones).
    local placed = {}
    local function place(window)
      if window and not placed[window.id] and shown[window.workspace] then
        placed[window.id] = true
        table.insert(shown[window.workspace], window)
      end
    end
    for _, workspace in ipairs(wm.query("workspaces") or {}) do
      for _, id in ipairs(workspace.windows or {}) do place(byId[id]) end
    end
    for _, window in ipairs(windows) do place(window) end
    table.sort(names, function(a, b)
      local x, y = tonumber(a), tonumber(b)
      if x and y then return x < y end
      if x or y then return x ~= nil end
      return a < b
    end)
    box:clear()
    for _, name in ipairs(names) do
      local look = name == current and active or {}
      local group = {
        spacing = 3, padding = { 2, 6 }, radius = 7, background = look.background, color = look.color,
        border_color = look.border_color, border_width = look.border_width,
        on_click = function() wm.dispatch('workspace "' .. name .. '"') end,
        -- An icon dropped here sends its window; the view stays where it is.
        on_drop = function(e)
          wm.dispatch('window send workspace "' .. name .. '" --stay', { window = tonumber(e.data) })
        end,
        wm.ui.text({ text = name }),
      }
      for _, window in ipairs(shown[name]) do group[#group + 1] = icon(window) end
      box:add(wm.ui.box(group))
    end
  end
  for _, event in ipairs({ "workspace_changed", "monitor_changed", "window_open", "window_close", "window_moved", "window_focus", "displays_changed", "config_reloaded" }) do
    wm.on(event, draw)
  end
  draw()
  return box
end

-- The icons of the menu bar. A click presses the real one. `only` and `exclude` list apps (name or bundle id) or icon
-- names, as `wm.query("tray")` gives them. The icons that `inline` names (all without it) stay in the bar, `limit` (5) of
-- them at most; the others go to a panel behind one button. `collapsed` puts all of them there. Cmd or Alt and a drag moves
-- an icon: to another place, into the panel or out of it. The order is kept in `order_file`.
function widgets.tray(bar, spec)
  local only, rest = take(spec, "only")
  local exclude, collapsed, inline, limit, file
  exclude, rest = take(rest, "exclude", {})
  collapsed, rest = take(rest, "collapsed", false)
  inline, rest = take(rest, "inline")
  limit, rest = take(rest, "limit", 5)
  local icons
  icons, rest = take(rest, "icons", {})
  expect(type(icons) == "table", "bar:tray: 'icons' must be a table of app or icon name = icon")
  expect(inline == nil or type(inline) == "table", "bar:tray: 'inline' must be a list of apps or icon names")
  expect(type(limit) == "number" and limit >= 0 and limit == math.floor(limit), "bar:tray: 'limit' must be a whole number")
  local id = rest.id or "tray"
  local state = os.getenv("XDG_STATE_HOME")
  if state == nil or state == "" then state = (os.getenv("HOME") or "") .. "/.local/state" end
  file, rest = take(rest, "order_file", state .. "/wm/" .. id .. "-order.txt")
  expect(type(file) == "string", "bar:tray: 'order_file' must be a path")

  -- The saved places: id = { side = "bar" or "panel", index = n }. The file has the ids of the bar, a line "|", then
  -- those of the panel.
  local saved = {}
  local handle = io.open(file, "r")
  if handle then
    local side, count = "bar", 0
    for line in handle:lines() do
      if line == "|" then
        side, count = "panel", 0
      elseif line ~= "" then
        count = count + 1
        saved[line] = { side = side, index = count }
      end
    end
    handle:close()
  end

  local outside, inside, shown, draw = {}, {}, nil, nil
  local function move(dragged, target, after)
    local all = {}
    for _, list in ipairs({ outside, inside }) do
      for _, extra in ipairs(list) do all[#all + 1] = extra.id end
    end
    local bar, panel = {}, {}
    for _, extra in ipairs(outside) do if extra.id ~= dragged then bar[#bar + 1] = extra.id end end
    for _, extra in ipairs(inside) do if extra.id ~= dragged then panel[#panel + 1] = extra.id end end
    -- A drop of something that is not an icon of this tray, or on the icon itself, changes nothing.
    local known = false
    for _, value in ipairs(all) do known = known or value == dragged end
    if not known or dragged == target then return end
    if target == "bar" then
      -- In a full bar it takes the last place, and the icon that was there goes to the panel.
      table.insert(bar, math.max(1, math.min(#bar + 1, limit)), dragged)
    elseif target == "panel" then
      panel[#panel + 1] = dragged
    else
      local placed = false
      for _, list in ipairs({ bar, panel }) do
        for index, value in ipairs(list) do
          if not placed and value == target then
            table.insert(list, after and index + 1 or index, dragged)
            placed = true
          end
        end
      end
      if not placed then return end
    end
    -- The file says what shows: what no longer fits goes to the panel.
    while #bar > limit do table.insert(panel, 1, table.remove(bar)) end
    saved = {}
    for index, value in ipairs(bar) do saved[value] = { side = "bar", index = index } end
    for index, value in ipairs(panel) do saved[value] = { side = "panel", index = index } end
    local out = io.open(file, "w")
    if out then
      out:write(table.concat(bar, "\n"), "\n|\n", table.concat(panel, "\n"), "\n")
      out:close()
    else
      wm.log("bar:tray: cannot write " .. file)
    end
    shown = nil
    draw()
  end

  -- The button goes first, so it stays at the left of the icons.
  local panel = wm.ui.column({ spacing = 4, padding = 6, radius = 8, on_drop = function(e) move(e.data, "panel") end })
  local button = bar:item(id .. "_more", {
    icon = "sf:chevron.down", popup = panel, hidden = true, on_drop = function(e) move(e.data, "panel") end,
  })
  local box = bar:add(wm.ui.box(merge({ id = "tray", spacing = 0, on_drop = function(e) move(e.data, "bar") end }, rest)))
  local function listed(list, extra)
    for _, wanted in ipairs(list) do
      local text = tostring(wanted):lower()
      for _, value in ipairs({ extra.app, extra.app_name, extra.name }) do
        if value:lower() == text then return true end
      end
    end
    return false
  end
  -- An icon of your own in place of the picture: `icons = { Raycast = "sf:bolt" }` (an app, a bundle id or an icon name).
  local function own(extra)
    for key, icon in pairs(icons) do
      if listed({ key }, extra) then return icon end
    end
  end
  local function alias(extra)
    local quote = extra.id:find("'", 1, true) and '"' or "'"
    local look = {
      drag = extra.id, drag_mods = { "cmd", "alt" },
      on_click = function(e) press(e, quote .. extra.id .. quote) end,
      on_drop = function(e) move(e.data, extra.id, e.after) end,
    }
    local icon = own(extra)
    if not icon then
      look.item = extra.id
      return wm.ui.alias(look)
    end
    local symbol = icon:match("^sf:(.+)$")
    look.symbol, look.text, look.padding = symbol, not symbol and icon or nil, { 0, 7 }
    return wm.ui.icon(look)
  end
  draw = function()
    local placed = { bar = {}, panel = {} }
    outside, inside = {}, {}
    for _, extra in ipairs(wm.query("tray") or {}) do
      if (only == nil or listed(only, extra)) and not listed(exclude, extra) then
        local place = saved[extra.id]
        if place then
          table.insert(placed[place.side], extra)
        else
          -- `limit` counts the icons that no drag has placed.
          local stays = not collapsed and (inline == nil or listed(inline, extra)) and #outside < limit
          table.insert(stays and outside or inside, extra)
        end
      end
    end
    -- The icons that a drag placed come first, in their order; new ones follow, in the order of the menu bar.
    for side, list in pairs({ bar = outside, panel = inside }) do
      table.sort(placed[side], function(a, b) return saved[a.id].index < saved[b.id].index end)
      for index, extra in ipairs(placed[side]) do table.insert(list, index, extra) end
    end
    -- The bar never has more than `limit`, whatever the saved places say.
    while #outside > limit do table.insert(inside, 1, table.remove(outside)) end
    local ids = {}
    for _, extra in ipairs(outside) do ids[#ids + 1] = extra.id end
    ids[#ids + 1] = "|"
    for _, extra in ipairs(inside) do ids[#ids + 1] = extra.id end
    local signature = table.concat(ids, "\n")
    if signature == shown then return end
    shown = signature
    box:clear()
    for _, extra in ipairs(outside) do box:add(alias(extra)) end
    panel:clear()
    local row
    for index, extra in ipairs(inside) do
      if index % 5 == 1 then row = panel:add(wm.ui.row({})) end
      row:add(alias(extra))
    end
    button:set({ hidden = #inside == 0 })
  end
  for _, event in ipairs({ "app_launched", "app_terminated", "system_woke", "config_reloaded" }) do wm.on(event, draw) end
  wm.every(30, draw)
  -- Not now: the first listing can take more than a second, too much of the time that the config file has to load.
  return box
end

function Bar:tray(spec) return self:widget("tray", spec) end

function Bar:widget(name, spec)
  spec = spec or {}
  expect(widgets[name] ~= nil, "bar:widget: there is no widget named '" .. tostring(name) .. "'")
  expect(type(spec) == "table", "bar:widget expects a table as its 2nd argument")
  return widgets[name](self, spec)
end
"""#
