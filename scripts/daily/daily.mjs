#!/usr/bin/env node
// Read the nightly snapshot of Tier 2 or dispatch targeted Apple diagnostics.
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import { homedir, tmpdir } from 'node:os';
import { join } from 'node:path';

const REPO = process.env.SOCIALHUB_GITHUB_REPO ?? 'glowingkitty/socialhub';
const HOME = homedir();
const DIR = process.env.SOCIALHUB_DAILY_DIR ?? join(HOME, '.local/state/socialhub-daily');
const RESULTS = join(DIR, 'results');
const WORKFLOW = 'apple-daily.yml';
const API_VERSION = ['-H', 'X-GitHub-Api-Version: 2026-03-10'];

const args = process.argv.slice(2);
const command = args.shift();
const flag = (name, fallback = '') => {
  const i = args.indexOf(`--${name}`);
  return i >= 0 ? (args[i + 1]?.startsWith('--') || args[i + 1] === undefined ? 'true' : args[i + 1]) : fallback;
};

const gh = (...a) => execFileSync('gh', a, { encoding: 'utf8', timeout: 60_000, stdio: ['ignore', 'pipe', 'pipe'] });
const ghJson = (...a) => JSON.parse(gh('api', ...a));

function load(date) {
  try { return JSON.parse(readFileSync(join(RESULTS, `${date}.json`), 'utf8')); } catch { return null; }
}
function newestDate() {
  try {
    return readdirSync(RESULTS).filter((name) => /^\d{4}-\d{2}-\d{2}\.json$/.test(name)).sort().at(-1)?.slice(0, -5);
  } catch {
    return undefined;
  }
}
function devSha() {
  return ghJson(`repos/${REPO}/git/ref/heads/dev`).object.sha;
}

function status() {
  const record = load(flag('date') || newestDate());
  console.log(record ? JSON.stringify(record, null, 1) : 'no daily result yet');
}

/** A targeted Apple rerun (fix verification): only the named tests, on the same runners as the daily run. */
function rerun() {
  const only = flag('only');
  if (!only) { console.error('rerun needs --only "kit,iphone:ChatsUITests,macos:LongChatUITests/testX"'); process.exit(2); }
  const sha = flag('sha') || devSha();
  const body = JSON.stringify({ ref: 'dev', inputs: { source_commit: sha, date: `rerun-${new Date().toISOString().slice(0, 16)}`, only } });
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

if (command === 'rerun') rerun();
else if (command === 'rerun-result') rerunResult();
else if (command === 'status') status();
else { console.error('usage: daily.mjs status|rerun|rerun-result [options]'); process.exit(2); }
