// Which real-backend failures may a server release carry? (Marco, 24 Dec 2026, receipt cd7bcb2113460551:
// "if something already has been broken on production and it's still broken on development, that
// shouldn't block a new release. But of course, it's important that you actually fix these broken tests.")
//
// A failing test is excused only when ALL of this holds:
//   - the same test also failed in a complete run of the current main (= production) in the same release check;
//   - it is on tests/release-excused.json, which only shrinks, and the release does not contain its fix;
//   - it is not about payments, login or privacy, and not a core flow (tests/core-flows.json: they gate
//     every promotion, owner, 22 Dec 2026).
// One release may differ: tests/release-exceptions.json names an exact release and main with Marco's
// receipt. There the repaired web tests run on both, and a failure that main has too is excused in any
// area, listed or not. A test that fails now and then may pass on main by chance, so there main repeats
// it too; only a real failure of main in a complete run counts.
// Everything else blocks: a failure only on the release (it is repeated to tell flaky from real, and
// blocks either way), a missing result, tests that did not run, a timeout, a lost sandbox.
//
//   node scripts/ci/release-red.mjs check [BASE]   validate the list, and refuse growth against BASE (git ref)
//   node scripts/ci/release-red.mjs report         what is still open, app bugs first
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { isDeepStrictEqual } from 'node:util';
import { isOverdue, judge as judgeReds } from './flaky.mjs';
import { isCore } from './quarantine.mjs';

export const excusedPath = 'tests/release-excused.json';
export const exceptionsPath = 'tests/release-exceptions.json';
const guarded = new Set(['payments', 'login', 'privacy']);
const areas = new Set([...guarded, 'other']);
const causes = new Set(['app bug', 'outdated test', 'unknown']);
const statuses = new Set(['open', 'fixed']);

const clean = (row) => row.replace(/\x1b\[[0-9;]*m/g, '').replace(/\r$/, '');
const resultLine = /^\s*(✓|✘|×|-)\s+\d+\s+\[([\w-]+)\]\s+›\s+(?:tests\/real\/)?((?:[\w.-]+\/)*[\w.-]+\.spec\.ts):\d+:\d+\s+›\s+(.*?)(?:\s+\(\d[\d.]*(?:ms|s|m)\))?\s*$/u;

/** Results of one Playwright run (list reporter). `complete`: every planned test has a result. */
export function readRun({ code, text }) {
  const results = new Map();
  const counts = { passed: 0, failed: 0 };
  const seen = { passed: 0, failed: 0, skipped: 0 };
  let other = 0;
  for (const raw of text.split('\n')) {
    const row = clean(raw);
    const test = row.match(resultLine);
    if (test) {
      const status = test[1] === '✓' ? 'passed' : test[1] === '-' ? 'skipped' : 'failed';
      results.set(`${test[3]} › ${test[4]} [${test[2]}]`, status);
      seen[status]++;
      continue;
    }
    const count = row.match(/^\s+(\d+) (passed|failed|flaky|interrupted|did not run)(?: \([\d.]+(?:ms|s|m|h)\))?\s*$/);
    if (count && count[2] in counts) counts[count[2]] = Number(count[1]);
    else if (count) other += Number(count[1]);
  }
  const complete = (code === 0 || code === 1) && other === 0 && counts.passed + counts.failed > 0
    && (code === 1) === (counts.failed > 0) && seen.failed === counts.failed && seen.passed === counts.passed;
  return { code, complete, results };
}

/** Every test that failed at least once, also when a repeat of it passed. */
export const everFailed = (text) => new Set(text.split('\n').flatMap((row) => {
  const test = clean(row).match(resultLine);
  return test && !['✓', '-'].includes(test[1]) ? [`${test[3]} › ${test[4]} [${test[2]}]`] : [];
}));

/** Spec names (no folder or extension) that a complete run passed without one failure. */
export function greenSpecs(run) {
  if (!run.complete) return [];
  const specs = new Map();
  for (const [id, status] of run.results) {
    const name = id.split('.spec.ts › ')[0].replace(/^.*\//, '');
    specs.set(name, (specs.get(name) ?? true) && status !== 'failed');
  }
  return [...specs].filter(([, green]) => green).map(([name]) => name);
}

const merge = (runs) => new Map(runs.flatMap((run) => [...run.results]));
export const failures = (runs) => [...merge(runs)].filter(([, status]) => status === 'failed').map(([id]) => id).sort();

const repairable = (file) => /^frontend\/tests\/real\/[\w.-]+\.ts$/.test(file ?? '');
/** Marco's exception for exactly this release over exactly this main, or null. */
export function exceptionFor(all, release, main) {
  const found = all.releases.filter((entry) => entry.release === release && entry.main === main);
  if (!found.length) return null;
  const [entry] = found;
  if (found.length > 1 || !/^[0-9a-f]{16}$/.test(entry.receipt ?? '') || !/^[0-9a-f]{40}$/.test(entry.tests_from ?? '')
    || !entry.files?.length || !entry.files.every(repairable)
    || !(entry.more_tests ?? []).every(({ from, file, why }) => /^[0-9a-f]{40}$/.test(from ?? '') && repairable(file) && why)) {
    throw new Error(`${exceptionsPath}: bad entry for ${release}`);
  }
  return entry;
}

/** Whether a text file of the app only gained texts: every old text is still there, unchanged. */
export function onlyAddsTexts(file, before, after) {
  if (file.endsWith('.xcstrings')) {
    const [{ strings: old, ...rest }, { strings: now, ...restNow }] = [before, after].map((text) => JSON.parse(text));
    return isDeepStrictEqual(rest, restNow) && Object.entries(old).every(([key, value]) => isDeepStrictEqual(value, now[key]));
  }
  if (!file.endsWith('/Strings.generated.swift')) return false;
  const lines = after.split('\n');
  let at = 0;
  for (const line of before.split('\n')) {
    at = lines.indexOf(line, at) + 1;
    if (!at) return false;
  }
  return true;
}

/** `contains(commit)`: whether the release contains that commit. `exception`: see exceptionFor.
 *  `mainAlso`: tests that failed in further complete runs of the same main. */
export function judge({ release, main, list, core, contains, exception = null, mainAlso = new Set() }) {
  const problems = [];
  release.forEach((run, n) => { if (!run.complete) problems.push(`web-core part ${n + 1} of the release gave no complete result (exit ${run.code})`); });
  const failed = failures(release);
  if (failed.length) main.forEach((run, n) => { if (!run.complete) problems.push(`web-core part ${n + 1} of main gave no complete result (exit ${run.code})`); });
  const onMain = merge(main);
  const entries = new Map(list.tests.map((entry) => [entry.id, entry]));
  const excused = [];
  const blocked = [];
  for (const id of failed) {
    const entry = entries.get(id);
    const before = mainAlso.has(id) ? 'failed' : onMain.get(id);
    const why = before !== 'failed' ? `only on the release (main: ${before ?? 'no result'})`
      : entry?.fixed_in && contains(entry.fixed_in) ? `fixed in ${entry.fixed_in}, which this release contains`
        : exception ? null
          : !entry ? `not on ${excusedPath}`
            : guarded.has(entry.area) || !areas.has(entry.area) ? `${entry.area ?? 'no area'}: always blocks`
              : isCore(core, 'web', `frontend/tests/real/${id}`) ? 'core flow: always blocks'
                : null;
    if (why) blocked.push({ id, why, new: before !== 'failed' });
    else excused.push(entry ?? { id, area: 'not listed', cause: 'unknown', owner: 'none yet', status: 'open' });
  }
  return { ok: !problems.length && !blocked.length, problems, blocked, excused };
}

/**
 * A web release (Marco, 26 Dec 2026, receipt 343c2c2cb5b42e99): only the red tests run again, three machines of each version with
 * two runs each. Changes `verdict`; returns the unreliable ones. What always blocks (payments, sign-in, privacy, core
 * flows on the list, a fixed test that is red again) is not touched, except a test whose cause is written down in
 * tests/web-release-explained.json: explanation() in flaky.mjs says when that holds. `before`: the logs of the first run.
 */
export async function repeatWebReds({ verdict, list, sensitive, unstable, ownerOf, repeat, explained = [], before = [] }) {
  const written = new Set(explained.map(({ id }) => id));
  const open = verdict.blocked.filter((entry) => entry.new || entry.why.startsWith('not on ')
    // An explained test that is red on both at once: whether its explanation holds is decided below.
    || (written.has(`tests/real/${entry.id}`) && !entry.why.startsWith('fixed in ')));
  if (!open.length) return [];
  const name = (entry) => `tests/real/${entry.id}`;
  const causes = new Map(list.tests.filter(({ cause }) => cause !== 'unknown').map((entry) => [name(entry), `${entry.cause}, owner ${entry.owner}`]));
  const decided = await judgeReds({ red: open.map(name), repeats: 6, first: 6, explained, before, guarded: (id) => written.has(id) || sensitive(id), known: (id) => causes.get(id), overdue: (id) => isOverdue(unstable, id), repeat });
  open.forEach((entry, n) => {
    Object.assign(entry, { why: decided[n].why, new: false });
    if (decided[n].blocks) return;
    verdict.blocked.splice(verdict.blocked.indexOf(entry), 1);
    verdict.excused.push({ id: entry.id, area: 'web release', cause: decided[n].why, status: 'open', owner: ownerOf(name(entry)) });
  });
  verdict.ok = !verdict.problems.length && !verdict.blocked.length;
  return decided.filter(({ kind }) => kind === 'unstable');
}

export function validate(list, base = null) {
  const problems = [];
  const seen = new Set();
  for (const entry of list.tests) {
    const name = entry.id ?? JSON.stringify(entry).slice(0, 120);
    if (typeof entry.id !== 'string' || !/\.spec\.ts › .+ \[[\w-]+\]$/.test(entry.id)) problems.push(`Bad id: ${name}`);
    if (seen.has(entry.id)) problems.push(`Listed twice: ${name}`);
    seen.add(entry.id);
    if (!areas.has(entry.area)) problems.push(`Area must be one of ${[...areas].join(', ')}: ${name}`);
    if (!causes.has(entry.cause)) problems.push(`Cause must be one of ${[...causes].join(', ')}: ${name}`);
    if (!statuses.has(entry.status)) problems.push(`Status must be open or fixed: ${name}`);
    if (!entry.owner) problems.push(`No owner chat: ${name}`);
    if ((entry.status === 'fixed') !== /^[0-9a-f]{40}$/.test(entry.fixed_in ?? '')) problems.push(`"fixed" needs the full fixed_in commit, "open" has none: ${name}`);
  }
  if (base) {
    const old = new Map(base.tests.map((entry) => [entry.id, entry]));
    for (const entry of list.tests) {
      const before = old.get(entry.id);
      if (!before) problems.push(`The list only gets shorter; new entry: ${entry.id}`);
      else {
        if (before.status === 'fixed' && entry.fixed_in !== before.fixed_in) problems.push(`A fixed test stays fixed: ${entry.id}`);
        if (guarded.has(before.area) && entry.area !== before.area) problems.push(`${before.area} stays ${before.area}: ${entry.id}`);
      }
    }
  }
  return problems;
}

function main() {
  const [command, ref] = process.argv.slice(2);
  const list = JSON.parse(readFileSync(excusedPath, 'utf8'));
  if (command === 'check') {
    let base = null;
    try { if (ref) base = JSON.parse(execFileSync('git', ['show', `${ref}:${excusedPath}`], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] })); } catch { /* the commit that starts the list */ }
    const problems = validate(list, base);
    for (const problem of problems) console.error(`release-excused: ${problem}`);
    if (problems.length) process.exit(1);
    console.log(`release-excused: ${list.tests.length} entries${base ? ` (was ${base.tests.length})` : ''}`);
  } else if (command === 'report') {
    const open = list.tests.filter((entry) => entry.status === 'open').sort((a, b) => a.cause.localeCompare(b.cause));
    console.log(`release-excused: ${list.tests.length} listed, ${open.length} open`);
    for (const entry of open) console.log(`${entry.cause} | ${entry.area} | ${entry.owner} | ${entry.id} | ${entry.note ?? ''}`);
  } else { console.error('usage: release-red.mjs check [BASE] | report'); process.exit(2); }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) main();
