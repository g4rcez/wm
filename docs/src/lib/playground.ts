/**
 * The data of the playground: the choices a visitor makes, the ready examples, and the Lua that they become.
 * `scripts/check-playground.ts` loads every example into `wm config check`, so Node must run this file as it is.
 */

export type Layout = "tiling" | "scrolling" | "master" | "monocle" | "grid" | "floating";
export type Look = "solid" | "blur" | "glass" | "clear" | "islands";
export type Group = "left" | "center" | "right";

export interface Widget {
  name: string;
  /** `clock`: the format. `tray`: names to leave out. `workspaces`: those that always show. `custom`: the shell command. */
  value?: string;
  /** `custom`: the SF Symbol. */
  icon?: string;
  /** `custom`: seconds between runs. `tray`: the most icons in the bar, 5 when empty. */
  number?: number;
}

export interface State {
  layout: Layout;
  wrapFocus: boolean;
  startAtLogin: boolean;
  maxWorkspaces: number;
  focusFollowsMouse: boolean;
  mouseFollowsFocus: boolean;
  pointerFollowsMonitor: boolean;
  gaps: { inner: number; outer: number; smart: boolean };
  animations: { enabled: boolean; fps: number; workspaces: boolean; overlays: boolean };
  border: { enabled: boolean; width: number; color: string };
  appearance: { style: "native" | "hud"; theme: "system" | "light" | "dark"; density: "compact" | "comfortable" | "spacious" };
  rememberFloating: boolean;
  swallow: boolean;
  trackpadFingers: 3 | 4;
  mod: "alt" | "ctrl-alt" | "cmd-ctrl";
  capslockHyper: boolean;
  keys: { focus: boolean; workspaces: boolean; windows: boolean; tools: boolean; scratchpad: boolean };
  layers: { windows: boolean; arrange: boolean; apps: boolean; media: boolean };
  modes: { resize: boolean; snap: boolean; arrange: boolean; float: boolean; vim: boolean };
  apps: { key: string; name: string }[];
  binds: { chord: string; kind: "wm" | "shell"; action: string }[];
  rules: { app: string; float: boolean; center: boolean; workspace: string }[];
  gestures: { fingers: 3 | 4; direction: "up" | "down" | "left" | "right"; command: string }[];
  menubar: { workspaces: "occupied" | "current"; current: string };
  bar: {
    enabled: boolean;
    position: "top" | "bottom" | "left" | "right";
    size: number;
    margin: number;
    radius: number;
    fontSize: number;
    reserve: boolean;
    hideNative: boolean;
    look: Look;
    color: string;
    /** 0 to 100. */
    opacity: number;
    blur: number;
    left: Widget[];
    center: Widget[];
    right: Widget[];
  };
}

export const groups: Group[] = ["left", "center", "right"];

export const widgetNames = [
  "apple", "front_app", "workspaces", "indicator", "clock", "tray", "now_playing", "battery", "volume", "wifi", "cpu",
  "memory", "notifications", "theme", "custom",
];

export const commands = [
  "palette", "overview", "overview open", "overview close", "switcher", "workspace next", "workspace prev", "workspace back",
  "focus back", "window fullscreen", "window float", "window close", "layout tile", "hints", "scroll", "select", "jump",
];

const base: State = {
  layout: "tiling",
  wrapFocus: false,
  startAtLogin: true,
  maxWorkspaces: 9,
  focusFollowsMouse: false,
  mouseFollowsFocus: false,
  pointerFollowsMonitor: false,
  gaps: { inner: 8, outer: 8, smart: false },
  animations: { enabled: true, fps: 120, workspaces: true, overlays: true },
  border: { enabled: false, width: 2, color: "#89b4fa" },
  appearance: { style: "native", theme: "system", density: "comfortable" },
  rememberFloating: false,
  swallow: false,
  trackpadFingers: 4,
  mod: "alt",
  capslockHyper: false,
  keys: { focus: true, workspaces: true, windows: true, tools: true, scratchpad: false },
  layers: { windows: false, arrange: false, apps: false, media: false },
  modes: { resize: true, snap: false, arrange: false, float: false, vim: false },
  apps: [
    { key: "b", name: "Safari" },
    { key: "t", name: "Terminal" },
    { key: "n", name: "Notes" },
  ],
  binds: [],
  rules: [{ app: "System Settings", float: true, center: true, workspace: "" }],
  gestures: [],
  menubar: { workspaces: "occupied", current: "{mode}:{name}" },
  bar: {
    enabled: true,
    position: "top",
    size: 32,
    margin: 0,
    radius: 0,
    fontSize: 13,
    reserve: true,
    hideNative: true,
    look: "solid",
    color: "#1e1e2e",
    opacity: 100,
    blur: 30,
    left: [{ name: "apple" }, { name: "workspaces" }],
    center: [{ name: "front_app" }],
    right: [{ name: "volume" }, { name: "wifi" }, { name: "battery" }, { name: "clock", value: "EEE d MMM HH:mm" }],
  },
};

type Patch = Partial<Omit<State, "bar">> & { bar?: Partial<State["bar"]> };

function preset(patch: Patch): State {
  return structuredClone({ ...base, ...patch, bar: { ...base.bar, ...patch.bar } });
}

export const presets: { id: string; name: string; note: string; state: State }[] = [
  { id: "starter", name: "Starter", note: "Tiling, Alt keys and a solid top bar. A good first config.", state: preset({}) },
  {
    id: "hyper",
    name: "Hyper layers",
    note: "CapsLock is the hyper key and opens layers of commands. No gaps, a blurred bar with the menu bar icons.",
    state: preset({
      wrapFocus: true,
      pointerFollowsMonitor: true,
      gaps: { inner: 0, outer: 0, smart: true },
      animations: { enabled: true, fps: 240, workspaces: false, overlays: true },
      appearance: { style: "hud", theme: "system", density: "comfortable" },
      rememberFloating: true,
      swallow: true,
      capslockHyper: true,
      keys: { focus: true, workspaces: true, windows: false, tools: true, scratchpad: true },
      layers: { windows: true, arrange: true, apps: true, media: true },
      modes: { resize: true, snap: true, arrange: true, float: true, vim: true },
      gestures: [{ fingers: 4, direction: "up", command: "palette" }],
      menubar: { workspaces: "current", current: "{mode}:{name}" },
      bar: {
        look: "blur",
        color: "#000000",
        opacity: 60,
        left: [{ name: "apple" }, { name: "front_app" }, { name: "workspaces" }],
        center: [{ name: "clock", value: "yyyy-MM-dd HH:mm | HH:mm@UTC 'UTC'" }],
        right: [
          { name: "now_playing" }, { name: "tray", value: "wifi, battery, clock, wm" }, { name: "indicator" }, { name: "battery" },
          { name: "volume" }, { name: "wifi" }, { name: "notifications" }, { name: "theme" },
        ],
      },
    }),
  },
  {
    id: "scrolling",
    name: "Scrolling strip",
    note: "Columns on an endless strip, moved with three fingers, under a floating glass bar.",
    state: preset({
      layout: "scrolling",
      mouseFollowsFocus: true,
      gaps: { inner: 12, outer: 12, smart: false },
      border: { enabled: true, width: 3, color: "#a6e3a1" },
      trackpadFingers: 3,
      modes: { resize: true, snap: false, arrange: false, float: false, vim: false },
      bar: {
        look: "glass",
        margin: 8,
        radius: 14,
        size: 34,
        opacity: 0,
        left: [{ name: "indicator" }, { name: "workspaces" }],
        center: [{ name: "front_app" }],
        right: [{ name: "now_playing" }, { name: "volume" }, { name: "battery" }, { name: "clock", value: "HH:mm" }],
      },
    }),
  },
  {
    id: "islands",
    name: "Glass islands",
    note: "No bar behind the widgets: each one is a piece of glass.",
    state: preset({
      gaps: { inner: 10, outer: 10, smart: true },
      bar: {
        look: "islands",
        margin: 6,
        size: 34,
        radius: 10,
        left: [{ name: "apple" }, { name: "workspaces" }],
        center: [{ name: "clock", value: "EEE d MMM  HH:mm" }],
        right: [{ name: "custom", icon: "sf:cpu", value: "sysctl -n vm.loadavg", number: 5 }, { name: "battery" }, { name: "theme" }],
      },
    }),
  },
  {
    id: "side",
    name: "Side bar",
    note: "A narrow bar on the left and a master layout, with Ctrl+Alt keys.",
    state: preset({
      layout: "master",
      mod: "ctrl-alt",
      bar: {
        position: "left",
        size: 44,
        hideNative: false,
        color: "#101315",
        left: [{ name: "apple" }, { name: "workspaces" }],
        center: [],
        right: [{ name: "volume" }, { name: "battery" }, { name: "clock", value: "HH:mm" }],
      },
    }),
  },
];

// Lua ------------------------------------------------------------------------------------------------------------------

const keywords = new Set(
  "and break do else elseif end false for function goto if in local nil not or repeat return then true until while".split(" "),
);

export function luaString(text: string): string {
  const escaped = text.replace(/[\\"\u0000-\u001f\u007f]/g, (c) => {
    if (c === "\\" || c === '"') return "\\" + c;
    if (c === "\n") return "\\n";
    if (c === "\t") return "\\t";
    return "\\" + String(c.charCodeAt(0)).padStart(3, "0");
  });
  return `"${escaped}"`;
}

/** A value as Lua, on one line when it is short. `undefined` members and empty tables inside a table are left out. */
export function lua(value: unknown, indent = ""): string {
  if (typeof value === "string") return luaString(value);
  if (typeof value === "number") return Number.isFinite(value) ? String(value) : "0";
  if (typeof value === "boolean") return String(value);
  const inner = indent + "  ";
  const entries: [string | null, unknown][] = Array.isArray(value)
    ? value.map((item) => [null, item])
    : Object.entries(value as object);
  const parts = entries
    .filter(([, item]) => item !== undefined && !(typeof item === "object" && Object.keys(item as object).length === 0))
    .map(([key, item]) => {
      const text = lua(item, inner);
      if (key === null) return text;
      const name = /^[A-Za-z_]\w*$/.test(key) && !keywords.has(key) ? key : `[${luaString(key)}]`;
      return `${name} = ${text}`;
    });
  if (parts.length === 0) return "{}";
  const line = `{ ${parts.join(", ")} }`;
  if (!line.includes("\n") && line.length + indent.length <= 90) return line;
  return `{\n${parts.map((part) => inner + part + ",").join("\n")}\n${indent}}`;
}

const clamp = (value: number, low: number, high: number) => Math.min(high, Math.max(low, Number.isFinite(value) ? value : low));
const words = (text: string) => text.split(",").map((word) => word.trim()).filter(Boolean);

export function hexColor(color: string, opacity: number): string {
  const alpha = Math.round((clamp(opacity, 0, 100) / 100) * 255);
  return alpha === 255 ? color : color + alpha.toString(16).padStart(2, "0");
}

/** The lines of a `wm.mode`. */
const modes: Record<keyof State["modes"], { options?: string; keys: [string, string, string][] }> = {
  resize: {
    keys: [
      ["h", "resize dir left 50", "Divider left"], ["l", "resize dir right 50", "Divider right"],
      ["j", "resize dir down 50", "Divider down"], ["k", "resize dir up 50", "Divider up"],
      ["b", "layout balance", "Balance"], ["esc", "mode main", "Exit"],
    ],
  },
  snap: {
    options: "{ once = true, swallow = true }",
    keys: [
      ["h", "window snap left", "Left half"], ["l", "window snap right", "Right half"], ["k", "window snap top", "Top half"],
      ["j", "window snap bottom", "Bottom half"], ["c", "window center", "Center"], ["esc", "mode back", "Cancel"],
    ],
  },
  arrange: {
    options: "{ once = true, swallow = true }",
    keys: [
      ["f", "workspace float-all", "Float all"], ["t", "workspace float-all off", "Tile all again"],
      ["2", "workspace float-all 2", "Two side by side"], ["3", "workspace float-all 3", "Three in a row"],
      ["4", "workspace float-all 4", "Grid of four"], ["l", "workspace float-all 2+1", "Two left, one right"],
      ["esc", "mode back", "Cancel"],
    ],
  },
  float: {
    keys: [
      ["h", "move left 40", "Move left"], ["j", "move down 40", "Move down"], ["k", "move up 40", "Move up"],
      ["l", "move right 40", "Move right"], ["shift-h", "resize width -40", "Narrower"],
      ["shift-l", "resize width +40", "Wider"], ["shift-j", "resize height +40", "Taller"],
      ["shift-k", "resize height -40", "Shorter"], ["c", "window center", "Center"], ["t", "window float off", "Tile"],
      ["esc", "mode back", "Exit"],
    ],
  },
  vim: { keys: [["esc", "mode main", "Exit"]] },
};

const layers: Record<Exclude<keyof State["layers"], "apps">, { leader: string; keys: [string, string, string][] }> = {
  windows: {
    leader: "w",
    keys: [
      ["h", "focus left --wrap", "Focus left"], ["j", "focus down --wrap", "Focus down"], ["k", "focus up --wrap", "Focus up"],
      ["l", "focus right --wrap", "Focus right"], ["left", "swap left", "Swap left"], ["right", "swap right", "Swap right"],
      ["f", "window fullscreen", "Fullscreen"], ["m", "window maximize", "Maximize"], ["space", "window float", "Float or tile"],
      ["c", "window center", "Center"], ["o", "overview", "Overview"], ["p", "window pip toggle", "Picture in picture"],
      ["tab", "focus back", "Previous window"],
    ],
  },
  arrange: {
    leader: "a",
    keys: [
      ["t", "layout set tiling", "Tiling"], ["s", "layout set scrolling", "Scrolling"], ["m", "layout set monocle", "Monocle"],
      ["p", "layout tile", "Tile patterns"], ["b", "layout balance", "Balance"], ["f", "layout flip", "Flip splits"],
      ["r", "layout rotate cw", "Rotate"], ["w", "layout column width cycle", "Column width"],
    ],
  },
  media: {
    leader: "s",
    keys: [
      ["p", "key press play", "Play or pause"], ["h", "key press previous", "Previous"], ["l", "key press next", "Next"],
      ["equal", "key press volume_up", "Louder"], ["minus", "key press volume_down", "Quieter"],
      ["k", "key press brightness_up", "Brighter"], ["j", "key press brightness_down", "Darker"],
    ],
  },
};

function bind(chord: string, command: string, description: string): string {
  return `wm.bind(${lua(chord)}, ${lua(command)}, { description = ${lua(description)} })`;
}

function keyLines(s: State): string[] {
  const mod = s.mod;
  const out: string[] = [];
  if (s.keys.focus) {
    out.push(
      "-- Focus and swap with h j k l.",
      `for key, dir in pairs({ h = "left", j = "down", k = "up", l = "right" }) do`,
      `  wm.bind("${mod}-" .. key, "focus " .. dir, { description = "Focus " .. dir })`,
      `  wm.bind("${mod}-shift-" .. key, "swap " .. dir, { description = "Swap " .. dir })`,
      "end",
    );
  }
  if (s.keys.workspaces) {
    out.push(
      "-- Workspaces: go to one, or send the window there.",
      `for n = 1, ${Math.min(9, clamp(s.maxWorkspaces, 1, 999))} do`,
      `  wm.bind("${mod}-" .. n, "workspace " .. n, { description = "Workspace " .. n })`,
      `  wm.bind("${mod}-shift-" .. n, "window send workspace " .. n, { description = "Send window to " .. n })`,
      "end",
    );
  }
  if (s.keys.windows) {
    out.push(
      bind(`${mod}-f`, "window fullscreen", "Fullscreen"),
      bind(`${mod}-m`, "window maximize", "Maximize"),
      bind(`${mod}-q`, "window close", "Close window"),
      bind(`${mod}-shift-space`, "window float", "Float or tile"),
    );
  }
  if (s.keys.tools) {
    out.push(
      bind(`${mod}-tab`, "switcher --all", "Window switcher"),
      bind(`${mod}-p`, "palette", "Command palette"),
      bind(`${mod}-o`, "overview", "Overview"),
      bind("cmd-shift-space", "hints --wait", "Click with the keyboard"),
      bind("cmd-shift-j", "scroll", "Scroll with the keyboard"),
      bind("cmd-shift-y", "select", "Select text on screen"),
      bind(`${mod}-shift-c`, "daemon reload", "Reload config"),
    );
  }
  if (s.keys.scratchpad) {
    out.push(
      bind(`${mod}-s`, "workspace special term", "Scratchpad"),
      bind(`${mod}-shift-s`, "window send workspace special:term", "Send to the scratchpad"),
    );
  }
  for (const custom of s.binds) {
    if (!custom.chord.trim() || !custom.action.trim()) continue;
    const action = custom.kind === "shell" ? `function() wm.exec(${lua(custom.action)}) end` : lua(custom.action);
    out.push(`wm.bind(${lua(custom.chord.trim())}, ${action}, { description = ${lua(custom.action)} })`);
  }
  return out;
}

function layerLines(s: State): string[] {
  const blocks: string[] = [];
  const block = (leader: string, entries: [string, string, string][]) => {
    const table = Object.fromEntries(entries.map(([key, command, text]) => [key, [command, text]]));
    blocks.push(`layer(${lua(leader)}, ${lua(table)})`);
  };
  for (const name of ["windows", "arrange", "media"] as const) {
    if (s.layers[name]) block(layers[name].leader, layers[name].keys);
  }
  const apps = s.apps.filter((app) => app.key.trim() && app.name.trim());
  if (s.layers.apps && apps.length) {
    block("o", apps.map((app) => {
      const name = app.name.replaceAll('"', "").trim();
      return [app.key.trim(), `focus app "${name}" --launch`, name];
    }));
  }
  if (!blocks.length) return [];
  return [
    "-- Layers: press hyper and the leader, then a key.",
    "local function layer(leader, keys)",
    "  for key, entry in pairs(keys) do",
    `    wm.bind("hyper-" .. leader .. ">" .. key, entry[1], { description = entry[2] })`,
    "  end",
    "end",
    ...blocks,
  ];
}

function modeLines(s: State): string[] {
  const entry: Record<keyof State["modes"], string> = {
    resize: `${s.mod}-shift-r`,
    snap: `${s.mod}-shift-m`,
    arrange: `${s.mod}-shift-a`,
    float: `${s.mod}-shift-f`,
    vim: "hyper-v",
  };
  const out: string[] = [];
  for (const name of Object.keys(modes) as (keyof State["modes"])[]) {
    if (!s.modes[name]) continue;
    const mode = modes[name];
    const rows = mode.keys.map(([key, command, text]) => {
      const id = /^[a-z]+$/.test(key) && !keywords.has(key) ? key : `["${key}"]`;
      return `  ${id} = { ${lua(command)}, description = ${lua(text)} },`;
    });
    if (name === "vim") {
      // Vim keys type arrows in any app.
      for (const [key, target] of [["h", "left"], ["j", "down"], ["k", "up"], ["l", "right"], ["w", "alt-right"], ["b", "alt-left"]]) {
        rows.push(`  ${key} = { remap = "${target}" },`);
      }
    }
    out.push(
      `wm.mode("${name}", {`, ...rows, mode.options ? `}, ${mode.options})` : "})",
      bind(entry[name], `mode ${name}`, `${name[0].toUpperCase()}${name.slice(1)} mode`), "",
    );
  }
  return out.slice(0, -1);
}

function configTable(s: State) {
  const bar = s.bar.enabled;
  return {
    layout: s.layout,
    wrap_focus: s.wrapFocus,
    start_at_login: s.startAtLogin,
    workspaces: { mode: "emulated", max: clamp(Math.round(s.maxWorkspaces), 1, 999) },
    focus_follows_mouse: s.focusFollowsMouse,
    mouse_follows_focus: s.mouseFollowsFocus,
    gaps: { inner: clamp(s.gaps.inner, 0, 200), outer: clamp(s.gaps.outer, 0, 200), smart: s.gaps.smart },
    animations: {
      enabled: s.animations.enabled,
      fps: clamp(s.animations.fps, 30, 240),
      workspaces: { enabled: s.animations.workspaces },
      overlays: { enabled: s.animations.overlays },
    },
    border: s.border.enabled ? { enabled: true, width: clamp(s.border.width, 0, 20), active: s.border.color } : undefined,
    appearance: s.appearance,
    floating: s.rememberFloating ? { remember_position: true } : undefined,
    swallow: s.swallow ? { enabled: true } : undefined,
    trackpad: { fingers: Number(s.trackpadFingers) },
    binds: s.capslockHyper ? { capslock: "hyper" } : undefined,
    special: s.keys.scratchpad ? { size: 0.9, backdrop: "#00000055" } : undefined,
    menubar: {
      workspaces: s.menubar.workspaces,
      current: s.menubar.current,
      hide_native: bar && s.bar.hideNative ? true : undefined,
      compact: bar && s.bar.hideNative ? true : undefined,
    },
  };
}

export function initLua(s: State): string {
  const sections: string[][] = [
    ["-- Made with the wm playground: https://wm.garcez.dev/playground", "-- Check it with `wm config check`."],
    [`wm.config ${lua(configTable(s))}`],
    keyLines(s),
    layerLines(s),
    modeLines(s),
    s.rules
      .filter((rule) => rule.app.trim())
      .map((rule) => `wm.rule ${lua({
        app: rule.app.trim(),
        float: rule.float || undefined,
        center: rule.center || undefined,
        workspace: rule.workspace.trim() || undefined,
      })}`),
    s.gestures
      .filter((gesture) => gesture.command.trim())
      .map((g) => `wm.gesture ${lua({ fingers: Number(g.fingers), direction: g.direction, command: g.command.trim() })}`),
    s.pointerFollowsMonitor
      ? ["-- The pointer goes to the monitor that gets the focus.", `wm.on("monitor_changed", function() wm.dispatch("pointer monitor") end)`]
      : [],
    s.bar.enabled ? [`require("bar")`] : [],
  ];
  return sections.filter((lines) => lines.length).map((lines) => lines.join("\n")).join("\n\n") + "\n";
}

function widgetLine(widget: Widget, look: Look, radius: number, index: number): string {
  const spec: Record<string, unknown> =
    look === "islands" ? { material: "glass", radius: clamp(radius, 0, 100), padding: [4, 10] } : {};
  const value = widget.value?.trim() ?? "";
  if (widget.name === "custom") {
    Object.assign(spec, {
      icon: widget.icon?.trim() || undefined,
      command: value || "date +%S",
      update: clamp(widget.number ?? 5, 1, 86400),
    });
    return `bar:item("custom_${index}", ${lua(spec, "  ")})`;
  }
  if (widget.name === "clock" && value) spec.format = value;
  if (widget.name === "workspaces" && value) spec.always = words(value);
  if (widget.name === "tray") {
    if (value) spec.exclude = words(value);
    if (widget.number) spec.limit = Math.max(1, Math.round(widget.number));
    return Object.keys(spec).length ? `bar:tray ${lua(spec, "  ")}` : "bar:tray()";
  }
  const options = Object.keys(spec).length ? `, ${lua(spec, "  ")}` : "";
  return `bar:widget(${lua(widget.name)}${options})`;
}

export function barLua(s: State): string {
  const bar = s.bar;
  if (!bar.enabled) return "-- The bar is off, so there is no bar.lua to save.\n";
  const material = bar.look === "glass" ? "glass" : bar.look === "clear" ? "clear" : undefined;
  const background = bar.look === "islands"
    ? "#00000000"
    : material && bar.opacity === 0 ? undefined : hexColor(bar.color, bar.opacity);
  const settings = {
    position: bar.position,
    size: clamp(bar.size, 8, 600),
    margin: clamp(bar.margin, 0, 200),
    radius: bar.look === "islands" ? 0 : clamp(bar.radius, 0, 100),
    font_size: clamp(bar.fontSize, 4, 200),
    reserve: bar.reserve,
    material,
    blur: bar.look === "blur" ? clamp(Math.round(bar.blur), 0, 100) : undefined,
    background,
  };
  const out = ["-- The bar. See https://wm.garcez.dev/docs/bar", `local bar = wm.bar ${lua(settings)}`];
  let index = 0;
  // A built-in widget has a fixed id, so wm takes each one once.
  const seen = new Set<string>();
  for (const group of groups) {
    const widgets = bar[group].filter((widget) => widget.name === "custom" || (!seen.has(widget.name) && seen.add(widget.name)));
    if (!widgets.length) continue;
    out.push("", `bar:${group}(function()`);
    for (const widget of widgets) out.push("  " + widgetLine(widget, bar.look, bar.radius, ++index));
    out.push("end)");
  }
  return out.join("\n") + "\n";
}

// Snippets -------------------------------------------------------------------------------------------------------------

/** Things the forms do not cover, to paste at the end of `init.lua` or `bar.lua`. */
export const snippets = [
  {
    id: "item",
    label: "Script item",
    note: "An item that runs a command every few seconds and changes color. Add it to bar.lua.",
    lang: "lua",
    file: "bar.lua",
    code: `local bar = wm.bar {}

bar:right(function()
  bar:item("disk", {
    icon = "sf:internaldrive", update = 60,
    command = "df -h / | awk 'NR==2 { print $5 }'",
    script = function(self, output)
      local used = tonumber(output:match("%d+")) or 0
      self:set { label = output, color = used > 90 and "#f38ba8" or "#a6e3a1" }
    end,
  })
end)
`,
  },
  {
    id: "popup",
    label: "Popup menu",
    note: "A button that opens a panel of actions. Add it to bar.lua.",
    lang: "lua",
    file: "bar.lua",
    code: `local bar = wm.bar {}

bar:left(function()
  bar:item("power", { icon = "sf:power", popup = wm.ui.column { padding = 10, spacing = 6, radius = 10,
    wm.ui.text { text = "Lock the screen", closes = true,
      on_click = function() wm.press("cmd-ctrl-q") end },
    wm.ui.text { text = "Sleep", closes = true,
      on_click = function() wm.exec("pmset sleepnow") end },
  } })
end)
`,
  },
  {
    id: "event",
    label: "From a script",
    note: "An item that another program updates with `wm bar trigger mail unread=3`.",
    lang: "lua",
    file: "bar.lua",
    code: `local bar = wm.bar {}

bar:right(function()
  bar:item("mail", { icon = "sf:envelope", label = "0", events = { "mail" },
    script = function(self, event)
      if event then self:set { label = tostring(event.unread) } end
    end })
end)
`,
  },
  {
    id: "clock",
    label: "Time zones",
    note: "Your time and the time of two other places in one clock.",
    lang: "lua",
    file: "bar.lua",
    code: `local bar = wm.bar {}

bar:center(function()
  bar:widget("clock", { format = "HH:mm | HH:mm@America/New_York 'NY' | HH:mm@Europe/London 'LDN'" })
end)
`,
  },
  {
    id: "monitor",
    label: "Per monitor",
    note: "Scrolling on a wide screen, tiling on the others. Add it to init.lua.",
    lang: "lua",
    file: "init.lua",
    code: `wm.on("monitor_changed", function(event)
  local wide = event.name:find("LG") ~= nil
  wm.dispatch(wide and "layout set scrolling" or "layout set tiling")
end)
`,
  },
  {
    id: "scratch",
    label: "Scratch terminal",
    note: "A terminal that opens the first time you show the scratchpad. Add it to init.lua.",
    lang: "lua",
    file: "init.lua",
    code: `wm.workspace("special:term", { on_empty = "open -na Terminal" })
wm.bind("alt-s", "workspace special term", { description = "Scratchpad" })
`,
  },
];
