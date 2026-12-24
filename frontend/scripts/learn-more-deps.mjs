// What a Learn more privacy sheet depends on (docs/specs/learn-more.md): its code files, and once
// docs/specs/privacy-architecture.md exists, each PA row it names (the row's text, status included,
// so an unrelated edit of the spec doesn't force a review). Shared by the review script and test.
import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";

const root = new URL("../../", import.meta.url);
export const PA_SPEC = "docs/specs/privacy-architecture.md";
const sha = (text) => createHash("sha256").update(text).digest("hex");

export function dependencyHashes(topic) {
  const deps = Object.fromEntries(topic.depends.map((path) => [path, sha(readFileSync(new URL(path, root)))]));
  const spec = new URL(PA_SPEC, root);
  if (existsSync(spec)) {
    const rows = readFileSync(spec, "utf8").split("\n");
    for (const id of topic.pa ?? []) {
      const row = rows.find((line) => line.startsWith(`| ${id} |`));
      deps[`${PA_SPEC}#${id}`] = row ? sha(row.trim()) : "missing";
    }
  }
  return deps;
}
