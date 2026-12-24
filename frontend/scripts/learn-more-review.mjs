#!/usr/bin/env node
// Records that the Learn more privacy sheet texts were reviewed, in English and German, against the
// current code and privacy-architecture rows they depend on (docs/specs/learn-more.md).
// Usage: node scripts/learn-more-review.mjs <topic id>… | --all
// Writes {langs, deps: {dependency: sha256}} per topic to src/lib/learn-more-reviewed.json;
// tests/unit/learn-more.spec.ts fails while a dependency differs or a language is missing.
import { readFileSync, writeFileSync, existsSync } from "node:fs";
import { dependencyHashes } from "./learn-more-deps.mjs";

const topicsFile = new URL("../src/lib/learn-more-topics.json", import.meta.url);
const reviewedFile = new URL("../src/lib/learn-more-reviewed.json", import.meta.url);
const { topics } = JSON.parse(readFileSync(topicsFile, "utf8"));
const reviewed = existsSync(reviewedFile) ? JSON.parse(readFileSync(reviewedFile, "utf8")) : {};
const args = process.argv.slice(2);
const ids = args.includes("--all") ? topics.map((topic) => topic.id) : args;
if (!ids.length) { console.error("usage: learn-more-review.mjs <topic id>… | --all"); process.exit(2); }
for (const id of ids) {
  const topic = topics.find((entry) => entry.id === id);
  if (!topic) { console.error(`unknown topic: ${id}`); process.exit(2); }
  reviewed[id] = { langs: ["en", "de"], deps: dependencyHashes(topic) };
  console.log(`reviewed ${id} (en, de): ${Object.keys(reviewed[id].deps).length} dependencies`);
}
writeFileSync(reviewedFile, `${JSON.stringify(reviewed, null, 2)}\n`);
