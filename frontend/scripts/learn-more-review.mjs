#!/usr/bin/env node
// Records that the Learn more privacy sheet texts (EN + DE) were reviewed against the current code
// (docs/specs/learn-more.md). Usage: node scripts/learn-more-review.mjs <topic id>… | --all
// Writes the SHA-256 of every file the topic `depends` on to src/lib/learn-more-reviewed.json;
// tests/unit/learn-more.spec.ts fails while a dependency differs from the reviewed state.
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync, existsSync } from "node:fs";

const root = new URL("../../", import.meta.url);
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
  reviewed[id] = Object.fromEntries(topic.depends.map((path) => [path, createHash("sha256").update(readFileSync(new URL(path, root))).digest("hex")]));
  console.log(`reviewed ${id}: ${topic.depends.length} files`);
}
writeFileSync(reviewedFile, `${JSON.stringify(reviewed, null, 2)}\n`);
