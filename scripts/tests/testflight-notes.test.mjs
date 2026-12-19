import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { buildNotes, cleanText, dedupe, parseEntries, parseHistory, worthTesting, run, EMPTY_TEXT, LIMIT } from "../testflight-notes.mjs";

test("cleanText removes hashes and check marks, ends with a period", () => {
  assert.equal(cleanText("Fixed the crash (commit 5d5eb4045) ✓"), "Fixed the crash.");
  assert.equal(cleanText("Plain sentence about a face."), "Plain sentence about a face.");
  assert.equal(cleanText("Added a decade of dead beef"), "Added a decade of dead beef.");
});

test("dedupe within pending, ignoring case and punctuation; new wins over fixed", () => {
  const out = dedupe([
    { kind: "fixed", text: "Posting works again." },
    { kind: "new", text: "posting works again" },
    { kind: "fixed", text: "Posting works again!" },
  ]);
  assert.equal(out.length, 1);
  assert.equal(out[0].kind, "new");
});

test("entries already listed in the last uploaded build are dropped", () => {
  const last = [{ kind: "new", text: "Group invite links." }];
  const { text } = buildNotes(
    [{ kind: "new", text: "Group invite links" }, { kind: "fixed", text: "Videos play with sound." }],
    last,
  );
  assert.equal(text, "New in this build\nFixed\n- Videos play with sound.");
});

test("grouped New then Fixed; empty gives the fallback", () => {
  const { text } = buildNotes([{ kind: "fixed", text: "A." }, { kind: "new", text: "B." }]);
  assert.equal(text, "New in this build\nNew\n- B.\n\nFixed\n- A.");
  const empty = `New in this build\n${EMPTY_TEXT}`;
  assert.equal(buildNotes([]).text, empty);
  assert.equal(buildNotes([{ kind: "new", text: "X." }], [{ kind: "new", text: "x" }]).text, empty);
});

test("stays within the limit and says so when entries are dropped", () => {
  const many = Array.from({ length: 80 }, (_, i) => ({
    kind: i % 2 ? "new" : "fixed",
    text: `Entry number ${i} ${"word ".repeat(30)}`.trim() + ".",
  }));
  const { text, dropped } = buildNotes(many);
  assert.ok(text.length <= LIMIT, String(text.length));
  assert.ok(dropped > 0 && text.endsWith("And more small improvements."));
});

test("parseEntries reads only marked new/fixed lines", () => {
  const e = parseEntries("intro\n<!-- pending:start -->\n- new: One\n- other: no\n- fixed: Two\n<!-- pending:end -->");
  assert.deepEqual(e.map((x) => x.kind), ["new", "fixed"]);
});

test("entries are consumed only after an upload and are never listed twice", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "tfn-"));
  const state = path.join(root, "state");
  fs.mkdirSync(path.join(root, "apple"));
  fs.writeFileSync(
    path.join(root, "apple/TESTFLIGHT_NOTES.md"),
    "x\n<!-- what-to-test:start -->\nold\n<!-- what-to-test:end -->\n",
  );
  const day1 = new Date("2026-12-19T12:00:00Z");
  const day2 = new Date("2026-12-21T12:00:00Z");
  const r = (args, now = day1) => run(args, root, now, state);
  r(["add", "new", "Group invite links."]);
  r(["add", "fixed", "Videos play with sound."]);
  r(["render"]); // a failed upload consumes nothing
  r(["render"]);
  assert.match(
    fs.readFileSync(path.join(root, "apple/TESTFLIGHT_NOTES.md"), "utf8"),
    /New in this build\nNew\n- Group invite links\.\n\nFixed\n- Videos play with sound\./,
  );
  assert.equal(r(["consume"]), "consumed 2");
  assert.equal(r(["consume"]), "consumed 0"); // nothing twice
  r(["add", "new", "Group invite links."], day2); // repeat of the uploaded build
  r(["add", "fixed", "Posting works again."], day2);
  assert.ok(!fs.readFileSync(path.join(root, "apple/TESTFLIGHT_PENDING.md"), "utf8").includes("Videos play")); // pruned
  assert.equal(
    r(["render"], day2),
    "New in this build\nFixed\n- Posting works again.\n\nWorth testing\n- Group invite links.",
  );
  r(["consume"], day2);
  assert.equal(r(["render"], day2), `New in this build\n${EMPTY_TEXT}\n\nWorth testing\n- Group invite links.`);
  assert.ok(!r(["render"], new Date("2027-01-20T00:00:00Z")).includes("Worth testing"));
});

test("Worth testing: last 14 days, newest first, max 5, skips what is listed above", () => {
  const h = parseHistory(
    ["- 2026-12-01 | new | Too old.", ...[10, 11, 12, 13, 14, 15, 16].map((d) => `- 2026-12-${d} | new | Feature ${d}.`)].join("\n"),
  );
  const w = worthTesting(h, [{ kind: "new", text: "Feature 16." }], new Date("2026-12-17T00:00:00Z"));
  assert.deepEqual(w.map((x) => x.text), ["Feature 15.", "Feature 14.", "Feature 13.", "Feature 12.", "Feature 11."]);
});

test("the whole text stays within the limit with Worth testing", () => {
  const history = Array.from({ length: 5 }, (_, i) => ({ date: "2026-12-18", kind: "new", text: `Old ${i} ${"x ".repeat(100)}.` }));
  const big = Array.from({ length: 40 }, (_, i) => ({ kind: "new", text: `Item ${i} ${"word ".repeat(40)}`.trim() + "." }));
  const { text } = buildNotes(big, [], LIMIT, history, new Date("2026-12-19T00:00:00Z"));
  assert.ok(text.length <= LIMIT);
  assert.ok(text.startsWith("New in this build"));
});

test("build numbers count 1, 2, 3 per marketing version and restart for a new version", () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "tfn-"));
  const state = path.join(root, "state");
  const n = (v) => run(["next-build", v], root, new Date(), state);
  assert.deepEqual([n("0.3.0"), n("0.3.0"), n("0.3.0")], ["1", "2", "3"]);
  assert.equal(n("0.4.0"), "1");
  assert.equal(n("0.3.0"), "4");
  assert.throws(() => n("latest"));
});
