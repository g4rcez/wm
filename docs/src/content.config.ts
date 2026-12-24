import { defineCollection } from "astro:content";
import { glob } from "astro/loaders";
import { z } from "astro/zod";
import { changelogLoader } from "./lib/changelog";

const docs = defineCollection({
  loader: glob({ pattern: "**/*.md", base: "./src/content/docs" }),
  schema: z.object({
    title: z.string(),
    description: z.string(),
    group: z.enum(["Start", "Configure", "Layouts", "Features", "Reference", "Guides"]),
    order: z.number(),
  }),
});

const changelog = defineCollection({
  loader: changelogLoader,
  schema: z.object({
    version: z.string(),
    date: z.coerce.date(),
    position: z.number(),
    section: z.string(),
    highlights: z.array(z.string()).min(1),
  }),
});

export const collections = { docs, changelog };
