#!/usr/bin/env node
// Private data at rest (AGENTS.md "Private data at rest", docs/legal/data-inventory.md section 1):
// fails when client code writes to device storage outside the approved sealed-store APIs
// (web frontend/src/lib/secure-store.ts, Apple apple/SocialHub/Sources/Core/SecureStore.swift, the
// core's sealed journal) and the reviewed exceptions in scripts/private-storage-allowlist.json.
//
// Every direct write (localStorage/sessionStorage/IndexedDB/Cache Storage/cookies/OPFS on the web;
// file writes, UserDefaults, @AppStorage, Keychain adds, recorders on Apple; file writes in the
// Rust clients) is counted per file and kind. A file may have at most the allow-listed number of
// each kind, and each allow-list entry says why that storage holds no private data in clear
// (sealed, public, preference, ciphertext, temporary, user-export). New storage therefore needs
// either the sealed API or a reviewed allow-list entry plus a row in data-inventory.md.
//
//   node scripts/check-private-storage.mjs            check (exit 1 on a new write)
//   node scripts/check-private-storage.mjs --list     print every counted write
//   node scripts/check-private-storage.mjs --root DIR check another checkout (tests)
import { readFileSync, readdirSync, statSync, existsSync } from "node:fs";
import { join, relative, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const args = process.argv.slice(2);
const rootArg = args.indexOf("--root");
const ROOT = rootArg >= 0 ? args[rootArg + 1] : join(dirname(fileURLToPath(import.meta.url)), "..");
const LIST = args.includes("--list");

/** What counts as a write, per client. */
export const RULES = [
  { client: "web", dirs: ["frontend/src", "frontend/static", "web"], ext: /\.(ts|tsx|js|mjs)$/, kinds: {
    localStorage: /\blocalStorage\.setItem\s*\(/g,
    sessionStorage: /\bsessionStorage\.setItem\s*\(/g,
    // An injected Storage (a `storage = localStorage` default) hides the real target.
    storageSetItem: /\b(?!localStorage\b|sessionStorage\b)\w+\.setItem\s*\(/g,
    indexedDB: /\bindexedDB\.open\s*\(/g,
    cacheStorage: /\bcaches\.open\s*\(/g,
    cookie: /\bdocument\.cookie\s*=/g,
    opfs: /\bnavigator\.storage\.getDirectory\s*\(/g,
  } },
  { client: "apple", dirs: ["apple"], ext: /\.swift$/, skip: /(Tests|UITests)\/|\/Vendor\/|\/build\//, kinds: {
    fileWrite: /\.write\s*\(\s*to\s*:|\bcreateFile\s*\(\s*atPath\s*:|FileHandle\s*\(\s*forWritingTo\s*:|\.copyItem\s*\(\s*at\s*:|\.moveItem\s*\(\s*at\s*:/g,
    userDefaults: /\b(?:UserDefaults[\w.()": ]*|defaults)\.set\s*\(/g,
    appStorage: /@AppStorage\s*\(/g,
    keychain: /\bSecItemAdd\s*\(/g,
    recorder: /\bAVAudioRecorder\s*\(\s*url\s*:|\bAVAssetWriter\s*\(\s*(?:outputURL|url)\s*:/g,
  } },
  { client: "rust", dirs: ["crates/socialhub-cli/src", "crates/socialhub-tui/src", "crates/socialhub-client-core/src", "crates/socialhub-web-core/src", "crates/socialhub-apple-core/src"], ext: /\.rs$/, kinds: {
    fileWrite: /\b(?:fs|std::fs)::write\s*\(|\bFile::create\s*\(|\bOpenOptions::new\s*\(/g,
  } },
];

const CLASSES = new Set(["sealed", "public", "preference", "ciphertext", "temporary", "user-export", "key", "non-personal", "test"]);

function walk(dir, out = []) {
  if (!existsSync(dir)) return out;
  for (const name of readdirSync(dir)) {
    if (name === "node_modules" || name === "target" || name.startsWith(".")) continue;
    const path = join(dir, name);
    if (statSync(path).isDirectory()) walk(path, out);
    else out.push(path);
  }
  return out;
}

// Comments are not code: line and block comments are blanked before counting (strings stay).
function stripComments(text) {
  return text.replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, " ")).replace(/(^|[^:"'`\\])\/\/.*$/gm, "$1");
}

export function scan(root = ROOT) {
  const hits = {};
  for (const rule of RULES) {
    for (const dir of rule.dirs) {
      for (const path of walk(join(root, dir))) {
        const file = relative(root, path).split("\\").join("/");
        if (!rule.ext.test(file) || (rule.skip && rule.skip.test(file))) continue;
        if (/\.(spec|test)\.(ts|tsx|mjs|js)$/.test(file) || /\/tests?\//.test(file)) continue;
        const text = stripComments(readFileSync(path, "utf8"));
        for (const [kind, pattern] of Object.entries(rule.kinds)) {
          const count = (text.match(pattern) ?? []).length;
          if (count) (hits[file] ??= {})[kind] = count;
        }
      }
    }
  }
  return hits;
}

export function check(root = ROOT) {
  const allowPath = join(root, "scripts/private-storage-allowlist.json");
  const allow = existsSync(allowPath) ? JSON.parse(readFileSync(allowPath, "utf8")).files ?? {} : {};
  const problems = [];
  for (const [file, entry] of Object.entries(allow)) {
    if (!entry.reason || !CLASSES.has(entry.class)) problems.push(`${file}: allow-list entry needs a reason and a class (${[...CLASSES].join(", ")})`);
  }
  const hits = scan(root);
  for (const [file, kinds] of Object.entries(hits)) {
    for (const [kind, count] of Object.entries(kinds)) {
      const allowed = allow[file]?.kinds?.[kind] ?? 0;
      if (count > allowed) {
        problems.push(`${file}: ${count} direct ${kind} write${count === 1 ? "" : "s"}, ${allowed} reviewed. Store private data through the sealed store `
          + `(web lib/secure-store.ts, Apple Core/SecureStore.swift) or, for public data and preferences only, add a reviewed entry to `
          + `scripts/private-storage-allowlist.json and a row to docs/legal/data-inventory.md.`);
      }
    }
  }
  return { hits, problems };
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const { hits, problems } = check(ROOT);
  if (LIST) {
    for (const [file, kinds] of Object.entries(hits).sort()) console.log(`${file}\t${Object.entries(kinds).map(([k, n]) => `${k}=${n}`).join(" ")}`);
  }
  if (problems.length) {
    console.error(`Private data at rest: ${problems.length} problem${problems.length === 1 ? "" : "s"}\n` + problems.map((p) => `  - ${p}`).join("\n"));
    process.exit(1);
  }
  if (!LIST) console.log(`private storage check: ${Object.keys(hits).length} files with reviewed storage writes, nothing new`);
}
