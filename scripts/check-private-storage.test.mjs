// Tests for scripts/check-private-storage.mjs (run by `pnpm --dir frontend check`).
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { check } from "./check-private-storage.mjs";

function repo(files, allow = {}) {
  const root = mkdtempSync(join(tmpdir(), "private-storage-"));
  for (const [path, text] of Object.entries(files)) {
    mkdirSync(dirname(join(root, path)), { recursive: true });
    writeFileSync(join(root, path), text);
  }
  mkdirSync(join(root, "scripts"), { recursive: true });
  writeFileSync(join(root, "scripts/private-storage-allowlist.json"), JSON.stringify({ files: allow }));
  return root;
}

test("a new localStorage write of private data fails", () => {
  const root = repo({ "frontend/src/lib/notes.ts": 'localStorage.setItem("socialhub-notes", JSON.stringify(contact.notes));' });
  const { problems } = check(root);
  assert.equal(problems.length, 1);
  assert.match(problems[0], /frontend\/src\/lib\/notes\.ts: 1 direct localStorage write, 0 reviewed/);
});

test("a write through an injected Storage counts too", () => {
  const root = repo({ "frontend/src/lib/seen.ts": 'export const save = (v, storage = localStorage) => storage.setItem("socialhub-seen", v);' });
  const { problems } = check(root);
  assert.equal(problems.length, 1);
  assert.match(problems[0], /1 direct storageSetItem write/);
});

test("new Apple file, UserDefaults and @AppStorage writes fail", () => {
  const root = repo({
    "apple/SocialHub/Sources/Features/X.swift": [
      "try data.write(to: url)",
      'UserDefaults.standard.set(name, forKey: "socialhub-name")',
      '@AppStorage("socialhub-home") var home = ""',
    ].join("\n"),
  });
  const kinds = check(root).problems.map((p) => p.match(/direct (\w+) write/)[1]).sort();
  assert.deepEqual(kinds, ["appStorage", "fileWrite", "userDefaults"]);
});

test("new IndexedDB, Cache Storage, cookie and Rust file writes fail", () => {
  const root = repo({
    "frontend/src/lib/a.ts": 'indexedDB.open("socialhub-x"); caches.open("socialhub-y"); document.cookie = "a=b";',
    "crates/socialhub-cli/src/x.rs": 'std::fs::write("notes.txt", notes)?;',
  });
  assert.equal(check(root).problems.length, 4);
});

test("reviewed writes pass, one more than reviewed fails", () => {
  const files = { "frontend/src/lib/theme.ts": 'localStorage.setItem("socialhub-appearance", "dark");' };
  const allow = { "frontend/src/lib/theme.ts": { class: "preference", reason: "Appearance only.", kinds: { localStorage: 1 } } };
  assert.deepEqual(check(repo(files, allow)).problems, []);
  files["frontend/src/lib/theme.ts"] += '\nlocalStorage.setItem("socialhub-contact", c);';
  assert.equal(check(repo(files, allow)).problems.length, 1);
});

test("an allow-list entry needs a class and a reason", () => {
  const root = repo({}, { "frontend/src/lib/x.ts": { kinds: { localStorage: 1 } } });
  assert.match(check(root).problems[0], /needs a reason and a class/);
});

test("comments and tests are not counted", () => {
  const root = repo({
    "frontend/src/lib/doc.ts": "// localStorage.setItem(KEY, value) was used before\n/* indexedDB.open(x) */",
    "frontend/src/lib/doc.spec.ts": 'localStorage.setItem("x", "y");',
    "apple/SocialHubKit/Tests/SocialHubKitTests/T.swift": "try data.write(to: url)",
  });
  assert.deepEqual(check(root).problems, []);
});
