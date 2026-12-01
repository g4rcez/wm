// Loads what the playground writes into `wm config check`, which runs no program and changes no file.
// Run: `swift build` at the root, then `pnpm check:playground` here. WM=<path> picks another wm.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { barLua, commands, initLua, luaString, presets, snippets, widgetNames, type Look, type State } from "../src/lib/playground.ts";

const wm = process.env.WM ?? new URL("../../.build/debug/wm", import.meta.url).pathname;

function check(name: string, init: string, bar = "") {
  const folder = mkdtempSync(join(tmpdir(), "wm-playground-"));
  try {
    writeFileSync(join(folder, "init.lua"), init);
    writeFileSync(join(folder, "bar.lua"), bar);
    const output = execFileSync(wm, ["config", "check", join(folder, "init.lua")], { encoding: "utf8", stdio: "pipe" });
    assert.ok(!/^warn:/m.test(output), `${name}: ${output}`);
  } catch (error) {
    const { stderr } = error as { stderr?: string };
    throw new Error(`${name}: ${stderr || (error as Error).message}\n${init}\n${bar}`);
  } finally {
    rmSync(folder, { recursive: true, force: true });
  }
}

const state = (name: string, s: State) => check(name, initLua(s), barLua(s));

// The check itself must be able to fail.
assert.throws(() => check("broken", "wm.config { nope = 1 }"), /nope/);
assert.throws(() => check("broken bar", `require("bar")`, "wm.bar { colour = 1 }"), /colour/);

for (const preset of presets) state(preset.id, preset.state);

// Everything on at once, with every widget, look and position, and text that needs escaping.
for (const mod of ["alt", "ctrl-alt", "cmd-ctrl"] as const) {
  for (const look of ["solid", "blur", "glass", "clear", "islands"] as Look[]) {
    const s = structuredClone(presets[1].state);
    s.mod = mod;
    s.keys = { focus: true, workspaces: true, windows: true, tools: true, scratchpad: true };
    s.border.enabled = true;
    s.apps.push({ key: "x", name: 'An "odd" app\'s name' });
    s.binds = [
      { chord: "ctrl-alt-shift-x", kind: "shell", action: `echo "a\\b" 'c'\n` },
      { chord: "ctrl-alt-shift-z", kind: "wm", action: "layout balance" },
    ];
    s.rules = [{ app: "Calculator", float: true, center: true, workspace: "3" }];
    s.gestures = commands.slice(0, 4).map((command, i) => ({ fingers: 3, direction: (["up", "down", "left", "right"] as const)[i], command }));
    s.bar.look = look;
    s.bar.position = look === "solid" ? "right" : "bottom";
    s.bar.left = widgetNames.filter((name) => name !== "tray" && name !== "workspaces").map((name) => ({ name }));
    // A second copy of a widget is left out, so the config still loads.
    s.bar.center = [{ name: "tray", number: 3 }, { name: "workspaces", value: "1, 2" }, { name: "clock" }, { name: "custom" }];
    state(`${mod} ${look}`, s);
  }
}

const off = structuredClone(presets[0].state);
off.bar.enabled = false;
off.keys = { focus: false, workspaces: false, windows: false, tools: false, scratchpad: false };
off.modes = { resize: false, snap: false, arrange: false, float: false, vim: false };
state("everything off", off);

for (const snippet of snippets) {
  if (snippet.file === "bar.lua") check(snippet.id, `require("bar")`, snippet.code);
  else check(snippet.id, snippet.code);
}

assert.equal(luaString('a"\\\n\u0001'), '"a\\"\\\\\\n\\001"');
console.log("playground: every generated config loads");
