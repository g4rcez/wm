import { readFile } from "node:fs/promises";
import type { Loader } from "astro/loaders";

const file = new URL("../CHANGELOG.md", `file://${process.cwd()}/`);

/** The bold start of each entry ("**Text expansion.** Type a ..."), or the whole entry when it has none, as plain text. */
function leads(section: string): string[] {
  return section
    .split(/^- /m)
    .slice(1)
    .map((entry) => (entry.match(/^\*\*([\s\S]+?)\*\*/)?.[1] ?? entry.replace(/\s+See \[[\s\S]*$/, "")).trim())
    .map((lead) => lead.replace(/[`*]/g, "").replace(/\s+/g, " ").replace(/[.:]$/, ""));
}

/** One entry for each released version of the CHANGELOG.md of the repository. `Unreleased` is left out. */
export const changelogLoader: Loader = {
  name: "changelog",
  async load({ store, parseData, renderMarkdown }) {
    const text = await readFile(file, "utf8");
    store.clear();
    const versions = [...text.matchAll(/^## (\d+\.\d+\.\d+) - (\d{4}-\d{2}-\d{2})\n([\s\S]*?)(?=^## |$(?![\s\S]))/gm)];
    if (versions.length === 0) throw new Error("CHANGELOG.md has no released version");
    for (const [position, [, version, date, source]] of versions.entries()) {
      const id = `v${version}`;
      // Links in the file are absolute, because the release notes on GitHub have them too.
      const body = source.replaceAll("](https://wm.garcez.dev/", "](/").replace(/^### /gm, "## ").trim();
      const sections = body.split(/^## /m).slice(1);
      const main = sections.find((s) => s.startsWith("Added")) ?? sections[0] ?? "";
      const section = main.split("\n", 1)[0];
      const data = await parseData({ id, data: { version, date, position, section, highlights: leads(main) } });
      store.set({ id, data, body, rendered: await renderMarkdown(body) });
    }
  },
};
