// What a red test means for a web release (Marco, 26 Dec 2026, receipt 343c2c2cb5b42e99). Only the red test is
// repeated, at once, a fixed number of times on the release and on the live version:
//   red on live too, and not clearly more often on the release  -> does not block
//   green in all repeats on the release                         -> does not block, goes on the unstable list
//   anything else                                               -> blocks
// Tests on privacy, encryption, sign-in and sign-up, sending, payments and data loss never go on that list: a red one
// blocks, unless its cause is written down (frontend/tests/web-release-known.json) and live is red as well.
// The unstable list excuses nothing by itself and skips nothing: its tests run everywhere as before. It is the repair
// list: owner, task and date. An entry that is overdue no longer excuses a red run.
//
//   node scripts/ci/flaky.mjs report                          open and overdue entries
//   node scripts/ci/flaky.mjs repaired "ID" COMMIT            closes an entry; it stays in the file
import { closeSync, mkdirSync, openSync, readFileSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { setTimeout as sleep } from 'node:timers/promises';
import { ancestor, fetchBranches, git, isSha, log, sha, state } from './github.mjs';

export const REPEATS = 20;
/** Red in all of these on both sides: the same state on live, no need for the full number. */
export const FIRST = 3;
export const REPAIR_DAYS = 3;
export const listFile = join(state, 'release-unstable.json');

const clean = (row) => row.replace(/\x1b\[[0-9;]*m/g, '').replace(/\r$/, '');
const result = /^\s*(✓|✘|×)\s+\d+\s+\[([\w-]+)\]\s+›\s+((?:[\w.-]+\/)*[\w.-]+\.spec\.ts):(\d+:\d+)\s+›\s+(.*?)(?:\s+\(repeat[^)]*\))?(?:\s+\(retry #\d+\))?\s+\(\d[\d.]*(?:ms|s|m|h)\)\s*$/u;

/** id -> { red, total } for every finished test in the output of the list reporter. */
export function counts(text) {
  const found = new Map();
  for (const row of text.split('\n')) {
    const match = clean(row).match(result);
    if (!match) continue;
    const id = `${match[3].replace(/^(?:frontend\/)?(?:tests\/)?/, 'tests/')} › ${match[5]} [${match[2]}]`;
    const entry = found.get(id) ?? { red: 0, total: 0 };
    entry.total++;
    if (match[1] !== '✓') entry.red++;
    entry.at = `${match[3]}:${match[4]}`.replace(/^(?:frontend\/)?(?:tests\/)?/, '');
    found.set(id, entry);
  }
  return found;
}
export const redTests = (text) => [...counts(text)].filter(([, { red }]) => red).map(([id]) => id);

/** Printed by scripts/e2b/suite.sh after the last screen test; without it the machine stopped on the way. */
export const finishedMark = '=== screen tests finished';
export const finished = ({ code, text }) => [0, 1].includes(code) && text.includes(finishedMark)
  && !text.split('\n').some((row) => /^\s+\d+ (?:interrupted|did not run)\s*$/.test(clean(row)));
const unitRed = (text) => redTests(text).filter((id) => id.startsWith('tests/unit/'));

/**
 * One part of the check on its own machine. A machine that breaks is replaced for this part only; the other parts
 * keep their results. A red unit test is a real result and never repeated away. Every red test of every attempt counts.
 */
export async function runPart(run, { done = finished, note = log, name = 'part' } = {}) {
  const red = new Map();
  let last;
  for (let attempt = 1; ; attempt++) {
    const one = await run();
    for (const [id, entry] of counts(one.text)) if (entry.red) red.set(id, entry.at);
    const complete = done(one);
    // Two machines that stop in the same check (types, unit tests, build) found a fault, not a broken machine.
    const step = [...one.text.matchAll(/=== (web lint and type checks|tsc|unit specs|web unit specs|production build|web model policy)/g)].at(-1)?.[1];
    const fault = step && step === last;
    last = step;
    if (complete || fault || unitRed(one.text).length || attempt === (one.code === 124 ? 2 : 3)) return { ...one, complete, red, attempts: attempt };
    note(`${name}: no complete result from this machine (exit ${one.code}); repeating only this part on a new one`);
  }
}

/** How a Playwright command selects exactly these tests. */
export function selection(ids, repeat) {
  const parts = ids.map((id) => id.match(/^(.*?\.spec\.ts) › (.*) \[([\w-]+)\]$/));
  const unique = (list) => [...new Set(list)];
  const title = (text) => text.replaceAll(' › ', ' ').replace(/[.*+?^${}()|[\]\\/]/g, '\\$&');
  return [...unique(parts.map(([, file]) => file)), ...unique(parts.map(([, , , project]) => `--project=${project}`)),
    '--grep', unique(parts.map(([, , text]) => title(text))).join('|'), `--repeat-each=${repeat}`];
}

/** Red tests on at most 12 machines. A test keeps all its screen sizes on one machine: a selection is every named title in
 * every named size, so splitting them made two machines run both (26 Dec 2026: 33 slow tests took 15 minutes). */
export function groups(ids, titles = 2) {
  const byTitle = new Map();
  for (const id of ids) { const title = id.replace(/ \[[\w-]+\]$/, ''); byTitle.set(title, [...(byTitle.get(title) ?? []), id]); }
  const all = [...byTitle].sort(([a], [b]) => a.localeCompare(b)).map(([, same]) => same);
  const count = Math.min(12, Math.ceil(all.length / titles));
  return Array.from({ length: count }, (_, n) => all.filter((_, i) => i % count === n).flat());
}

/** Chance of at least this many red runs on the release if both versions were equally unreliable (Fisher, one-sided). */
export function chance(release, live) {
  const choose = (n, k) => { let value = 1; for (let i = 1; i <= k; i++) value = value * (n - k + i) / i; return value; };
  const [red, all] = [release.red + live.red, release.total + live.total];
  let sum = 0;
  for (let k = release.red; k <= Math.min(red, release.total); k++) if (red - k <= live.total) sum += choose(release.total, k) * choose(live.total, red - k);
  return sum / choose(all, red);
}

/** The error text of every red run in a log: test id -> [text]. */
export function errorsOf(log) {
  const errors = new Map();
  let id = null;
  for (const raw of log.replace(/\x1b\[[0-9;]*m/g, '').replace(/\r/g, '').split('\n')) {
    const head = raw.match(/^ {2}\d+\) \[([\w-]+)\] › ((?:tests\/)?\S+\.spec\.ts):\d+:\d+ › (.*?)[\s─]*$/u);
    if (head) { id = `${head[2]} › ${head[3]} [${head[1]}]`; errors.set(id, [...(errors.get(id) ?? []), '']); }
    else if (/^ {2}\d+ (failed|passed|flaky|skipped|interrupted|did not run)\b|^E2B /.test(raw)) id = null;
    else if (id) { const all = errors.get(id); all[all.length - 1] += `${raw.trim()} `; }
  }
  return errors;
}

/** Explained red runs of a sensitive test (Marco, 26 Dec 2026, receipt 03adcf7380e4792c): "if something already has been broken on
 * production and it's still broken on development, that shouldn't block a new release." The entry names the test, words of
 * its error message, the cause, the fix, an owner and a repair date. It holds only for red runs with that message: any other
 * red run of the release is unexplained. An overdue entry holds no longer. */
export function explanation(entries, { id, before, release, live, now = new Date() }) {
  const entry = entries.find((one) => one.id === id);
  if (!entry) return null;
  for (const field of ['cause', 'fix', 'owner']) if (!String(entry[field] ?? '').trim()) throw new Error(`Explained test without ${field}: ${id}`);
  if (!entry.error?.length || !/^\d{4}-\d\d-\d\d$/.test(entry.due ?? '')) throw new Error(`Explained test without its error message or repair date: ${id}`);
  const same = (texts) => texts.flatMap((text) => errorsOf(text).get(id) ?? []).filter((text) => entry.error.every((words) => text.includes(words))).length;
  return { line: `${entry.cause}; fix: ${entry.fix}; owner ${entry.owner}, repair by ${entry.due}`, overdue: entry.due < day(now), before: same(before), release: same(release), live: same(live) };
}

/** The decision for one red test. `known`: its written cause, if any; `overdue`: it should have been repaired by now. */
export function decide({ guarded, known, overdue, release, live, repeats = REPEATS, explained = null, before = 0 }) {
  const says = `release ${release.red} of ${release.total} red, live ${live.total ? `${live.red} of ${live.total} red` : 'does not have this test'}`;
  const same = release.total >= FIRST && live.total >= FIRST && release.red === release.total && live.red === live.total;
  if (release.total < repeats && !same) return { blocks: true, kind: 'no result', why: `the repeats gave no complete result (${says})` };
  const worse = release.red > 0 && (!live.red || chance(release, live) < 0.05);
  if (worse) return { blocks: true, kind: 'worse', why: `worse than live: ${says}` };
  if (guarded && explained && !(known && live.red)) {
    const no = explained.overdue ? 'its repair is overdue'
      : explained.before !== before || explained.release !== release.red ? 'the release is also red with another message'
        : !explained.live ? 'live is not red with this message'
          : release.red * live.total > explained.live * release.total ? 'the release is red more often than live' : null;
    return no ? { blocks: true, kind: 'sensitive', why: `sensitive test, its written cause does not hold here (${no}): ${says}` }
      : { blocks: false, kind: 'explained', why: `explained, live has it too: ${explained.line}; with this message: release ${release.red} of ${release.total}, live ${explained.live} of ${live.total}` };
  }
  if (guarded && !(known && live.red)) return { blocks: true, kind: 'sensitive', why: `sensitive test, its cause must be clear first: ${says}` };
  if (live.red) return { blocks: false, kind: 'live too', why: `${known ? `${known}; ` : ''}live is red too: ${says}` };
  if (live.total < repeats && live.total) return { blocks: true, kind: 'no result', why: `live gave no complete result (${says})` };
  if (overdue) return { blocks: true, kind: 'overdue', why: `unreliable, and its repair is overdue: ${says}` };
  return { blocks: false, kind: 'unstable', why: `unreliable: ${says}` };
}

const add = (into, text) => { for (const [id, { red, total }] of counts(text)) { const entry = into.get(id) ?? { red: 0, total: 0 }; entry.red += red; entry.total += total; into.set(id, entry); } };
/** Repeats the red tests on both versions and decides each one. `repeat(side, ids, times)` -> list of { text }. */
export async function judge({ red, repeat, guarded, known, overdue, repeats = REPEATS, first = FIRST, explained = [], before = [] }) {
  const texts = { release: [], live: [] };
  const seen = { release: new Map(), live: new Map() };
  const both = async (ids, times) => {
    if (!ids.length || times < 1) return;
    const [release, live] = await Promise.all([repeat('release', ids, times), repeat('live', ids, times)]);
    release.forEach(({ text }) => { texts.release.push(text); add(seen.release, text); });
    live.forEach(({ text }) => { texts.live.push(text); add(seen.live, text); });
  };
  const of = (side, id) => seen[side].get(id) ?? { red: 0, total: 0 };
  const sameState = (id) => ['release', 'live'].every((side) => of(side, id).total >= first && of(side, id).red === of(side, id).total);
  await both(red, first);
  await both(red.filter((id) => !sameState(id)), repeats - first);
  const redBefore = new Map();
  before.forEach((text) => add(redBefore, text));
  return red.map((id) => ({ id, ...decide({ explained: explanation(explained, { id, before, ...texts }), before: redBefore.get(id)?.red ?? 0, guarded: guarded(id), known: known(id), overdue: overdue(id), release: of('release', id), live: of('live', id), repeats }) }));
}

const day = (date) => date.toISOString().slice(0, 10);
export const isOverdue = (list, id, now = new Date()) => list.tests.some((entry) => entry.id === id && entry.status === 'open' && entry.due < day(now));
/** Adds one red-and-green test. An open entry keeps its date: being red again does not buy time. */
export function noted(list, { id, why, release, owner, now = new Date() }) {
  const open = list.tests.find((entry) => entry.id === id && entry.status === 'open');
  if (open) { open.seen = [...new Set([...open.seen, release])]; return open; }
  const entry = { id, status: 'open', since: day(now), due: day(new Date(now.getTime() + REPAIR_DAYS * 86_400_000)), owner,
    task: 'Find out why this test is sometimes red and repair the test or the app. Not by deleting, skipping or weakening it.', why, seen: [release] };
  list.tests.push(entry);
  return entry;
}
/** Closes an entry. It is never removed, and only a commit that is on dev or main and changed the web app closes it. */
export function repaired(list, id, commit, { landed, files, now = new Date() }) {
  const entry = list.tests.find((one) => one.id === id && one.status === 'open');
  if (!entry) throw new Error(`No open entry: ${id}`);
  if (!landed) throw new Error('The repair is not on dev or main yet');
  if (!files.some((file) => file.startsWith('frontend/'))) throw new Error('That commit changed nothing in the web app or its tests');
  return Object.assign(entry, { status: 'repaired', repaired: day(now), commit });
}
export const report = (list, now = new Date()) => {
  const open = list.tests.filter((entry) => entry.status === 'open').sort((a, b) => a.due.localeCompare(b.due));
  return [`Unreliable tests waiting for repair: ${open.length}`, ...open.map((entry) => `  ${isOverdue(list, entry.id, now) ? 'OVERDUE' : 'due'} ${entry.due}, owner ${entry.owner}: ${entry.id} (${entry.why})`)];
};

export const readList = (file = listFile) => { try { return JSON.parse(readFileSync(file, 'utf8')); } catch (error) { if (error.code !== 'ENOENT') throw error; return { tests: [] }; } };
/** One writer at a time: releases are checked in parallel. */
export async function changeList(change, file = listFile) {
  mkdirSync(dirname(file), { recursive: true, mode: 0o700 });
  const lock = `${file}.lock`;
  for (let n = 0; ; n++) {
    try { closeSync(openSync(lock, 'wx')); break; } catch (error) { if (error.code !== 'EEXIST' || n > 100) throw error; await sleep(100); }
  }
  try {
    const list = readList(file);
    const value = change(list);
    writeFileSync(`${file}.new`, `${JSON.stringify(list, null, 2)}\n`, { mode: 0o600 });
    renameSync(`${file}.new`, file);
    return value;
  } finally { rmSync(lock, { force: true }); }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [command, id, commit, ...extra] = process.argv.slice(2);
  if (command === 'report' && !id) report(readList()).forEach((line) => console.log(line));
  else if (command === 'repaired' && isSha(commit ?? '') && !extra.length) {
    fetchBranches();
    const landed = ['origin/dev', 'origin/main'].some((branch) => ancestor(commit, sha(branch)));
    await changeList((list) => repaired(list, id, commit, { landed, files: git('show', '--format=', '--name-only', commit).split('\n') }));
    log(`Repaired: ${id}`);
  } else { console.error('usage: flaky.mjs report | repaired "ID" COMMIT'); process.exit(2); }
}
