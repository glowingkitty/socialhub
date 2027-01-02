// Targeted promotion of a server-only revision to main (owner, 23 Dec 2026: dev to main uses the
// last result plus the tests of what changed since, not another full run).
//
//   node scripts/ci/promote-server.mjs REV             check, then release
//   node scripts/ci/promote-server.mjs REV --check     check only; main and production stay as they are
//   node scripts/ci/promote-server.mjs REV --release   release what passed --check over the same main
//
// Allowed only when nothing between main and REV reaches an app build (scripts/ci/apple-relevant.mjs;
// otherwise the full run promotes) and REV is an integrated dev revision with Tier 1 success. Then only
// the tests of what changed since main, the migration tests and a short core set run on exactly REV
// (release-tests.mjs, tests/release-selection.json; Marco, 24 Dec 2026). The full suites run overnight.
// A real-backend test that is broken on main too, in a complete web-core run of exactly that main made
// in the same check, does not block (Marco, 24 Dec 2026; rules and exceptions in release-red.mjs). The
// excused tests are printed with every release and kept in its record. One exact release may have an
// exception from Marco (tests/release-exceptions.json).
// Only then: socialhub/promotion success on REV, main fast-forwards to REV through the integration
// lock and the host hook, and the production backend request is queued, as after a full run.
import { execFileSync, spawn } from 'node:child_process';
import { createWriteStream, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import {
  ancestor, checkStatus, fetchBranches, git, isSha, lockedGit, log, promotion, sha, state, status, tier1,
} from './github.mjs';
import { appleRelevant } from './apple-relevant.mjs';
import { newSpecParts, releaseTests, split } from './release-tests.mjs';
import { loadCore } from './quarantine.mjs';
import { archivePath, prebuiltWasm } from './prebuilt-wasm.mjs';
import { fixesIn, generated, guardedBy, homeModule, serverIsMain, webRelease } from './web-release.mjs';
import { changeList, noted, readList, runPart, selection } from './flaky.mjs';
import { ownerOfTest } from './revert.mjs';
import { everFailed, exceptionFor, onlyAddsTexts, exceptionsPath, excusedPath, failures, greenSpecs, judge, readRun, repeatWebReds, validate } from './release-red.mjs';

const [revision, mode = '', ...extra] = process.argv.slice(2);
if (!isSha(revision ?? '') || !['', '--check', '--release'].includes(mode) || extra.length) throw new Error('usage: promote-server.mjs FULL_SHA [--check | --release]');
fetchBranches();
const main = sha('origin/main');
// One web fix goes from the live version straight back to it and reaches dev afterwards (Marco, 26 Dec 2026). Its
// screen tests run beside this check, so their result is only needed for the release itself. webRelease checks it below.
const singleFix = Boolean(fixesIn(git('log', '-1', '--format=%B', revision)));
if (!singleFix && !ancestor(revision, sha('origin/dev'))) throw new Error('The revision is not on dev');
if (!ancestor(main, revision) || main === revision) throw new Error('Main is already at or past this revision');
if (!(singleFix && mode === '--check') && checkStatus(revision, tier1) !== 'success') throw new Error(`Missing Tier 1 success for ${revision}`);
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
// dev's web app on main, server and database unchanged (web-release.mjs): no Rust test and no server deploy.
const web = webRelease(revision, main);
if (web) serverIsMain(main);
const kind = web ? 'web-only' : 'server-only';
const relevance = appleRelevant({ changed: changed.filter((file) => !texts.includes(file) && !(web && (generated.includes(file) || (singleFix && homeModule(file))))), crateToml, lock: { before: lockAt(main), after: lockAt(revision) } });
if (relevance.needed) throw new Error(`Not server-only (${relevance.reason}); the full run promotes this revision`);
const commits = git('log', '--format=%h %s', `${main}..${revision}`).trim();
log(`${web ? 'Web' : 'Server'}-only promotion of ${revision.slice(0, 12)} over main ${main.slice(0, 12)}:\n${commits}`);

const recordFile = join(state, 'promotions', `${revision}.json`);
const release = (record) => {
  fetchBranches();
  if (sha('origin/main') !== main) throw new Error('Main moved during the run; start again');
  status(revision, promotion, 'success', record.excused.length
    ? `Server-only release: no new failure; ${record.excused.length} tests broken on main too are excused`
    : 'Server-only release: the tests of this change and the core flows passed');
  lockedGit(join(state, 'integration.lock'), 'push', 'origin', `${revision}:refs/heads/main`);
  fetchBranches();
  if (!ancestor(revision, sha('origin/main'))) throw new Error('Promotion was not visible on origin/main');
  writeFileSync(recordFile, JSON.stringify({ ...record, status: 'promoted', promoted: new Date().toISOString() }, null, 2), { mode: 0o600 });
  log(`Promoted ${revision} to main (${kind}, ${record.seconds}s)`);
  if (singleFix) lockedGit(join(state, 'integration.lock'), 'push', '--quiet', 'origin', `:refs/tags/ci-candidate/${revision}`);
  if (web) log('The server stays as it is. The web app is live only after its own deploy.');
  else execFileSync('scripts/production-deploy.sh', ['request', revision], { stdio: 'inherit' });
};
if (mode === '--release') {
  const record = JSON.parse(readFileSync(recordFile, 'utf8'));
  if (record.status !== 'passed' || record.sha !== revision || record.previous_sha !== main) throw new Error(`No passed check of ${revision} over main ${main}`);
  release(record);
  process.exit(0);
}

const started = Date.now();
status(revision, promotion, 'pending', 'Server-only release: the tests of this change and the core flows are running');
const config = JSON.parse(git('show', `origin/dev:tests/release-selection.json`));
// Never raise this: a release check that needs longer has too many or too slow tests (Marco, 24 Dec 2026).
const limit = String(config.limit_minutes * 60);
const names = (folder, ending) => git('ls-tree', '--name-only', revision, folder).split('\n').filter((file) => file.endsWith(ending)).map((file) => file.slice(folder.length, -ending.length));
const tier1Record = (() => { try { return JSON.parse(readFileSync(join(state, 'candidates', `${revision}.json`), 'utf8')); } catch { return {}; } })();
const tests = releaseTests({
  always: web && !singleFix ? config.web_release.web : [],
  config, changed, rust: names('crates/socialhub-server/tests/', '.rs'), web: names('frontend/tests/real/', '.spec.ts'),
  green: tier1Record.state === 'success' && tier1Record.backend === 0 && !tier1Record.real_red_on_dev?.length
    ? (tier1Record.real_specs ?? []).map((spec) => spec.replace(/^.*\/|\.spec\.ts$/g, '')) : [],
});
// The current list on dev decides, also for an older revision: a fixed test never comes back.
const list = JSON.parse(git('show', `origin/dev:${excusedPath}`));
const wrong = validate(list);
if (wrong.length) throw new Error(`${excusedPath}: ${wrong.join('; ')}`);
// Test tooling always comes from dev, so an older release gets the fast set-up and the test server's
// settings too (all tests share one address, so its per-address limits are lifted there); an exception
// adds the repaired tests. Nothing else of `commit` changes.
const tooling = ['scripts/e2b/suite.sh', 'scripts/e2b/web-stack.sh'];
const overlay = [...tooling.map((file) => [sha('origin/dev'), file]), ...(exception?.files ?? []).map((file) => [exception.tests_from, file]),
  ...(exception?.more_tests ?? []).map(({ from, file }) => [from, file])];
// Both versions get the face and voice pause modules built from their own sources, only sooner.
const forTesting = (commit) => {
  const archive = prebuiltWasm(commit, state, log);
  const folder = mkdtempSync(join(tmpdir(), 'release-tests-'));
  try {
    const env = { ...process.env, GIT_INDEX_FILE: join(folder, 'index') };
    const plumb = (...args) => execFileSync('git', args, { encoding: 'utf8', env }).trim();
    plumb('read-tree', commit);
    for (const [from, file] of overlay) {
      const [modeBits, , blob] = plumb('ls-tree', from, '--', file).split(/\s+/);
      if (!blob) throw new Error(`${file} is missing in ${from}`);
      plumb('update-index', '--add', '--cacheinfo', `${modeBits},${blob},${file}`);
    }
    const wasm = plumb('hash-object', '-w', '--no-filters', '--', archive);
    plumb('update-index', '--add', '--cacheinfo', `100644,${wasm},${archivePath}`);
    const made = plumb('commit-tree', plumb('write-tree'), '-p', commit, '-m', `Release check of ${commit}`);
    const other = git('diff', '--name-only', commit, made).split('\n').filter((file) => file && file !== archivePath && !overlay.some(([, allowed]) => allowed === file));
    if (other.length) throw new Error(`The test version changed other files: ${other.join(', ')}`);
    return made;
  } finally { rmSync(folder, { recursive: true, force: true }); }
};
const testRelease = forTesting(revision);
const testMain = forTesting(main);
if (exception) log(`Marco's exception for this release (receipt ${exception.receipt}): ${overlay.length - tooling.length} repaired test files on both versions; a failure main has too does not block, a new one does`);
// A second check of the same release runs only what did not pass yet (Marco, 24 Dec 2026: "never repeat
// a test already green on it"). The proof is the kept log of a finished part, also when the earlier check
// was stopped: its last line names the result and the test version, which must be this release plus test
// files. A web test counts only while every file under frontend/tests is the same in both, except specs
// other than its own. A part that timed out or never finished has no such line and counts for nothing.
const passedBefore = { rust: [], web: [], from: [] };
const promotions = join(state, 'promotions', revision);
const oldLogs = (() => { try { return readdirSync(promotions, { recursive: true }).filter((file) => /(^|\/)release-(rust-test|web-core)-[\w-]+\.log$/.test(file)); } catch { return []; } })();
for (const file of oldLogs) {
  const text = readFileSync(join(promotions, file), 'utf8').replace(/\x1b\[[0-9;]*m/g, '');
  const [, suite, result, short] = text.trimEnd().split('\n').reverse().map((line) => line.match(/^E2B (rust-test|web-core) (passed|failed\(1\)) ([0-9a-f]{12}) /)).find(Boolean) ?? [];
  if (!suite) continue;
  const parent = (() => { try { return git('rev-parse', `${short}^`); } catch { return ''; } })();
  if (parent !== revision) continue;
  const differs = git('diff', '--name-only', short, testRelease).split('\n').filter((name) => name && name !== archivePath && !tooling.includes(name));
  if (differs.some((name) => !/^frontend\/tests\/real\/[\w-]+\.spec\.ts$/.test(name))) continue;
  const green = suite === 'rust-test'
    ? (result === 'passed' ? [...text.matchAll(/Running tests\/(\w+)\.rs/g)].map((match) => match[1]) : [])
    : greenSpecs(readRun({ code: result === 'passed' ? 0 : 1, text })).filter((spec) => !differs.includes(`frontend/tests/real/${spec}.spec.ts`));
  if (green.length) { passedBefore[suite === 'rust-test' ? 'rust' : 'web'].push(...green); passedBefore.from.push(`${file}: ${green.join(', ')}`); }
}
for (const line of passedBefore.from) log(`Already passed on this release, not repeated: ${line}`);
const toRun = { rust: web ? [] : tests.rust.filter((name) => !passedBefore.rust.includes(name)), web: tests.web.filter((name) => !passedBefore.web.includes(name)) };
log(`Server tests: ${toRun.rust.join(', ') || (web ? 'none, the server is main\'s' : 'none left')}`);
log(`Real-backend tests: ${toRun.web.join(', ') || 'none left'}${tests.reused.length ? `; already green on this revision: ${tests.reused.join(', ')}` : ''}`);
if (tests.uncovered.length) log(`No direct test, core flows only: ${tests.uncovered.join(', ')}`);
const rustParts = split(toRun.rust, config.seconds.rust, config.sandboxes.rust);
// The live version cannot run a test file it does not have: such a file runs on the release alone, and a red test in it blocks.
const liveSpecs = new Set(git('ls-tree', '--name-only', testMain, 'frontend/tests/real/').split('\n').map((file) => file.replace(/^.*\/|\.spec\.ts$/g, '')));
const newSpecs = web ? toRun.web.filter((name) => !liveSpecs.has(name)) : [];
const webParts = split(toRun.web.filter((name) => !newSpecs.includes(name)), config.seconds.web, web ? config.web_release.sandboxes : config.sandboxes.web);
const webArgs = (part) => ['web-core', ...part.map((name) => `tests/real/${name}.spec.ts`), '--retries=0'];
const jobs = [
  ...rustParts.map((part, n) => [`rust-test ${n + 1}/${rustParts.length}`, 'rust-test', '-p', 'socialhub-server', ...part.flatMap((name) => ['--test', name]), '--no-fail-fast', '--', '--test-threads=4']),
  ...webParts.map((part, n) => [`web-core ${n + 1}/${webParts.length}`, ...webArgs(part)]),
  // Their log names must not start like a whole part's: one share of a file says nothing about the whole file.
  ...newSpecs.flatMap((name) => newSpecParts(name, git('show', `${testRelease}:frontend/tests/real/${name}.spec.ts`)))
    .map(([label, args]) => [label, 'web-core', ...args, '--retries=0']),
];
const suites = jobs.map(([name]) => name);
const logs = join(state, 'promotions', revision, new Date().toISOString().replace(/\W/g, ''));
mkdirSync(logs, { recursive: true, mode: 0o700 });
/** One E2B run: shown here and kept in a file, so every excuse can be checked later. */
const run = (name, commit, args) => new Promise((resolve, reject) => {
  const file = createWriteStream(join(logs, `${name.replace(/\W+/g, '-')}.log`), { mode: 0o600 });
  const child = spawn('scripts/e2b.sh', ['--revision', commit, '--timeout', limit, ...args], { stdio: ['ignore', 'pipe', 'pipe'] });
  let text = '';
  for (const [stream, out] of [[child.stdout, process.stdout], [child.stderr, process.stderr]]) {
    stream.setEncoding('utf8');
    stream.on('data', (chunk) => { if (stream === child.stdout) text += chunk; out.write(chunk); file.write(chunk); });
  }
  child.once('error', reject);
  const from = Date.now();
  child.once('close', (code) => {
    file.end();
    const minutes = Math.round((Date.now() - from) / 6000) / 10;
    log(`${name}: exit ${code}, ${minutes} min`);
    if (minutes >= config.limit_minutes) log(`OVER THE ${config.limit_minutes}-MINUTE LIMIT: ${name}. Fix or split its tests; never raise the limit.`);
    resolve({ code: code ?? 1, text, minutes });
  });
});
// main runs the same web tests beside the release: the comparison is of the same day and setup.
// A web machine that breaks down is replaced for its own part only; a finished red part is never run again as a whole.
let tries = 0;
const webRun = (name, commit, args) => runPart(() => run(tries++ < jobs.length + webParts.length ? name : `${name} again ${tries}`, commit, args),
  { name, done: (one) => readRun(one).complete });
const [runs, mainRuns] = await Promise.all([
  Promise.all(jobs.map(([name, suite, ...args]) => (web ? webRun : run)(`release ${name}`, testRelease, [suite, ...args]))),
  Promise.all(webParts.map((part, n) => (web ? webRun : run)(`main web-core ${n + 1}/${webParts.length}`, testMain, webArgs(part)))),
]);
const codes = runs.map(({ code }) => code);
const facts = { release: runs.slice(rustParts.length).map(readRun), main: mainRuns.map(readRun), list, core: loadCore(), contains: (commit) => ancestor(commit, revision) || Boolean(web && ancestor(commit, web)), exception };
let verdict = judge(facts);
// A web release (Marco, 26 Dec 2026, receipt 343c2c2cb5b42e99): only the red tests are repeated, on three machines of
// each version, and flaky.mjs decides. What always blocks (sign-in, privacy, payments, core flows) stays as it is.
if (web && !verdict.problems.length) {
  // The words of sensitive tests: the same ones the screen check uses. Everything else in `config` is dev's.
  const sensitive = guardedBy(JSON.parse(readFileSync('tests/release-selection.json', 'utf8')).web_fix.guarded);
  const unstable = await repeatWebReds({ verdict, list, sensitive, unstable: readList(), ownerOf: (id) => ownerOfTest({ id }),
    explained: JSON.parse(readFileSync('tests/web-release-explained.json', 'utf8')).tests, before: runs.slice(rustJobs).map(({ text }) => text),
    repeat: (side, all) => { const ids = side === 'release' ? all : all.filter((id) => !newSpecs.some((name) => id.startsWith(`tests/real/${name}.spec.ts`)));
      return Promise.all((ids.length ? [1, 2, 3] : []).map((n) => (side === 'release' ? run(`release repeat ${n}`, testRelease, ['web-core', ...selection(ids, 2), '--retries=0'])
      : run(`main repeat ${n}`, testMain, ['web-core', ...selection(ids, 2), '--retries=0'])))); } });
  for (const { id, why } of unstable) await changeList((all) => noted(all, { id, why, release: revision, owner: ownerOfTest({ id }) }));
}
const fresh = verdict.blocked.filter((entry) => entry.new);
const files = [...new Set(fresh.map(({ id }) => `tests/real/${id.split(' › ')[0]}`))];
const repeat = (name, commit, ...more) => run(name, commit, ['web-core', ...files, ...more, '--retries=0']);
// A failure only on the release blocks in any case; two more runs say whether it is flaky or real.
// With an exception main repeats it too, each time in its own sandbox: leftovers of an earlier
// repeat must not make main look broken.
const [again, ...mainAgain] = fresh.length ? await Promise.all([
  repeat('release repeat', testRelease, '--repeat-each=2'),
  ...(exception ? [1, 2, 3].map((n) => repeat(`main repeat ${n}`, testMain)) : []),
]) : [null];
const mainAlso = new Set(mainAgain.map(readRun).filter(({ complete }) => complete).flatMap((one) => failures([one])));
if (mainAlso.size) verdict = judge({ ...facts, mainAlso });
rustParts.forEach((part, n) => { if (codes[n] !== 0) verdict.problems.push(`${suites[n]} failed (exit ${codes[n]}): ${part.join(', ')}`); });
verdict.ok &&= !verdict.problems.length;
if (again) {
  const failedAgain = everFailed(again.text);
  for (const entry of verdict.blocked.filter((one) => one.new)) entry.why += again.code === 0 || (again.code === 1 && failedAgain.size) ? (failedAgain.has(entry.id) ? '; failed again: real' : '; passed twice when repeated: flaky') : '; the repeat gave no result';
}
const record = {
  sha: revision, previous_sha: main, kind, web_from: web, started: new Date(started).toISOString(),
  suites: Object.fromEntries(suites.map((suite, index) => [suite, codes[index]])),
  exception, test_commits: { release: testRelease, main: testMain }, tests: toRun, passed_before: passedBefore, minutes: Object.fromEntries(suites.map((suite, n) => [suite, runs[n].minutes])), main_also_failed: [...mainAlso],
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
