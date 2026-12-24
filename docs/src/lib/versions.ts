import { getCollection, render, type CollectionEntry } from "astro:content";

export type Version = CollectionEntry<"changelog">;

/** All released versions, the newest first. */
export async function getVersions(): Promise<Version[]> {
  return (await getCollection("changelog")).sort((a, b) => a.data.position - b.data.position);
}

export const formatDate = (date: Date) => date.toLocaleDateString("en-US", { dateStyle: "long", timeZone: "UTC" });

/** Stops the build when a version links to a docs page or a heading that does not exist. */
export async function checkDocsLinks(versions: Version[]) {
  const targets = new Set<string>();
  for (const doc of await getCollection("docs")) {
    targets.add(`/docs/${doc.id}`);
    for (const { slug } of (await render(doc)).headings) targets.add(`/docs/${doc.id}#${slug}`);
  }
  const broken = versions.flatMap((v) =>
    [...(v.body ?? "").matchAll(/\]\((\/docs[^)]*)\)/g)].filter(([, href]) => !targets.has(href)).map(([, href]) => `${v.id}: ${href}`),
  );
  if (broken.length > 0) throw new Error(`CHANGELOG.md links to docs that do not exist:\n${broken.join("\n")}`);
}
