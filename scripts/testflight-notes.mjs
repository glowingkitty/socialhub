#!/usr/bin/env node
// TestFlight "What to Test" notes: "New in this build" (only what changed since the previous
// UPLOADED build) and "Worth testing" (features uploaded in the last 14 days, max 5).
//
// Chats add one short sentence per user-visible change to apple/TESTFLIGHT_PENDING.md (committed
// with their change; never edit TESTFLIGHT_NOTES.md by hand, it is generated):
//   node scripts/testflight-notes.mjs add new   "You can now invite people to a group with a link."
//   node scripts/testflight-notes.mjs add fixed "The app no longer closes when it starts."
// The release (scripts/apple-remote-release.sh) runs, on the dev host:
//   node scripts/testflight-notes.mjs render    # writes the block into apple/TESTFLIGHT_NOTES.md
//   ... set What to Test with it ...
//   node scripts/testflight-notes.mjs consume   # only after that succeeded
// "consume" records the listed entries, with the date, in the dev-host state folder
// (SOCIALHUB_NOTES_STATE, default ~/.local/state/socialhub/testflight-notes/history.md). Entries
// found there are never listed again, so a failed build carries its entries to the next one,
// and the next "add" removes consumed lines from the pending file.
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

export const LIMIT = 3900; // App Store Connect allows 4000 characters; keep a margin
export const EMPTY_TEXT = "Small fixes and improvements";
export const MAX_ENTRY = 240;
const TOP = "New in this build";
const WORTH = "Worth testing";
export const WORTH_DAYS = 14;
export const WORTH_MAX = 5;
const MORE = "And more small improvements.";
const KINDS = { new: "New", fixed: "Fixed" };
const START = "<!-- what-to-test:start -->";
const END = "<!-- what-to-test:end -->";
const P_START = "<!-- pending:start -->";
const P_END = "<!-- pending:end -->";

// Plain user-facing sentence: no hashes, no check-mark characters, one line, bounded length.
export function cleanText(raw) {
  let t = String(raw ?? "")
    .replace(/`/g, "")
    .replace(/\(?\b(?:commit\s+)?[0-9a-f]{7,40}\b\)?/gi, (m) => (/\d/.test(m) && /[a-f]/i.test(m) ? "" : m))
    .replace(/[✓✔✅☑]/g, "")
    .replace(/\s+/g, " ")
    .replace(/\s+([,.;:])/g, "$1")
    .trim();
  if (t.length > MAX_ENTRY) {
    const cut = t.slice(0, MAX_ENTRY);
    const stop = Math.max(cut.lastIndexOf(". "), cut.lastIndexOf("; "));
    t = stop > 40 ? cut.slice(0, stop + 1) : cut.slice(0, cut.lastIndexOf(" ")).replace(/[,;:]$/, "") + "...";
  }
  if (t && !/[.!?]$/.test(t)) t += ".";
  return t;
}

export function keyOf(text) {
  return String(text).toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim();
}

// Lines "- new: text" / "- fixed: text" between the markers (or the whole text when none).
export function parseEntries(text, startMark = P_START, endMark = P_END) {
  let body = String(text ?? "");
  const s = body.indexOf(startMark);
  const e = body.indexOf(endMark);
  if (s !== -1 && e > s) body = body.slice(s + startMark.length, e);
  const out = [];
  for (const line of body.split("\n")) {
    const m = /^\s*[-*]\s*(new|fixed)\s*:\s*(.+?)\s*$/i.exec(line);
    if (!m) continue;
    const clean = cleanText(m[2]);
    if (clean) out.push({ kind: m[1].toLowerCase(), text: clean });
  }
  return out;
}

// Dedupe within the pending list and against the previous uploaded build; "new" wins over "fixed".
export function dedupe(pending, last = []) {
  const seenLast = new Set(last.map((e) => keyOf(e.text)));
  const byKey = new Map();
  for (const e of pending) {
    const k = keyOf(e.text);
    if (!k || seenLast.has(k)) continue;
    const prev = byKey.get(k);
    if (!prev || (prev.kind === "fixed" && e.kind === "new")) byKey.set(k, e);
  }
  return [...byKey.values()];
}

function renderGroups(entries) {
  return Object.keys(KINDS)
    .map((k) => {
      const lines = entries.filter((e) => e.kind === k).map((e) => `- ${e.text}`);
      return lines.length ? `${KINDS[k]}\n${lines.join("\n")}` : "";
    })
    .filter(Boolean)
    .join("\n\n");
}

// History lines: "- 2026-12-19 | new | sentence" (uploaded features, newest last in the file).
export function parseHistory(text) {
  const out = [];
  for (const line of String(text ?? "").split("\n")) {
    const m = /^\s*-\s*(\d{4}-\d{2}-\d{2})\s*\|\s*(new|fixed)\s*\|\s*(.+?)\s*$/.exec(line);
    if (m) out.push({ date: m[1], kind: m[2], text: cleanText(m[3]) });
  }
  return out;
}

// "Worth testing": features uploaded in the last 14 days, newest first, at most 5,
// skipping anything already listed under "New in this build".
export function worthTesting(history, listed, now = new Date(), days = WORTH_DAYS, max = WORTH_MAX) {
  const skip = new Set(listed.map((e) => keyOf(e.text)));
  const cutoff = new Date(now.getTime() - days * 86400000).toISOString().slice(0, 10);
  const seen = new Set();
  return history
    .map((h, i) => ({ ...h, i }))
    .filter((h) => h.kind === "new" && h.date >= cutoff)
    .sort((a, b) => (a.date === b.date ? b.i - a.i : a.date < b.date ? 1 : -1))
    .filter((h) => {
      const k = keyOf(h.text);
      if (!k || skip.has(k) || seen.has(k)) return false;
      seen.add(k);
      return true;
    })
    .slice(0, max);
}

// The What to Test text: "New in this build" (New / Fixed) then "Worth testing", within the limit.
export function buildNotes(pending, last = [], limit = LIMIT, history = [], now = new Date()) {
  let entries = dedupe(pending, last);
  const worth = worthTesting(history, entries, now);
  const compose = (list, w, dropped) => {
    const head = `${TOP}\n${list.length ? renderGroups(list) : EMPTY_TEXT}`;
    const parts = [head];
    if (w.length) parts.push(`${WORTH}\n${w.map((e) => `- ${e.text}`).join("\n")}`);
    if (dropped) parts.push(MORE);
    return parts.join("\n\n");
  };
  let w = worth;
  let text = compose(entries, w, 0);
  let dropped = 0;
  // Drop "Worth testing" from the end first, then the newest pending entries.
  while (text.length > limit && w.length) {
    w = w.slice(0, -1);
    text = compose(entries, w, 0);
  }
  while (text.length > limit && entries.length > 1) {
    entries = entries.slice(0, -1);
    dropped++;
    text = compose(entries, w, dropped);
  }
  return { text, entries, dropped };
}

export function replaceBlock(file, text, startMark = START, endMark = END) {
  const s = file.indexOf(startMark);
  const e = file.indexOf(endMark);
  if (s === -1 || e < s) throw new Error(`missing ${startMark} / ${endMark}`);
  return `${file.slice(0, s + startMark.length)}\n${text}\n${file.slice(e)}`;
}

const serialize = (entries) => entries.map((e) => `- ${e.kind}: ${e.text}`).join("\n");

const HEADER_PENDING = `# TestFlight notes: changes waiting for the next build

Chats add one short, plain sentence per user-visible change with
\`node scripts/testflight-notes.mjs add new|fixed "sentence"\`. The next uploaded build lists
exactly these (deduplicated, grouped New / Fixed) and then clears them. No commit hashes, no
internal terms. Nothing user-visible changed: leave it empty ("Small fixes and improvements").
`;

const writePending = (file, entries) =>
  fs.writeFileSync(file, `${HEADER_PENDING}\n${P_START}\n${entries.length ? serialize(entries) + "\n" : ""}${P_END}\n`);

export function run(argv, root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), ".."), now = new Date(), stateDir = process.env.SOCIALHUB_NOTES_STATE || path.join(os.homedir(), ".local/state/socialhub/testflight-notes")) {
  const pendingFile = path.join(root, "apple/TESTFLIGHT_PENDING.md");
  const notesFile = path.join(root, "apple/TESTFLIGHT_NOTES.md");
  const historyFile = path.join(stateDir, "history.md");
  const read = (f) => (fs.existsSync(f) ? fs.readFileSync(f, "utf8") : "");
  const [cmd, ...rest] = argv;
  const history = () => parseHistory(read(historyFile));
  const consumed = () => new Set(history().map((h) => keyOf(h.text)));
  const pending = () => parseEntries(read(pendingFile)).filter((e) => !consumed().has(keyOf(e.text)));
  if (cmd === "add") {
    const [kind, ...words] = rest;
    if (!KINDS[kind]) throw new Error('usage: add new|fixed "sentence"');
    const text = cleanText(words.join(" "));
    if (!text) throw new Error("empty entry");
    writePending(pendingFile, [...pending(), { kind, text }]);
    return text;
  }
  if (cmd === "render") {
    const { text } = buildNotes(pending(), [], LIMIT, history(), now);
    if (text.length > 4000) throw new Error(`notes are ${text.length} characters`);
    if (fs.existsSync(notesFile)) fs.writeFileSync(notesFile, replaceBlock(read(notesFile), text));
    return text;
  }
  if (cmd === "consume") {
    const { entries } = buildNotes(pending(), [], LIMIT, history(), now);
    const day = now.toISOString().slice(0, 10);
    if (entries.length) {
      fs.mkdirSync(stateDir, { recursive: true });
      const old = read(historyFile).trimEnd();
      const add = entries.map((e) => `- ${day} | ${e.kind} | ${e.text}`);
      fs.writeFileSync(historyFile, `${old || "# Uploaded entries by date (feeds consumed list and Worth testing)\n"}\n${add.join("\n")}\n`);
    }
    return `consumed ${entries.length}`;
  }
  if (cmd === "next-build") {
    // Build number = 1, 2, 3 ... per marketing version (App Store Connect needs them to rise within
    // a version). A number is never reused, even when its release fails.
    const version = rest[0];
    if (!/^\d+(\.\d+){1,2}$/.test(version ?? "")) throw new Error("usage: next-build <version>");
    fs.mkdirSync(stateDir, { recursive: true });
    const lock = path.join(stateDir, "build.lock");
    for (let i = 0; ; i++) {
      try { fs.mkdirSync(lock); break; } catch (err) {
        if (err.code !== "EEXIST" || i > 200) throw err;
        if (i === 100) fs.rmSync(lock, { recursive: true, force: true }); // stale after ~10 s
        Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 100);
      }
    }
    try {
      const file = path.join(stateDir, `build-${version}`);
      const next = (parseInt(read(file).trim(), 10) || 0) + 1;
      fs.writeFileSync(file, `${next}\n`);
      return String(next);
    } finally {
      fs.rmSync(lock, { recursive: true, force: true });
    }
  }
  throw new Error("usage: testflight-notes.mjs add|render|consume|next-build");
}

if (process.argv[1] && fileURLToPath(import.meta.url) === path.resolve(process.argv[1])) {
  try {
    console.log(run(process.argv.slice(2)));
  } catch (err) {
    console.error(err.message);
    process.exit(1);
  }
}
