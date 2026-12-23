/// `wm.bar` and `wm.ui`. It is the end of the prelude, so it sees `wm`, `native`, `expect` and `done`.
let barPrelude = #"""
local bars, byKey, byId = {}, {}, {}
local lastKey, dirty = 0, true
local lists = { "start", "center", "end" }
local handlerNames = { on_click = "click", on_scroll = "scroll", on_hover = "hover", on_drop = "drop", on_change = "change" }

local function copy(source)
  local result = {}
  for key, value in pairs(source) do result[key] = value end
  return result
end

local Node = {}
Node.__index = Node

local function isNode(value) return getmetatable(value) == Node end

local function register(node)
  local id = node.id
  if id ~= nil then
    assert(byId[id] == nil or byId[id] == node, "wm.ui: there is already a node with the id '" .. tostring(id) .. "'")
    byId[id] = node
  end
  byKey[node.key] = node
  for _, child in ipairs(node.children) do register(child) end
  if node.popup then register(node.popup) end
end

local function unregister(node)
  byKey[node.key] = nil
  if node.id ~= nil and byId[node.id] == node then byId[node.id] = nil end
  for _, child in ipairs(node.children) do unregister(child) end
  if node.popup then unregister(node.popup) end
end

-- `level` is how far the user's call is from here, for the position in the error.
local function newNode(kind, spec, level)
  if type(spec) ~= "table" then error("wm.ui." .. kind .. " expects a table", level) end
  lastKey = lastKey + 1
  local node = setmetatable({ kind = kind, key = lastKey, props = {}, handlers = {}, children = {} }, Node)
  for name, value in pairs(spec) do
    if type(name) ~= "number" then
      if handlerNames[name] then
        if type(value) ~= "function" then error("wm.ui." .. kind .. ": '" .. name .. "' must be a function", level) end
        node.handlers[handlerNames[name]] = value
      elseif name == "id" then
        if type(value) ~= "string" or value == "" then error("wm.ui." .. kind .. ": 'id' must be a string", level) end
        node.id = value
      elseif name == "popup" then
        if not isNode(value) then error("wm.ui." .. kind .. ": 'popup' must be a node, like wm.ui.column { ... }", level) end
        node.popup = value
      else
        node.props[name] = value
      end
    end
  end
  local ok, message = native.bar_check(kind, node.props)
  if not ok then error(message, level) end
  for index, child in ipairs(spec) do
    if not isNode(child) then error("wm.ui." .. kind .. ": child " .. index .. " is not a node", level) end
    node.children[index] = child
  end
  return node
end

function Node:set(props)
  notInLayout("set")
  if self.parts then return self:setItem(props) end
  expect(type(props) == "table", "set expects a table")
  local merged = copy(self.props)
  local handlers = {}
  for name, value in pairs(props) do
    if handlerNames[name] then
      expect(type(value) == "function", "'" .. name .. "' must be a function")
      handlers[handlerNames[name]] = value
    else
      merged[name] = value
    end
  end
  done(native.bar_check(self.kind, merged))
  self.props = merged
  for name, value in pairs(handlers) do self.handlers[name] = value end
  dirty = true
end

function Node:add(child)
  notInLayout("add")
  expect(isNode(child), "add expects a node")
  self.children[#self.children + 1] = child
  if byKey[self.key] then register(child) end
  dirty = true
  return child
end

function Node:clear()
  notInLayout("clear")
  for _, child in ipairs(self.children) do unregister(child) end
  self.children = {}
  dirty = true
end

function Node:remove()
  notInLayout("remove")
  local function drop(list)
    for index, node in ipairs(list) do
      if node == self then
        table.remove(list, index)
        return true
      end
      if drop(node.children) then return true end
      if node.popup == self then
        node.popup = nil
        return true
      end
      if node.popup and drop(node.popup.children) then return true end
    end
    return false
  end
  for _, bar in ipairs(bars) do
    for _, name in ipairs(lists) do
      if drop(bar.lists[name]) then
        unregister(self)
        dirty = true
        return
      end
    end
  end
end

wm.ui = {}
for _, kind in ipairs({ "row", "column", "box", "text", "icon", "image", "spacer", "alias", "slider" }) do
  wm.ui[kind] = function(spec) return newNode(kind, spec or {}, 3) end
end
function wm.ui.find(id) return byId[id] end

-- An item is a box with an icon and a label, as in sketchybar. `icon = "sf:name"` is an SF Symbol, other text is shown as it is.
local function iconProps(icon, color)
  local symbol = type(icon) == "string" and icon:match("^sf:(.+)$")
  return { symbol = symbol or nil, text = not symbol and icon or "", color = color }
end

function Node:setItem(props)
  expect(type(props) == "table", "set expects a table")
  local own, state = {}, copy(self.item)
  for name, value in pairs(props) do
    if name == "icon" or name == "label" or name == "icon_color" or name == "label_color" then
      state[name] = value
    else
      own[name] = value
    end
  end
  local iconSpec, labelSpec = iconProps(state.icon, state.icon_color), { text = state.label or "", color = state.label_color }
  done(native.bar_check("icon", iconSpec))
  done(native.bar_check("text", labelSpec))
  local merged = copy(self.props)
  local handlers = {}
  for name, value in pairs(own) do
    if handlerNames[name] then
      expect(type(value) == "function", "'" .. name .. "' must be a function")
      handlers[handlerNames[name]] = value
    else
      merged[name] = value
    end
  end
  done(native.bar_check("box", merged))
  self.props, self.item = merged, state
  self.parts[1].props, self.parts[2].props = iconSpec, labelSpec
  for name, value in pairs(handlers) do self.handlers[name] = value end
  dirty = true
end

local Bar = {}
Bar.__index = Bar

-- `bar:left(function() ... end)`: what the function adds to the bar goes to that group. Outside, it goes to the left.
for name, list in pairs({ left = "start", top = "start", center = "center", right = "end", bottom = "end" }) do
  Bar[name] = function(self, build)
    expect(type(build) == "function", "bar:" .. name .. " expects a function")
    local before = self.target
    self.target = list
    local ok, message = pcall(build)
    self.target = before
    if not ok then error(message, 0) end
  end
end

function Bar:add(node, extra)
  notInLayout("bar:add")
  expect(isNode(node), "bar:add expects a node, like wm.ui.row { ... }")
  expect(extra == nil, "bar:add takes one node; choose the group with bar:left, bar:center or bar:right")
  register(node)
  table.insert(self.lists[self.target], node)
  dirty = true
  return node
end

local itemOnly = { "icon", "label", "icon_color", "label_color", "update", "script", "command", "events" }

function Bar:item(id, spec)
  spec = spec or {}
  expect(type(id) == "string" and id ~= "", "bar:item expects an id")
  expect(type(spec) == "table", "bar:item expects a table as its 2nd argument")
  expect(byId[id] == nil, "bar:item: there is already a node with the id '" .. tostring(id) .. "'")
  expect(spec.script == nil or type(spec.script) == "function", "bar:item: 'script' must be a function")
  expect(spec.command == nil or type(spec.command) == "string", "bar:item: 'command' must be a string")
  expect(spec.update == nil or (type(spec.update) == "number" and spec.update >= 0.1 and spec.update <= 86400),
    "bar:item: 'update' must be a number of seconds from 0.1 to 86400")
  expect(spec.update == nil or spec.script or spec.command, "bar:item: 'update' needs a 'script' or a 'command'")
  expect(spec.events == nil or type(spec.events) == "table", "bar:item: 'events' must be a list of event names")
  local boxSpec = copy(spec)
  for _, name in ipairs(itemOnly) do boxSpec[name] = nil end
  boxSpec.id = id
  if boxSpec.spacing == nil then boxSpec.spacing = 4 end
  -- Every item has the same room at its sides, so the gaps between items are equal.
  if boxSpec.padding == nil then boxSpec.padding = { 0, 6 } end
  local item = newNode("box", boxSpec, 3)
  item.parts = { newNode("icon", {}, 3), newNode("text", {}, 3) }
  item.children = { item.parts[1], item.parts[2] }
  item.item = {}
  item:setItem({ icon = spec.icon, label = spec.label, icon_color = spec.icon_color, label_color = spec.label_color })
  self:add(item)

  -- `script(item, payload)` runs now, every `update` seconds and on each of `events`. With a `command`, the command runs
  -- first and the script gets its output; without a script, the output is the label.
  if not (spec.script or spec.command) then
    item.refresh = function() end
    return item
  end
  local running = false
  local function run(payload)
    if not spec.command then return spec.script(item, payload) end
    if running then return end
    wm.spawn(spec.command, function(output, status)
      running = false
      item.output = output:gsub("%s+$", "")
      if spec.script then
        spec.script(item, item.output, status)
      else
        item:set({ label = item.output })
      end
    end)
    -- After the call, which can fail. The function above runs later.
    running = true
  end
  -- `item:refresh()` runs the script (and the command) now.
  item.refresh = function() run() end
  if spec.update then wm.every(spec.update, function() run() end) end
  for _, event in ipairs(spec.events or {}) do wm.on(event, run) end
  run()
  return item
end

function wm.bar(spec)
  expect(not configLoaded, "wm.bar can only be called while the config file loads")
  spec = spec or {}
  expect(type(spec) == "table", "wm.bar expects a table")
  done(native.bar_check("bar", spec))
  local settings = copy(spec)
  -- The colors of the theme, under those of the config. Glass keeps the colors of macOS.
  if wm.theme and not settings.material then
    if settings.background == nil then
      -- A blur shows only through a see-through color.
      local blurred = type(settings.blur) == "number" and settings.blur > 0
      settings.background = wm.theme.background .. (blurred and "99" or "")
    end
    if settings.color == nil then settings.color = wm.theme.foreground end
  end
  local bar = setmetatable({ settings = settings, target = "start", lists = { start = {}, center = {}, ["end"] = {} } }, Bar)
  bars[#bars + 1] = bar
  dirty = true
  return bar
end

local function snapshot(node)
  local events, children = {}, {}
  for name in pairs(node.handlers) do events[#events + 1] = name end
  for index, child in ipairs(node.children) do children[index] = snapshot(child) end
  -- A node that opens a popup takes clicks, with or without a handler.
  if node.popup and not node.handlers.click then events[#events + 1] = "click" end
  local popup = node.popup and snapshot(node.popup)
  return { kind = node.kind, key = node.key, events = events, props = node.props, children = children, popup = popup }
end

-- The app calls the next three.
function wm.ui._flush()
  if not dirty then return end
  dirty = false
  local list = {}
  for index, bar in ipairs(bars) do
    local entry = { settings = bar.settings }
    for _, name in ipairs(lists) do
      local nodes = {}
      for position, node in ipairs(bar.lists[name]) do nodes[position] = snapshot(node) end
      entry[name] = nodes
    end
    list[index] = entry
  end
  done(native.bar_commit(list))
end

function wm.ui._event(key, name, payload)
  local node = byKey[key]
  local handler = node and node.handlers[name]
  if handler then handler(payload, node) end
end

function wm.ui._set(id, props)
  local node = byId[id]
  if not node then error("there is no bar node with the id '" .. id .. "'", 0) end
  node:set(props)
end
"""#
