// Targeted promotion of a server-only revision to main (owner, 23 Dec 2026: dev to main uses the
// last result plus the tests of what changed since, not another full run).
//
//   node scripts/ci/promote-server.mjs REV             check, then release
//   node scripts/ci/promote-server.mjs REV --check     check only; main and production stay as they are
//   node scripts/ci/promote-server.mjs REV --release   release what passed --check over the same main
//
// Allowed only when nothing between main and REV reaches an app build (scripts/ci/apple-relevant.mjs;
// otherwise the full run promotes) and REV is an integrated dev revision with Tier 1 success. Then the
// server, migration and real-backend suites (E2B rust-test and web-core) must pass on exactly REV.
// A real-backend test that is broken on main too, in a complete web-core run of exactly that main made
// in the same check, does not block (Marco, 24 Dec 2026; rules and exceptions in release-red.mjs). The
// excused tests are printed with every release and kept in its record. One exact release may have an
// exception from Marco (tests/release-exceptions.json).
// Only then: socialhub/promotion success on REV, main fast-forwards to REV through the integration
// lock and the host hook, and the production backend request is queued, as after a full run.
import { execFileSync, spawn } from 'node:child_process';
import { createWriteStream, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import {
  ancestor, checkStatus, fetchBranches, git, isSha, lockedGit, log, promotion, sha, state, status, tier1,
} from './github.mjs';
import { appleRelevant } from './apple-relevant.mjs';
import { loadCore } from './quarantine.mjs';
import { everFailed, exceptionFor, onlyAddsTexts, exceptionsPath, excusedPath, failures, judge, readRun, validate } from './release-red.mjs';

const [revision, mode = '', ...extra] = process.argv.slice(2);
if (!isSha(revision ?? '') || !['', '--check', '--release'].includes(mode) || extra.length) throw new Error('usage: promote-server.mjs FULL_SHA [--check | --release]');
fetchBranches();
const main = sha('origin/main');
if (!ancestor(revision, sha('origin/dev'))) throw new Error('The revision is not on dev');
if (!ancestor(main, revision) || main === revision) throw new Error('Main is already at or past this revision');
if (checkStatus(revision, tier1) !== 'success') throw new Error(`Missing Tier 1 success for ${revision}`);
const changed = git('diff', '--name-only', main, revision).split('\n').filter(Boolean);
const crateToml = (name) => { try { return git('show', `${revision}:crates/${name}/Cargo.toml`); } catch { return null; } };
const lockAt = (commit) => { try { return git('show', `${commit}:Cargo.lock`); } catch { return ''; } };
const exception = exceptionFor(JSON.parse(git('show', `origin/dev:${exceptionsPath}`)), revision, main);
// Marco may allow a release to add texts to the app's text files; everything already there must stay as it is.
const texts = (exception?.app_texts ?? []).filter((file) => changed.includes(file));
for (const file of texts) {
  if (!onlyAddsTexts(file, git('show', `${main}:${file}`), git('show', `${revision}:${file}`))) throw new Error(`${file} changes existing texts`);
  log(`${file}: only new texts, allowed for this release (receipt ${exception.receipt})`);
}
const relevance = appleRelevant({ changed: changed.filter((file) => !texts.includes(file)), crateToml, lock: { before: lockAt(main), after: lockAt(revision) } });
if (relevance.needed) throw new Error(`Not server-only (${relevance.reason}); the full run promotes this revision`);
const commits = git('log', '--format=%h %s', `${main}..${revision}`).trim();
log(`Server-only promotion of ${revision.slice(0, 12)} over main ${main.slice(0, 12)}:\n${commits}`);

const recordFile = join(state, 'promotions', `${revision}.json`);
const release = (record) => {
  fetchBranches();
  if (sha('origin/main') !== main) throw new Error('Main moved during the run; start again');
  status(revision, promotion, 'success', record.excused.length
    ? `Server-only release: no new failure; ${record.excused.length} tests broken on main too are excused`
    : 'Server-only release: rust-test and web-core passed on this revision');
  lockedGit(join(state, 'integration.lock'), 'push', 'origin', `${revision}:refs/heads/main`);
  fetchBranches();
  if (!ancestor(revision, sha('origin/main'))) throw new Error('Promotion was not visible on origin/main');
  writeFileSync(recordFile, JSON.stringify({ ...record, status: 'promoted', promoted: new Date().toISOString() }, null, 2), { mode: 0o600 });
  log(`Promoted ${revision} to main (server-only, ${record.seconds}s)`);
  execFileSync('scripts/production-deploy.sh', ['request', revision], { stdio: 'inherit' });
};
if (mode === '--release') {
  const record = JSON.parse(readFileSync(recordFile, 'utf8'));
  if (record.status !== 'passed' || record.sha !== revision || record.previous_sha !== main) throw new Error(`No passed check of ${revision} over main ${main}`);
  release(record);
  process.exit(0);
}

const started = Date.now();
status(revision, promotion, 'pending', 'Server-only release: rust-test and web-core running');
// web-core alone takes over 70 min in one sandbox (24 Dec 2026), so three run it: Playwright's shards
// split the spec files, every test still runs exactly once and every part must pass.
const parts = 3;
const shard = (n) => ['web-core', `--shard=${n + 1}/${parts}`, '--retries=0'];
const jobs = [
  // rust-test reached 57-67 min by 24 Dec 2026, so it gets 90 min; cargo takes no --retries.
  ['rust-test', '5400', 'rust-test'],
  ...Array.from({ length: parts }, (_, n) => [`web-core ${n + 1}/${parts}`, '3600', ...shard(n)]),
];
const suites = jobs.map(([name]) => name);
// The current list on dev decides, also for an older revision: a fixed test never comes back.
const list = JSON.parse(git('show', `origin/dev:${excusedPath}`));
const wrong = validate(list);
if (wrong.length) throw new Error(`${excusedPath}: ${wrong.join('; ')}`);
/** `commit` with the exception's repaired test files and nothing else changed. */
const withRepairedTests = (commit) => {
  if (!exception) return commit;
  const folder = mkdtempSync(join(tmpdir(), 'release-tests-'));
  try {
    const env = { ...process.env, GIT_INDEX_FILE: join(folder, 'index') };
    const plumb = (...args) => execFileSync('git', args, { encoding: 'utf8', env }).trim();
    plumb('read-tree', commit);
    for (const file of exception.files) plumb('update-index', '--add', '--cacheinfo', `100644,${plumb('rev-parse', `${exception.tests_from}:${file}`)},${file}`);
    const made = plumb('commit-tree', plumb('write-tree'), '-p', commit, '-m', `Release check of ${commit}: repaired tests from ${exception.tests_from}`);
    const other = git('diff', '--name-only', commit, made).split('\n').filter((file) => file && !exception.files.includes(file));
    if (other.length) throw new Error(`The repaired tests changed other files: ${other.join(', ')}`);
    return made;
  } finally { rmSync(folder, { recursive: true, force: true }); }
};
const webRelease = withRepairedTests(revision);
const webMain = withRepairedTests(main);
if (exception) log(`Marco's exception for this release (receipt ${exception.receipt}): ${exception.files.length} repaired test files on both versions (${webRelease.slice(0, 12)}, ${webMain.slice(0, 12)}); a failure main has too does not block, a new one does`);
const logs = join(state, 'promotions', revision);
mkdirSync(logs, { recursive: true, mode: 0o700 });
/** One E2B run: shown here and kept in a file, so every excuse can be checked later. */
const run = (name, commit, timeout, args) => new Promise((resolve, reject) => {
  const file = createWriteStream(join(logs, `${name.replace(/\W+/g, '-')}.log`), { mode: 0o600 });
  const child = spawn('scripts/e2b.sh', ['--revision', commit, '--timeout', timeout, ...args], { stdio: ['ignore', 'pipe', 'pipe'] });
  let text = '';
  for (const [stream, out] of [[child.stdout, process.stdout], [child.stderr, process.stderr]]) {
    stream.setEncoding('utf8');
    stream.on('data', (chunk) => { if (stream === child.stdout) text += chunk; out.write(chunk); file.write(chunk); });
  }
  child.once('error', reject);
  child.once('close', (code) => { file.end(); resolve({ code: code ?? 1, text }); });
});
// main runs beside the release, in the same three parts: the comparison is of the same day and setup.
const [runs, mainRuns] = await Promise.all([
  Promise.all(jobs.map(([name, timeout, ...args]) => run(`release ${name}`, name === 'rust-test' ? revision : webRelease, timeout, args))),
  Promise.all(Array.from({ length: parts }, (_, n) => run(`main web-core ${n + 1}/${parts}`, webMain, '3600', shard(n)))),
]);
const codes = runs.map(({ code }) => code);
const facts = { release: runs.slice(1).map(readRun), main: mainRuns.map(readRun), list, core: loadCore(), contains: (commit) => ancestor(commit, revision), exception };
let verdict = judge(facts);
const fresh = verdict.blocked.filter((entry) => entry.new);
const files = [...new Set(fresh.map(({ id }) => `tests/real/${id.split(' › ')[0]}`))];
const repeat = (name, commit, ...more) => run(name, commit, '3600', ['web-core', ...files, ...more, '--retries=0']);
// A failure only on the release blocks in any case; two more runs say whether it is flaky or real.
// With an exception main repeats it too, each time in its own sandbox: leftovers of an earlier
// repeat must not make main look broken.
const [again, ...mainAgain] = fresh.length ? await Promise.all([
  repeat('release repeat', webRelease, '--repeat-each=2'),
  ...(exception ? [1, 2, 3].map((n) => repeat(`main repeat ${n}`, webMain)) : []),
]) : [null];
const mainAlso = new Set(mainAgain.map(readRun).filter(({ complete }) => complete).flatMap((one) => failures([one])));
if (mainAlso.size) verdict = judge({ ...facts, mainAlso });
if (codes[0] !== 0) verdict.problems.push(`rust-test failed (exit ${codes[0]})`);
verdict.ok &&= codes[0] === 0;
if (again) {
  const failedAgain = everFailed(again.text);
  for (const entry of verdict.blocked.filter((one) => one.new)) entry.why += again.code === 0 || (again.code === 1 && failedAgain.size) ? (failedAgain.has(entry.id) ? '; failed again: real' : '; passed twice when repeated: flaky') : '; the repeat gave no result';
}
const record = {
  sha: revision, previous_sha: main, kind: 'server-only', started: new Date(started).toISOString(),
  suites: Object.fromEntries(suites.map((suite, index) => [suite, codes[index]])),
  exception, web_commits: { release: webRelease, main: webMain }, main_also_failed: [...mainAlso],
  main_suites: mainRuns.map(({ code }) => code), problems: verdict.problems, blocked: verdict.blocked, excused: verdict.excused, logs,
  seconds: Math.round((Date.now() - started) / 1000),
};
mkdirSync(join(state, 'promotions'), { recursive: true, mode: 0o700 });
const save = () => writeFileSync(recordFile, JSON.stringify(record, null, 2), { mode: 0o600 });
log(`Excused in this release, broken on main ${main.slice(0, 12)} too: ${verdict.excused.length}`);
for (const entry of verdict.excused) log(`  excused: ${entry.id} (${entry.cause}, ${entry.status}, owner ${entry.owner})`);
for (const { id, why } of verdict.blocked) log(`  BLOCKS: ${id} (${why})`);
for (const problem of verdict.problems) log(`  BLOCKS: ${problem}`);
if (!verdict.ok) {
  status(revision, promotion, 'failure', `Server-only release: ${verdict.blocked.length} blocking failures, ${verdict.problems.length} problems`);
  record.status = 'failed';
  save();
  log(`Server-only promotion stopped: ${JSON.stringify(record.suites)}`);
  process.exit(1);
}
record.status = 'passed';
save();
if (mode === '--check') log(`Check passed for ${revision} over main ${main} (${record.seconds}s); nothing released. Release it with --release.`);
else release(record);
