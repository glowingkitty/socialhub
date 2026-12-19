#!/usr/bin/env node
// Daily SocialHub test run: the one place that ties the two halves together.
//
//   node scripts/daily/daily.mjs start [--date YYYY-MM-DD] [--no-e2b]   timer, 21:00 UTC
//   node scripts/daily/daily.mjs collect [--wait-minutes N]             timer, every 20 min overnight
//   node scripts/daily/daily.mjs status [--date YYYY-MM-DD]             print the stored result
//   node scripts/daily/daily.mjs rerun --only "kit,iphone:ChatsUITests,macos:X/testY" [--sha SHA]
//   node scripts/daily/daily.mjs rerun-result RUN_ID                    print what a rerun found
//                                       (the sha must be on GitHub: main, or `dev` for unmerged work)
//
// start     records the day, dispatches the sharded Apple workflow on GitHub (macOS runners), then runs the
//           E2B suites (scripts/nightly-tests.sh through the dev host's start script) and collects.
// collect   finishes the day's record once the Apple run has ended: downloads its summary artifact, adds the
//           E2B results, and writes the final result file. Safe to run any number of times.
//
// One result file per day: $SOCIALHUB_DAILY_DIR/results/YYYY-MM-DD.json (default
// ~/.local/state/socialhub-daily). The dev connector reads it (`daily_test_runs repo=socialhub`) and the
// morning job (openmates-dev-mcp/socialhub_daily.py) acts on it. Nothing heavy runs on the dev host: this
// script only calls `gh`, `git` and the E2B wrapper. Plain Node, no dependencies.
import { execFileSync, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { join } from 'node:path';

const REPO = process.env.SOCIALHUB_GITHUB_REPO ?? 'glowingkitty/socialhub';
const HOME = homedir();
const DIR = process.env.SOCIALHUB_DAILY_DIR ?? join(HOME, '.local/state/socialhub-daily');
const RESULTS = join(DIR, 'results');
const MAIN = process.env.SOCIALHUB_MAIN_CHECKOUT ?? join(HOME, 'projects/socialhub');
const NIGHTLY_START = process.env.SOCIALHUB_NIGHTLY_START ?? join(HOME, '.local/libexec/socialhub-nightly-tests-start.sh');
const WORKFLOW = 'apple-daily.yml';
const API_VERSION = ['-H', 'X-GitHub-Api-Version: 2026-03-10'];

const args = process.argv.slice(2);
const command = args.shift();
const flag = (name, fallback = '') => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? (args[i + 1]?.startsWith('--') || args[i + 1] === undefined ? 'true' : args[i + 1]) : fallback;
};

const log = (message) => console.log(`daily: ${message}`);
const gh = (...a) => execFileSync('gh', a, { encoding: 'utf8', timeout: 60_000, stdio: ['ignore', 'pipe', 'pipe'] });
const ghJson = (...a) => JSON.parse(gh('api', ...a));

/** Berlin calendar date a report is for: the morning that follows an evening start. */
function reportDate(now = new Date()) {
  const berlin = new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Berlin', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', hour12: false })
    .formatToParts(now).reduce((o, p) => ({ ...o, [p.type]: p.value }), {});
  const day = new Date(Date.UTC(+berlin.year, +berlin.month - 1, +berlin.day + (+berlin.hour >= 12 ? 1 : 0)));
  return day.toISOString().slice(0, 10);
}

const file = (date) => join(RESULTS, `${date}.json`);
function load(date) {
  try { return JSON.parse(readFileSync(file(date), 'utf8')); } catch { return null; }
}
function save(record) {
  mkdirSync(RESULTS, { recursive: true });
  const tmp = `${file(record.date)}.tmp`;
  writeFileSync(tmp, `${JSON.stringify(record, null, 1)}\n`);
  renameSync(tmp, file(record.date));
}
const names = () => { mkdirSync(RESULTS, { recursive: true }); return readdirSync(RESULTS).filter((n) => n.endsWith('.json')).sort(); };
const open = () => names().reverse().sort().reverse().map((n) => load(n.replace(/\.json$/, ''))).find((r) => r && r.finalization !== 'final');
const previousSha = (date) => names().filter((n) => n < `${date}.json`).map((n) => load(n.replace(/\.json$/, ''))).filter((r) => r?.sha).pop()?.sha;

// ---------------------------------------------------------------- start

function mainSha() {
  return ghJson(`repos/${REPO}/git/ref/heads/main`).object.sha;
}

function dispatchApple(record) {
  const body = JSON.stringify({ ref: 'main', inputs: { source_commit: record.sha, date: record.date } });
  const out = spawnSync('gh', ['api', `repos/${REPO}/actions/workflows/${WORKFLOW}/dispatches`, '--method', 'POST', ...API_VERSION, '--input', '-'],
    { input: body, encoding: 'utf8', timeout: 60_000 });
  if (out.status !== 0) {
    record.apple = { state: 'not-started', error: (out.stderr || out.stdout || '').trim().slice(0, 300) };
    return;
  }
  let id = '';
  try { id = String(JSON.parse(out.stdout || '{}').workflow_run_id ?? ''); } catch { /* no body: found by title below */ }
  record.apple = { state: 'dispatched', run_id: id, dispatched: new Date().toISOString() };
}

/** Find the run by its title (`Apple daily DATE SHA`) when the dispatch answered without an id. */
function locateAppleRun(record) {
  if (record.apple?.run_id || record.apple?.state === 'not-started') return;
  const title = `Apple daily ${record.date} ${record.sha}`;
  const rows = ghJson(`repos/${REPO}/actions/workflows/${WORKFLOW}/runs?event=workflow_dispatch&per_page=20`).workflow_runs ?? [];
  const row = rows.find((r) => r.display_title === title);
  if (row) record.apple.run_id = String(row.id);
}

function start() {
  const date = flag('date') || reportDate();
  const existing = load(date);
  if (existing && existing.sha && !flag('force')) { log(`${date} already started (${existing.sha.slice(0, 8)}); use --force to restart`); return; }
  const record = { date, status: 'running', finalization: 'open', sha: mainSha(), previous_sha: previousSha(date) ?? '', started: new Date().toISOString(),
    areas: {}, failed_tests: [], flaky_tests: [], problems: [], apple: { state: 'dispatching' }, e2b: { state: flag('no-e2b') ? 'skipped' : 'running' } };
  record.report_url = `https://github.com/${REPO}/actions/workflows/${WORKFLOW}`;
  save(record);
  dispatchApple(record);
  save(record);
  log(`${date} ${record.sha.slice(0, 8)}: Apple ${record.apple.state}${record.apple.error ? ` (${record.apple.error})` : ''}`);
  if (!flag('no-e2b')) {
    const run = spawnSync(NIGHTLY_START, ['--revision', record.sha, '--no-notify'], { stdio: 'inherit' });
    record.e2b = { state: 'done', exit: run.status, finished: new Date().toISOString() };
    save(record);
  }
  collect();
}

// ---------------------------------------------------------------- collect

function addAreas(record, areas, failed, flaky) {
  for (const [name, c] of Object.entries(areas)) {
    record.areas[name] = { collected: c.collected ?? (c.passed + c.failed + c.flaky + c.skipped), passed: c.passed, failed: c.failed, flaky: c.flaky, skipped: c.skipped, ...(c.not_run ? { not_run: c.not_run } : {}) };
  }
  record.failed_tests.push(...failed);
  record.flaky_tests.push(...flaky);
}

function mergeApple(record) {
  const apple = record.apple;
  if (!apple.run_id) {
    if (apple.state === 'not-started') record.problems.push(`Apple daily run was not started: ${apple.error}`);
    return true;
  }
  const run = ghJson(`repos/${REPO}/actions/runs/${apple.run_id}`);
  apple.url = run.html_url;
  apple.state = run.status;
  apple.conclusion = run.conclusion ?? '';
  if (run.status !== 'completed') return false;
  const dir = mkdtempSync(join(tmpdir(), 'socialhub-daily-'));
  try {
    gh('run', 'download', apple.run_id, '-R', REPO, '-n', 'apple-daily-summary', '-D', dir);
    const summary = JSON.parse(readFileSync(join(dir, 'apple-daily-summary.json'), 'utf8'));
    addAreas(record, summary.areas, summary.failed_tests, summary.flaky_tests);
    record.problems.push(...summary.problems);
  } catch (error) {
    record.problems.push(`Apple daily run ${apple.conclusion || 'ended'} without a summary (${String(error.message).split('\n')[0].slice(0, 160)}): ${apple.url}`);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
  return true;
}

function mergeE2b(record) {
  if (record.e2b.state === 'skipped') return true;
  if (record.e2b.state !== 'done') return false;
  let state;
  try { state = JSON.parse(readFileSync(join(MAIN, '.local/nightly/state.json'), 'utf8')); } catch { record.problems.push('E2B results are missing (no nightly state file)'); return true; }
  const today = state.history?.at(-1);
  if (!today || today.sha !== record.sha) {
    record.problems.push(`E2B results are for ${today?.sha?.slice(0, 8) ?? 'no revision'}, not ${record.sha.slice(0, 8)}`);
    return true;
  }
  const areas = {};
  for (const [suite, c] of Object.entries(today.suites ?? {})) {
    areas[`e2b-${suite}`] = { passed: c.passed, failed: c.failed, flaky: c.flaky, skipped: c.skipped };
    if (c.result === 'failed' && !c.failed) record.problems.push(`e2b-${suite} failed without a failed test (suite did not run to the end)`);
  }
  for (const infra of today.infra ?? []) record.problems.push(`E2B infrastructure failure: ${typeof infra === 'string' ? infra : JSON.stringify(infra)}`);
  const failed = Object.values(state.failing ?? {}).map((f) => ({ area: `e2b-${f.suite}`, id: f.id, message: f.error, since: f.since, since_sha: f.sinceSha }));
  addAreas(record, areas, failed, []);
  record.e2b.logs = join(MAIN, '.local/nightly/latest');
  return true;
}

function finalize(record, complete) {
  const failed = record.failed_tests.length;
  record.known_failed_tests = failed;
  record.known_total_tests = Object.values(record.areas).reduce((n, c) => n + (c.collected ?? 0), 0);
  record.status = failed || record.problems.length ? 'failed' : 'passed';
  if (!complete) record.status = 'incomplete';
  record.finalization = complete ? 'final' : 'partial';
  if (record.previous_sha) record.commit_range = `${record.previous_sha.slice(0, 9)}..${record.sha.slice(0, 9)}`;
}

function collect() {
  const waitUntil = Date.now() + Number(flag('wait-minutes', '0')) * 60_000;
  for (;;) {
    const record = open();
    if (!record) { log('nothing open'); return; }
    // Re-read from scratch each pass: the merge below is not additive.
    Object.assign(record, { areas: {}, failed_tests: [], flaky_tests: [], problems: [] });
    locateAppleRun(record);
    const overdue = Date.now() - Date.parse(record.started) > 10 * 3600_000;
    let appleDone = mergeApple(record);
    let e2bDone = mergeE2b(record);
    if (overdue && !(appleDone && e2bDone)) {
      record.problems.push(`gave up after 10 hours: ${[!appleDone && 'the Apple run', !e2bDone && 'the E2B suites'].filter(Boolean).join(' and ')} did not finish`);
      appleDone = e2bDone = true;
    }
    const complete = appleDone && e2bDone;
    if (!complete && Date.now() < waitUntil) {
      record.status = 'running';
      save(record);
      spawnSync('sleep', ['300']);
      continue;
    }
    // Partial results of a still-running day are kept but the day stays open for the next pass.
    finalize(record, complete);
    if (!complete) {
      const waiting = [!appleDone && 'the Apple run', !e2bDone && 'the E2B suites'].filter(Boolean).join(' and ');
      record.problems.push(`still waiting for ${waiting}`);
      record.finalization = 'open';
      record.status = 'running';
    }
    save(record);
    log(`${record.date}: ${record.status}, ${record.known_failed_tests} failed of ${record.known_total_tests}${complete ? '' : ' (not final)'}`);
    return;
  }
}

function status() {
  const date = flag('date');
  const record = date ? load(date) : load(names().at(-1)?.replace(/\.json$/, '') ?? '');
  console.log(record ? JSON.stringify(record, null, 1) : 'no daily result yet');
}

/** A targeted Apple rerun (fix verification): only the named tests, on the same runners as the daily run. */
function rerun() {
  const only = flag('only');
  if (!only) { console.error('rerun needs --only "kit,iphone:ChatsUITests,macos:LongChatUITests/testX"'); process.exit(2); }
  const sha = flag('sha') || mainSha();
  const body = JSON.stringify({ ref: 'main', inputs: { source_commit: sha, date: `rerun-${new Date().toISOString().slice(0, 16)}`, only } });
  const out = spawnSync('gh', ['api', `repos/${REPO}/actions/workflows/${WORKFLOW}/dispatches`, '--method', 'POST', ...API_VERSION, '--input', '-'], { input: body, encoding: 'utf8', timeout: 60_000 });
  if (out.status !== 0) { console.error((out.stderr || out.stdout).trim()); process.exit(1); }
  let id = '';
  try { id = String(JSON.parse(out.stdout || '{}').workflow_run_id ?? ''); } catch { /* found by title */ }
  console.log(id ? `run ${id}` : `dispatched ${sha}; find it with: gh run list -R ${REPO} -w ${WORKFLOW} -L 3`);
  console.log(`result: node scripts/daily/daily.mjs rerun-result ${id || '<run id>'}`);
}

function rerunResult() {
  const id = args[0];
  const run = ghJson(`repos/${REPO}/actions/runs/${id}`);
  console.log(`${run.html_url}: ${run.status} ${run.conclusion ?? ''}`);
  if (run.status !== 'completed') return;
  const dir = mkdtempSync(join(tmpdir(), 'socialhub-rerun-'));
  try {
    gh('run', 'download', id, '-R', REPO, '-n', 'apple-daily-summary', '-D', dir);
    const summary = JSON.parse(readFileSync(join(dir, 'apple-daily-summary.json'), 'utf8'));
    for (const [area, c] of Object.entries(summary.areas)) console.log(`${area}: ${c.passed} passed, ${c.failed} failed, ${c.flaky} flaky, ${c.not_run} not run`);
    for (const t of summary.failed_tests) console.log(`FAILED ${t.area} ${t.id}: ${t.message}`);
    for (const t of summary.flaky_tests) console.log(`FLAKY ${t.area} ${t.id}`);
    for (const p of summary.problems) console.log(`PROBLEM ${p}`);
  } catch (error) {
    console.log(`no summary: ${String(error.message).split('\n')[0]}`);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

if (command === 'start') start();
else if (command === 'rerun') rerun();
else if (command === 'rerun-result') rerunResult();
else if (command === 'collect') collect();
else if (command === 'status') status();
else { console.error('usage: daily.mjs start|collect|status|rerun|rerun-result [options]'); process.exit(2); }
