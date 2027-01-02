import { execFileSync } from 'node:child_process';
import { randomUUID, createHash } from 'node:crypto';
import { existsSync, mkdirSync, mkdtempSync, readdirSync, renameSync, rmSync, writeFileSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import {
  ancestor, dispatch, fetchBranches, gh, git, home, lockedGit, log, processOutput, processResult, repo, sha,
  state, status, tier1, waiter,
} from './github.mjs';
import { admit, labels as runnerLabels, neverRan, watchCapacity } from './apple-capacity.mjs';
import { appleRelevant } from './apple-relevant.mjs';
import { runPart } from './flaky.mjs';
import { failingTests, verdict } from './web-red.mjs';
import { fixesIn } from './web-release.mjs';
import { bringWebFixes } from './main-fixes.mjs';
import { realGroups, split } from './release-tests.mjs';
import { realRun as realRunOf, repaired, runsIn, verdict as redVerdict, webPassed } from './finished-parts.mjs';
import { rerun } from './ui-rerun.mjs';
import { baseAnswers, baseRan, device, failingAppleTests, notRedOnBase, onlyTestsFailed, outcomes, platforms, sameAppleInputs } from './apple-red.mjs';
import { budget, testsIn } from './apple-select.mjs';
import { batchApple, batchTests, sensitiveRed } from './batch.mjs';

const args = process.argv.slice(2);
const checkOnly = args.includes('--check-only');
// Finished pieces land together (Marco, 2 Jan 2027, receipt e63654349a8a544a): everything compiles, each piece's own tests and the
// privacy-sensitive ones run (tests/batch-selection.json), the full run follows overnight.
const batch = args.includes('--batch');
const bootstrap = args.includes('--bootstrap');
const testflightFlag = args.includes('--testflight');
const nativeRun = args.find((arg) => arg.startsWith('--native-run='))?.split('=')[1];
// A finished round of this very commit whose only open question is a red real-server test: its log, and the logs of that test's
// repeats here and on the live version (finished-parts.mjs).
const option = (name) => args.find((arg) => arg.startsWith(`--${name}=`))?.slice(name.length + 3);
const [finishedLog, repeatsHere, repeatsLive] = [option('finished'), option('repeats-here'), option('repeats-live')];
// With --finished-on the finished round is of an earlier commit and this one only repairs its red tests: they run again, the rest is kept.
const finishedOn = option('finished-on');
const together = finishedOn ? [finishedLog, repeatsHere, !repeatsLive] : [finishedLog, repeatsHere, repeatsLive];
if ([finishedLog, finishedOn, repeatsHere, repeatsLive].some(Boolean) && !together.every(Boolean)) {
  throw new Error('--finished and --repeats-here go with --repeats-live, or with --finished-on for a repaired test');
}
const workflowTagOption = /^--workflow-tag=(ci-candidate\/[0-9a-f]{40}-[a-z0-9-]+)$/;
const workflowTag = args.map((arg) => arg.match(workflowTagOption)).find(Boolean)?.[1];
if (workflowTag && !bootstrap) throw new Error('A retained workflow tag is only used during cutover');
if (args.some((arg) => arg.startsWith('--') && !['--batch', '--bootstrap', '--check-only', '--testflight'].includes(arg) && !/^--native-run=[0-9]+$/.test(arg) && !/^--(finished|finished-on|repeats-here|repeats-live|live)=./.test(arg) && !workflowTagOption.test(arg))) {
  throw new Error('Usage: scripts/ci-submit.sh [--batch] [--check-only] [--testflight] [REV]');
}
let asked = args.find((arg) => !arg.startsWith('--')) ?? 'HEAD';
// Web fixes that went live from main come back to dev with this candidate. Not for a round that keeps the results of an exact commit.
if (!bootstrap && !finishedLog && !nativeRun && sha(asked) === sha('HEAD')) {
  fetchBranches();
  const [main, dev] = [sha('origin/main'), sha('origin/dev')];
  const onlyWebFixes = git('rev-list', '--no-merges', `${dev}..${main}`).split('\n').filter(Boolean).every((commit) => fixesIn(git('log', '-1', '--format=%B', commit)));
  const result = bringWebFixes({ git, main, onlyWebFixes });
  if (result === 'merged') {
    asked = 'HEAD';
    log(`Tier 1: the web fixes live on main come along; the candidate is now ${sha('HEAD')}`);
  }
  if (result.conflict) log(`Tier 1: main's web fixes don't merge by themselves and stay out (nothing is blocked): ${result.conflict.join(', ')}`);
}
const revision = sha(asked);
const chat = process.env.OPENMATES_CHAT_ID || process.env.CLAUDE_CODE_SESSION_ID;
const slot = chat || createHash('sha256').update(process.cwd()).digest('hex').slice(0, 20);
const token = `tier1-${slot}-${randomUUID()}`;
const tag = `ci-candidate/${revision}`;
const started = Date.now();
mkdirSync(join(state, 'candidates'), { recursive: true, mode: 0o700 });
const recordPath = join(state, 'candidates', `${revision}.json`);
const current = join(state, 'candidates', `slot-${slot}`);

const remoteDev = () => git('ls-remote', '--heads', 'origin', 'refs/heads/dev').split('\t')[0];
const devAtStart = remoteDev();
if (bootstrap && !devAtStart) git('fetch', '--quiet', 'origin', 'main');
else fetchBranches();
const main = sha('origin/main');
const dev = devAtStart ? sha('origin/dev') : null;
const base = dev ?? (bootstrap ? main : null);
// Single web fixes go live from main and reach dev with the next merge of main; until then dev may lack them, or a
// web fix would stop every landing, the TestFlight version included (Marco, 26 Dec 2026).
const onlyWebFixes = () => git('rev-list', `${dev}..${main}`).split('\n').filter(Boolean).every((commit) => fixesIn(git('log', '-1', '--format=%B', commit)));
// The merge that brings main into dev again is no divergence either: it runs every check like any candidate.
if (!base || (dev && !ancestor(main, dev) && !onlyWebFixes() && !ancestor(main, revision))) {
  throw new Error('Dev is missing or still a divergent scratch branch; wait for its coordinated cutover');
}
if (revision !== sha('HEAD')) throw new Error('Check out the exact candidate in its own worktree');
if (!ancestor(base, revision) || (dev && !ancestor(dev, revision))) {
  throw new Error('Rebase onto origin/dev before submitting');
}
if (revision === (dev ?? base)) throw new Error('The candidate is already at its integration base');

// The quarantine only shrinks and never lists a core flow (checked before any runner is used).
execFileSync('node', ['scripts/ci/quarantine.mjs', 'check', base], { stdio: 'inherit' });
execFileSync('node', ['scripts/ci/release-red.mjs', 'check', base], { stdio: 'inherit' });
// Fix your own red first: a chat whose change broke dev submits only its fix until that is green.
const culprits = existsSync(join(state, 'culprits.json')) ? JSON.parse(readFileSync(join(state, 'culprits.json'), 'utf8')) : {};
const ownRed = Object.values(culprits).filter((entry) => chat && entry.chat === chat && !entry.resolved && !entry.reverted && !entry.cleared);
if (ownRed.length && !checkOnly && !/^Fixes-Red: /m.test(git('log', '--format=%B', `${base}..${revision}`))) {
  throw new Error(`Your change ${ownRed[0].commit?.slice(0, 12)} still breaks ${ownRed.length} test(s) on dev (${ownRed.slice(0, 3).map((entry) => entry.id).join('; ')}). `
    + 'Submit the fix first, with a "Fixes-Red: <test or commit>" trailer in its commit message.');
}

writeFileSync(current, token, { mode: 0o600 });
const changes = git('diff', '--name-only', base, revision).split('\n');
const testflight = testflightFlag || changes.some((file) => /^apple\//.test(file)
  && !/Tests?\/|\.md$|^apple\/scripts\//.test(file));
const previous = existsSync(recordPath) ? JSON.parse(readFileSync(recordPath, 'utf8')) : null;
const record = { revision, base, chat, token, started, testflight, state: 'pending' };
const completion = join(home, 'projects/openmates-dev-mcp/chat_completion.py');
const waitKey = chat ? `socialhub-release-${chat}-tier-1-${revision}` : null;
const lifecycle = (...arguments_) => execFileSync('python3', [completion, ...arguments_], { stdio: 'inherit' });
if (chat && !checkOnly) lifecycle('wait-release', 'socialhub', revision, 'tier-1');
function save() {
  const temp = `${recordPath}.${token}.tmp`;
  writeFileSync(temp, JSON.stringify(record), { mode: 0o600 });
  renameSync(temp, recordPath);
}
function selected(platform, head = revision) {
  // affected.mjs reads the checkout, so an earlier commit (the server/web part) is selected in a
  // temporary worktree of that commit (23 Dec: "Checkout differs from candidate").
  const cwd = head === revision ? process.cwd() : mkdtempSync(join(tmpdir(), 'tier1-part-'));
  try {
    if (head !== revision) git('worktree', 'add', '--quiet', '--detach', cwd, head);
    return execFileSync('node', ['scripts/ci/affected.mjs', base, head, platform], { cwd, encoding: 'utf8' })
      .split('\n').filter(Boolean);
  } finally {
    if (head !== revision) {
      try { git('worktree', 'remove', '--force', cwd); } catch { rmSync(cwd, { recursive: true, force: true }); }
    }
  }
}
save();
// Apple: only the platforms this change touches, and on each only its area's tests plus a few core
// smoke tests (scripts/ci/apple-select.mjs, tests/apple-selection.json; owner, 23 Dec 2026).
// A test already red on dev (an open entry with an owner, or red in dev's release gate) is left to
// its owner unless this change touches it.
const knownRed = (() => {
  const lanes = { 'apple-iphone': 'ios', 'apple-ios': 'ios', 'apple-mac': 'mac', 'apple-watch': 'watch' };
  const lines = new Map();
  for (const entry of Object.values(culprits)) {
    const lane = lanes[entry.area];
    if (lane && !entry.resolved && !entry.reverted) lines.set(`${lane}:${entry.id}`, entry.owner ?? entry.chat ?? 'unassigned');
  }
  const gate = join(state, 'core-gate', `${base}.json`);
  if (existsSync(gate)) {
    for (const failure of JSON.parse(readFileSync(gate, 'utf8')).failed ?? []) {
      const match = failure.match(/^(apple-\w+): (\w+\/\w+)/);
      if (match && lanes[match[1]] && !lines.has(`${lanes[match[1]]}:${match[2]}`)) lines.set(`${lanes[match[1]]}:${match[2]}`, 'release gate');
    }
  }
  return [...lines].map(([id, owner]) => `${id}=${owner}`).join('\n');
})();
const appleEnv = { ...process.env, SOCIALHUB_KNOWN_RED: knownRed };
// One selection for every Apple app (owner, 23 Dec 2026): the shared devhost apple-select reads
// tests/apple-selection.json; the JS copy in affected.mjs remains only as the runner-side fallback.
const devhost = process.env.DEVHOST_BIN || '/home/superdev/.local/bin/devhost';
const select = (...args) => execFileSync(devhost, ['apple-select', process.cwd(), base, revision, ...args],
  { encoding: 'utf8', env: { ...appleEnv, APPLE_SELECT_KNOWN_RED: knownRed } });
const applePlan = JSON.parse(select('platforms') || '{}');
const kitTests = execFileSync('node', ['scripts/ci/affected.mjs', base, revision, 'kit'], { encoding: 'utf8' }).split('\n').filter(Boolean);
const applePlatforms = Object.keys(applePlan);
if (kitTests.length && !applePlatforms.includes('mac')) applePlatforms.push('kit');
record.apple_selection = {};
const batchConfig = JSON.parse(readFileSync('tests/batch-selection.json', 'utf8'));
const batchPlan = batch ? batchTests({ config: batchConfig, changed: changes, files: git('ls-files').split('\n') }) : null;
if (batch) {
  record.batch = batchPlan;
  log(`Tier 1 batch: compile, own tests and privacy: web ${batchPlan.web.length}, real server ${batchPlan.real.length}, server ${batchPlan.rust.length} files; the rest runs overnight`);
}
// Every test of a platform's own folder, for the privacy-sensitive ones.
const appleCatalogue = (platform) => git('ls-files', { ios: 'apple/SocialHubUITests', mac: 'apple/SocialHubMacUITests', watch: 'apple/SocialHubWatchUITests' }[platform])
  .split('\n').filter((file) => file.endsWith('.swift'))
  .flatMap((file) => testsIn(readFileSync(file, 'utf8'))).flatMap(({ name, methods }) => methods.map((method) => `${name}/${method}`));
record.kit_tests = kitTests;
const tier1Tests = { kit: kitTests };
for (const platform of Object.keys(applePlan)) {
  const report = JSON.parse(select(platform, '--report'));
  if (batch) Object.assign(report, batchApple({ config: batchConfig, platform, report, all: appleCatalogue(platform) }));
  record.apple_selection[platform] = { tests: report.tests, deferred: report.deferred.length, red: report.red };
  tier1Tests[platform] = report.tests;
  log(`Tier 1 ${platform}: ${applePlan[platform].test ? `${report.tests.length} test(s)` : 'compile only'}`
    + `${report.tests.length ? `: ${report.tests.join(', ')}` : ''}`
    + `${report.deferred.length ? `; ${report.deferred.length} more left to the nightly run` : ''}`
    + `${report.red.length ? `; red on dev, left to its owner: ${report.red.map((entry) => entry.test).join(', ')}` : ''}`);
}
if (kitTests.length) log(`Tier 1 kit: ${kitTests.join(', ')}`);
if (!applePlatforms.length) log('Tier 1 Apple: nothing Apple changed, no Apple run');
save();
const title = `Apple CI tier1 ${token}`;
const temporaryTag = `${tag}-${token.slice(-12)}`;
try {
  git('push', '--quiet', 'origin', `${revision}:refs/tags/${temporaryTag}`);
  if (!checkOnly) status(revision, tier1, 'pending', 'Apple and E2B checks in progress');
  // During cutover apple.yml already exists on main, but its Tier 1 job lives on the candidate.
  const ref = workflowTag ?? ((bootstrap || changes.includes('.github/workflows/apple.yml')) ? temporaryTag : 'dev');
  const workflowRevision = workflowTag
    ? git('ls-remote', '--tags', 'origin', `refs/tags/${workflowTag}`).split('\t')[0] : null;
  if (workflowTag && (!/^[0-9a-f]{40}$/.test(workflowRevision)
    || git('rev-parse', `${workflowRevision}:.github/workflows/apple.yml`)
      !== git('rev-parse', `${revision}:.github/workflows/apple.yml`))) {
    throw new Error('The retained workflow tag must point to the exact same Apple workflow definition');
  }
  const nativeInputs = {};
  if (nativeRun) {
    const previous = gh(`actions/runs/${nativeRun}`);
    const jobs = gh(`actions/runs/${nativeRun}/jobs?per_page=100`).jobs;
    if (previous.path !== '.github/workflows/apple.yml'
      || (previous.head_branch !== 'dev' && !/^ci-candidate\//.test(previous.head_branch))
      || !jobs.some((job) => job.name === 'tier1-prepare' && job.conclusion === 'success')) {
      throw new Error('The previous workflow did not prepare native dependencies for its exact candidate');
    }
    const receipt = readdirSync(join(state, 'candidates')).filter((name) => /^[0-9a-f]{40}\.json$/.test(name))
      .map((name) => JSON.parse(readFileSync(join(state, 'candidates', name), 'utf8')))
      .find((record) => record.apple === previous.html_url && `Apple CI tier1 ${record.token}` === previous.display_title);
    if (!receipt || !/^[0-9a-f]{40}$/.test(receipt.revision)) {
      throw new Error('The previous workflow lacks an exact-candidate submission receipt');
    }
    const original = execFileSync('git', ['show', `${previous.head_sha}:.github/workflows/apple.yml`], { encoding: 'utf8' });
    const checkedOut = execFileSync('git', ['show', `${revision}:.github/workflows/apple.yml`], { encoding: 'utf8' });
    const xcode = /DEVELOPER_DIR: (.+)/;
    if (original.match(xcode)?.[1] !== checkedOut.match(xcode)?.[1]) throw new Error('The native artifact uses a different Xcode');
    Object.assign(nativeInputs, { native_run: nativeRun, native_commit: receipt.revision });
  }
  // A job GitHub never ran is no test result: resubmit at once, alternating the free arm64 and
  // Intel pools (apple-capacity.mjs). Only a run that actually tested counts.
  // The Intel fallback needs the workflow version that has the runner_label input.
  const urgent = /^Fixes-Red: /m.test(git('log', '-1', '--format=%B', revision)) || process.env.SOCIALHUB_CI_URGENT === '1';
  const workflowSource = ref === 'dev' ? 'origin/dev' : revision;
  // Intel results were not valid on 22 Dec (iOS: the embedded Watch app has no x86_64 core slice;
  // Mac: VoiceRecorder.swift hit the type-checker time limit), so the Intel pool is off until both
  // build there (SOCIALHUB_APPLE_INTEL=1 to try it). Marco: a fallback only where results stay valid.
  const intel = process.env.SOCIALHUB_APPLE_INTEL === '1'
    && git('show', `${workflowSource}:.github/workflows/apple.yml`).includes('runner_label:');
  const pools = intel ? runnerLabels : runnerLabels.slice(0, 1);
  // Older workflow versions on dev run all three platforms and take no red-on-dev list.
  const selectiveWorkflow = git('show', `${workflowSource}:.github/workflows/apple.yml`).includes('known_red:');
  const testsWorkflow = git('show', `${workflowSource}:.github/workflows/apple.yml`).includes('tier1_tests:');
  // The core is built by crate name (build-core.sh) and nothing in it depends on the server crate; a changed
  // dependency still counts through Cargo.toml and Cargo.lock. Same list as "Verify inputs" in apple.yml.
  const nativePaths = ['Cargo.toml', 'Cargo.lock', 'rust-toolchain*', '.cargo', 'crates', ':(exclude)crates/socialhub-server', 'apple/CoreHeaders',
    'apple/SignalImportHeaders', 'apple/scripts/build-core.sh', 'apple/scripts/prepare-summary-runtime.sh'];
  const xcodeOf = (commit) => (git('show', `${commit}:.github/workflows/apple.yml`).match(/DEVELOPER_DIR: (.+)/) ?? [])[1];
  const reusableNative = () => {
    const records = readdirSync(join(state, 'candidates')).filter((name) => /^[0-9a-f]{40}\.json$/.test(name))
      .map((name) => { try { return JSON.parse(readFileSync(join(state, 'candidates', name), 'utf8')); } catch { return null; } })
      .filter((item) => item && Date.now() - item.started < 20 * 3600_000)
      // On dev first: GitHub keeps those commits, while a candidate's tag is deleted after its run.
      .map((item) => { let onDev = false; try { onDev = ancestor(item.revision, 'origin/dev'); } catch { /* unknown object */ } return { ...item, onDev }; })
      .sort((a, b) => (b.onDev - a.onDev) || b.started - a.started);
    for (const item of records) {
      // Any architecture: prepare builds universal slices (build-core.sh is part of nativePaths,
      // so only artifacts from the same build script match). A dropped attempt counts when its
      // prepare finished before GitHub dropped a test job.
      const runs = (item.apple_attempts ?? (item.apple ? [{ id: Number(item.apple.split('/').at(-1)) }] : [])).slice().reverse();
      for (const entry of runs) {
        try {
          execFileSync('git', ['diff', '--quiet', item.revision, revision, '--', ...nativePaths]);
          if (xcodeOf(item.revision) !== xcodeOf(revision)) continue;
          const jobs = gh(`actions/runs/${entry.id}/jobs?per_page=100`).jobs ?? [];
          if (jobs.some((job) => job.name === 'tier1-prepare' && job.conclusion === 'success')) {
            return { native_run: String(entry.id), native_commit: item.revision };
          }
        } catch { /* missing object, changed inputs or an expired run */ }
      }
    }
    return {};
  };
  // Same rule as for web below: only the failing tests run on the base, and only tests that fail
  // there too are left to their owner. A test this change says it fixes is never excused.
  // The comparison an earlier version of this candidate already asked for, on the same base (see adoptResults).
  let joined = null;
  // The same for tests that run again: a finished comparison of this base that already covers them decides.
  let covering = null;
  // Every finished comparison of this base, read once: it does not change any more.
  const finishedRuns = new Map();
  const finishedComparisons = () => {
    const listed = gh('actions/workflows/apple-daily.yml/runs?branch=dev&event=workflow_dispatch&per_page=100').workflow_runs
      .filter((run) => run.status === 'completed' && /^Apple daily base-[0-9a-f]{8} /.test(run.display_title) && run.display_title.endsWith(` ${base}`));
    for (const run of listed) {
      if (finishedRuns.has(run.id)) continue;
      const read = (artifact, file) => {
        const dir = mkdtempSync(join(tmpdir(), 'tier1-apple-base-'));
        try {
          execFileSync('gh', ['run', 'download', String(run.id), '-R', repo, '-n', artifact, '-D', dir], { timeout: 60_000, stdio: 'pipe' });
          return JSON.parse(readFileSync(join(dir, file), 'utf8'));
        } catch { return null; /* no such result: no answer */ } finally { rmSync(dir, { recursive: true, force: true }); }
      };
      const jobs = gh(`actions/runs/${run.id}/jobs?per_page=100`).jobs;
      const results = Object.fromEntries(Object.entries(device).map(([platform, name]) =>
        [platform, jobs.some((job) => job.name === `${name}-rerun` && !neverRan(job)) ? read(`result-${name}-rerun`, 'result.json') : null]));
      finishedRuns.set(run.id, { id: run.id, title: run.display_title, jobs, results,
        summary: Object.values(results).some(Boolean) ? read('apple-daily-summary', 'apple-daily-summary.json') : null });
    }
    return [...finishedRuns.values()];
  };
  const redOnBase = async (failed) => {
    const failures = failed.flatMap(([platform, { job }]) => {
      const names = onlyTestsFailed(platform, job)
        ? failingAppleTests(execFileSync('gh', ['api', `repos/${repo}/actions/jobs/${job.id}/logs`],
          { encoding: 'utf8', timeout: 120_000, maxBuffer: 256 * 1024 * 1024 })) : [];
      log(`Tier 1 Apple: ${platform} ran and failed${names.length ? `: ${names.join(', ')}` : ' outside its UI tests, or without a result for its other tests'}`);
      return names.length ? names.map((id) => ({ platform, id })) : [{ platform, id: null }];
    });
    record.apple_failures = failures;
    save();
    const claimed = git('log', '--format=%B', `${base}..${revision}`).split('\n').filter((line) => line.startsWith('Fixes-Red:')).join('\n');
    if (failures.some(({ id }) => !id || claimed.includes(id.split('/')[1]))) return false;
    if (!joined && covering && failures.every((failure) => covering.failures.some((known) => known.id === failure.id && known.platform === failure.platform))) joined = covering.id;
    const named = (list) => list.map(({ platform, id }) => `${device[platform]}:${id}`).join(',');
    log(`Tier 1 Apple: checking ${failures.length} failing test(s) on the base ${base.slice(0, 12)}`);
    let open = failures;
    // Only a base run without a result is repeated; a finished one decides.
    let summary = null;
    // A job GitHub drops says nothing, so it is asked for up to six times, like the platforms themselves; anything else three times.
    let empty = 0;
    for (let n = 0; n < 6 && empty < 3 && !summary; n++) {
      let dropped = false;
      let answers = [];
      try { answers = baseAnswers(failures, finishedComparisons(), base); } catch (error) { log(`Tier 1 Apple: finished comparisons could not be read (${error.message})`); }
      if (answers.length) {
        record.apple_base_answers = answers;
        const green = answers.filter(({ answer }) => answer === 'green');
        const red = answers.filter(({ answer }) => answer === 'red');
        if (green.length || red.length === answers.length) record.apple_base_check = (green[0] ?? red[0]).run;
        if (green.length) {
          record.apple_base_unproven = false;
          save();
          log(`Tier 1 Apple: not red on dev in a finished comparison, so this change must fix them: ${green.map((item) => `${named([item])} (run ${item.run})`).join(', ')}`);
          return false;
        }
        if (red.length) log(`Tier 1 Apple: ${red.length} already red on this very dev version in finished comparisons (${[...new Set(red.map(({ run }) => run))].join(', ')})`);
        open = failures.filter((_, i) => !answers[i].answer);
        save();
        if (!open.length) { summary = { failed_tests: [] }; break; }
      }
      const only = named(open);
      const date = `base-${randomUUID().slice(0, 8)}`;
      const inputs = { source_commit: base, date, only };
      let baseTitle = `Apple daily ${date} ${base}`;
      const dir = mkdtempSync(join(tmpdir(), 'tier1-apple-base-'));
      try {
        let id = joined;
        joined = null;
        if (id && gh(`actions/runs/${id}`).status === 'completed') id = null; // finished: what it says is in the answers above
        if (id) {
          baseTitle = gh(`actions/runs/${id}`).display_title;
          if (!/^Apple daily base-[0-9a-f]{8} /.test(baseTitle) || !baseTitle.endsWith(` ${base}`)) throw new Error(`run ${id} is no check of this base`);
          log(`Tier 1 Apple: using the check of the base that is already there (run ${id})`);
        } else {
          id = await admit({ ref: 'dev', inputs }, { action: 'dispatch-nightly', maxMinutes: 90 })
            ?? await dispatch('apple-daily.yml', 'dev', inputs, baseTitle);
        }
        record.apple_base_check = id;
        save();
        // Like every other Mac job: asked for again at once when GitHub had no Mac, and never cut off while it works.
        const { retry } = await watchCapacity(id, baseTitle, 90);
        if (retry) { dropped = true; throw new Error(retry); }
        execFileSync('gh', ['run', 'download', String(id), '-R', repo, '-n', 'apple-daily-summary', '-D', dir], { timeout: 60_000 });
        const report = JSON.parse(readFileSync(join(dir, 'apple-daily-summary.json'), 'utf8'));
        if (report.source_sha !== base) throw new Error('the report covers another revision');
        if (!baseRan(open, report)) throw new Error(`run ${id} never ran the tests`);
        summary = report;
      } catch (error) {
        if (!dropped) empty++;
        log(`Tier 1 Apple: the base check gave no evidence (${error.message})${n < 5 && empty < 3 ? '; checking again' : '; the failures block'}`);
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    }
    record.apple_base_unproven = !summary;
    save();
    if (!summary) return false;
    const sensitive = batch ? sensitiveRed(failures.map(({ id }) => id).filter(Boolean), batchConfig) : [];
    if (sensitive.length) {
      log(`Tier 1 Apple: privacy-sensitive, so red blocks even if dev has it too: ${sensitive.join(', ')}`);
      return false;
    }
    const own = open.length ? notRedOnBase(open, summary) : [];
    if (own.length) {
      log(`Tier 1 Apple: not red on dev, so this change must fix them: ${own.map(({ platform, id }) => `${platform} ${id}`).join(', ')}`);
      return false;
    }
    for (const [platform] of failed) proven[platform].red_on_dev = true;
    record.apple_red_on_dev = failures;
    save();
    log(`Tier 1 Apple: already red on dev, left to its owner, not blocking: ${named(failures)}`);
    return true;
  };
  // Runs the platforms, repeating only those GitHub never ran, until each has a real result.
  const proven = {};
  // A rebase over changes that reach no app build keeps the platforms this candidate already passed
  // (24 Dec: every web landing threw away finished Mac runs of the candidates behind it).
  const earlierCandidates = () => readdirSync(join(state, 'candidates')).filter((name) => /^[0-9a-f]{40}\.json$/.test(name))
      .map((name) => { try { return JSON.parse(readFileSync(join(state, 'candidates', name), 'utf8')); } catch { return null; } })
      .filter((item) => item && item.revision !== revision).concat(previous?.base === base ? previous : [])
      .filter((item) => item.apple_attempts?.length && item.apple_selection
        && Date.now() - item.started < 20 * 3600_000).sort((a, b) => b.started - a.started);
  const sameInputs = (item, changed, anyTests = false) => {
    const tests = (selection) => (anyTests ? [] : Object.entries(selection).map(([platform, entry]) => [platform, entry.tests]).sort());
    return sameAppleInputs({
      changed, before: tests(item.apple_selection), after: tests(record.apple_selection),
      crateToml: (name) => { try { return git('show', `${revision}:crates/${name}/Cargo.toml`); } catch { return null; } },
      lock: { before: git('show', `${item.revision}:Cargo.lock`), after: git('show', `${revision}:Cargo.lock`) },
    });
  };
  const allRedOnBase = (platform, job) => {
    const names = failingAppleTests(execFileSync('gh', ['api', `repos/${repo}/actions/jobs/${job.id}/logs`], { encoding: 'utf8', timeout: 120_000, maxBuffer: 256 * 1024 * 1024 }));
    return names.length > 0 && baseAnswers(names.map((id) => ({ platform, id })), finishedComparisons(), base).every(({ answer }) => answer === 'red');
  };
  const adoptResults = () => {
    for (const item of earlierCandidates()) {
      try {
        const changed = git('diff', '--name-only', item.revision, revision).split('\n').filter(Boolean);
        const uiTestsOnly = changed.some((file) => uiTest.test(file));
        if (!uiTestsOnly && item.kit_tests && JSON.stringify(item.kit_tests) !== JSON.stringify(kitTests)) continue;
        // The Watch app and its tests use nothing of the iPhone's UI tests: its result holds when only those changed.
        if (uiTestsOnly && JSON.stringify(item.apple_selection.watch?.tests) !== JSON.stringify(record.apple_selection.watch?.tests)) continue;
        if (!sameInputs(item, uiTestsOnly ? changed.filter((file) => !uiTest.test(file)) : changed, uiTestsOnly)) continue;
        // A failure whose base check never ran stays a failure here: only that check is repeated.
        const unproven = item.apple_base_unproven ?? Boolean(item.apple_base_check
          && gh(`actions/runs/${item.apple_base_check}/jobs?per_page=100`).jobs.some(neverRan));
        for (const { id } of item.apple_attempts) {
          for (const [platform, result] of Object.entries(outcomes(gh(`actions/runs/${id}/jobs?per_page=100`).jobs, required()))) {
            // A failure whose comparison with this very base was asked for: that comparison decides, here as there.
            const compared = result.state === 'failed' && !unproven && item.base === base && item.apple_base_check
              && item.apple_failures?.length && item.apple_failures.every((failure) => failure.id && failure.platform === platform);
            if (uiTestsOnly && platform !== 'watch') continue;
            if (proven[platform] || result.state === 'missing') continue;
            // Its red tests are all red on this very dev version already: another run could only say the same.
            const answered = result.state === 'failed' && !unproven && !compared && item.base === base && onlyTestsFailed(platform, result.job)
              && allRedOnBase(platform, result.job);
            if (!(result.state === 'passed' || unproven || compared || answered)) continue;
            if (compared) joined = item.apple_base_check;
            proven[platform] = { ...result, run: id };
            record.apple_reused = { ...record.apple_reused, [platform]: { run: id, revision: item.revision } };
            log(`Tier 1 Apple: ${platform} already ${result.state} in run ${id} on ${item.revision.slice(0, 12)} with the same app inputs and tests`);
          }
        }
      } catch { /* a missing object or an expired run proves nothing */ }
    }
    save();
  };
  // Only UI test files differ from a finished iPhone run and the app is the same: its green results stay, and only the tests
  // that use something changed, that were red, or that did not run there are asked for (26 Dec 2026: one repaired test
  // helper cost a full 87-minute round). The Mac always runs again: its UI tests share files of that folder.
  const uiTest = /^apple\/SocialHubUITests\/[^/]+\.swift$/;
  const adoptUnchangedTests = () => {
    if (!testsWorkflow || !selectiveWorkflow || proven.ios || !tier1Tests.ios?.length) return;
    const sources = (commit) => Object.fromEntries(git('ls-tree', '-r', '--name-only', commit, 'apple/SocialHubUITests/').split('\n')
      .filter((file) => uiTest.test(file)).map((file) => [file, git('show', `${commit}:${file}`)]));
    let best = null;
    for (const item of earlierCandidates()) {
      try {
        const changed = git('diff', '--name-only', item.revision, revision).split('\n').filter(Boolean);
        if (!item.apple_selection.ios || !changed.some((file) => uiTest.test(file)) || !sameInputs(item, changed.filter((file) => !uiTest.test(file)), true)) continue;
        for (const { id } of item.apple_attempts) {
          const { state: was, job } = outcomes(gh(`actions/runs/${id}/jobs?per_page=100`).jobs, ['ios']).ios;
          if (was === 'missing' || (was === 'failed' && !onlyTestsFailed('ios', job))) continue;
          const red = was === 'passed' ? [] : failingAppleTests(execFileSync('gh', ['api', `repos/${repo}/actions/jobs/${job.id}/logs`],
            { encoding: 'utf8', timeout: 120_000, maxBuffer: 256 * 1024 * 1024 }));
          if (was === 'failed' && !red.length) continue;
          const tests = rerun({ before: sources(item.revision), after: sources(revision), selection: tier1Tests.ios, had: item.apple_selection.ios.tests, red });
          if (!tests || (best && best.tests.length <= tests.length)) continue;
          best = { run: id, revision: item.revision, tests,
            check: item.base === base && item.apple_base_check && !item.apple_base_unproven && item.apple_failures?.every((failure) => failure.id)
              ? { id: item.apple_base_check, failures: item.apple_failures } : null };
        }
      } catch { /* a missing object or an expired run proves nothing */ }
    }
    if (!best) return;
    record.apple_kept = { ios: { run: best.run, revision: best.revision, again: best.tests } };
    log(`Tier 1 Apple: the app is the same as in run ${best.run} on ${best.revision.slice(0, 12)}, only UI test files changed: `
      + `${tier1Tests.ios.length - best.tests.length} iPhone tests keep their result, ${best.tests.length} run again: ${best.tests.join(', ') || 'none'}`);
    tier1Tests.ios = best.tests;
    covering = best.check;
    save();
  };
  const required = () => (selectiveWorkflow ? applePlatforms : platforms);
  const missing = () => required().filter((platform) => !proven[platform]);
  const partial = git('show', `${workflowSource}:.github/workflows/apple.yml`).includes('tier1_platforms:');
  const attempt = async () => {
    adoptResults();
    adoptUnchangedTests();
    const carried = Object.entries(proven).filter(([, result]) => result.state === 'failed');
    if (Object.keys(proven).length) record.apple = `https://github.com/${repo}/actions/runs/${(carried[0]?.[1] ?? Object.values(proven).at(-1)).run}`;
    // The comparison of red tests and the platforms GitHub still owes run side by side (Marco, 26 Dec 2026: no waiting
    // for one Mac before the next is asked for). A comparison that ends badly ends the check at once.
    const judging = new Set();
    let judged = Promise.resolve(true);
    let lose;
    const lost = new Promise((resolve) => { lose = resolve; });
    const compare = (failed) => {
      for (const [platform] of failed) judging.add(platform);
      const one = redOnBase(failed).then((ok) => { if (!ok) lose('lost'); return ok; });
      judged = Promise.all([judged, one]).then((all) => all.every(Boolean));
    };
    const finish = async () => ({ conclusion: await judged ? 'success' : 'failure', html_url: record.apple });
    if (carried.length) compare(carried);
    if (!missing().length) return finish();
    for (let n = 0; n < 6; n++) {
      const label = pools[n % pools.length];
      const attemptToken = n ? `${token}-r${n}` : token;
      const attemptTitle = `Apple CI tier1 ${attemptToken}`;
      // Reuse the Rust core and summary runtime of an earlier run when their inputs are unchanged:
      // GitHub caches are scoped to each run's one-off tag, so without this every candidate built
      // the same core again (about 30 of its Mac minutes).
      const native = nativeRun ? nativeInputs : reusableNative();
      if (!nativeRun && native.native_run) log(`Tier 1 reuses the native dependencies of run ${native.native_run} (${native.native_commit.slice(0, 12)})`);
      const inputs = {
        mode: 'tier1', source_commit: revision, base_commit: base, dispatch_token: attemptToken, candidate_slot: slot,
        ...(selectiveWorkflow ? { tier1_platforms: JSON.stringify(missing()), known_red: knownRed } : {}),
        ...(testsWorkflow ? { tier1_tests: JSON.stringify(tier1Tests) } : {}),
        ...(label === runnerLabels[0] ? {} : { runner_label: label }), ...native,
        ...(!selectiveWorkflow && partial && missing().length < platforms.length ? { tier1_platforms: JSON.stringify(missing()) } : {}),
      };
      const queued = Date.now();
      const id = await Promise.race([lost, admit({ ref, inputs, priority: urgent ? 'urgent' : 'normal' }, {
        onWait: (n) => log(`Tier 1 waits for a shared macOS slot (${n} min${urgent ? ', urgent' : ''})`),
      })]) ?? await dispatch('apple.yml', ref, inputs, attemptTitle);
      if (id === 'lost') return finish();
      record.queue_seconds = (record.queue_seconds ?? 0) + Math.round((Date.now() - queued) / 1000);
      log(`Tier 1 Apple run ${id} for ${revision} on ${label}`);
      record.apple = `https://github.com/${process.env.SOCIALHUB_GITHUB_REPO ?? 'glowingkitty/socialhub'}/actions/runs/${id}`;
      record.apple_attempts = [...(record.apple_attempts ?? []), { id, label, at: Date.now() }];
      save();
      const outcome = await Promise.race([lost, watchCapacity(id, attemptTitle, 90)]);
      if (outcome === 'lost') return finish();
      if (outcome.run && workflowRevision && outcome.run.head_sha !== workflowRevision) throw new Error('The Apple workflow tag moved');
      const jobs = gh(`actions/runs/${id}/jobs?per_page=100`).jobs;
      const results = outcomes(jobs, required());
      if (outcome.run) {
        const spent = budget(jobs, { queueSeconds: record.queue_seconds ?? 0, runCreated: outcome.run.created_at,
          budgetMinutes: JSON.parse(readFileSync('tests/apple-selection.json', 'utf8')).budget_minutes ?? 15 });
        record.apple_budget = spent;
        log(`Tier 1 ${spent.line}`);
      }
      for (const [platform, result] of Object.entries(results)) {
        if (result.state !== 'missing') proven[platform] ??= { ...result, run: id };
      }
      const failed = Object.entries(proven).filter(([platform, result]) => result.state === 'failed' && !judging.has(platform));
      if (failed.length) compare(failed);
      if (!missing().length) return finish();
      // Finished without GitHub dropping a platform: the shared build failed or the run was cancelled.
      if (outcome.run && !missing().some((platform) => results[platform].job && neverRan(results[platform].job))) {
        if (outcome.run.conclusion !== 'success') return outcome.run;
        throw new Error(`The run did not pass the Tier 1 Apple jobs ${missing().join(', ')}`);
      }
      record.apple_attempts.at(-1).dropped = outcome.retry ?? 'GitHub dropped a platform';
      save();
      log(`Tier 1 Apple run ${id}: ${record.apple_attempts.at(-1).dropped}; repeating ${missing().join(', ')}`);
      if (readFileSync(current, 'utf8') !== token) throw new Error('A newer candidate superseded this submission');
    }
    record.capacity = true;
    throw new Error('GitHub did not run the Apple jobs after 6 attempts (capacity); no test result');
  };
  // A change that reaches no app build (server, infra, docs, web, CI scripts) gets no Apple run
  // (owner, 23 Dec 2026; scripts/ci/apple-relevant.mjs). Web, real-backend and E2B checks still run.
  const lockAt = (commit) => { try { return git('show', `${commit}:Cargo.lock`); } catch { return ''; } };
  const relevantAt = (head, changed) => appleRelevant({
    changed,
    crateToml: (name) => { try { return git('show', `${head}:crates/${name}/Cargo.toml`); } catch { return null; } },
    lock: { before: lockAt(base), after: lockAt(head) },
    patch: (file) => git('diff', base, head, '--', file),
  });
  const relevance = relevantAt(revision, changes);
  const appleChanged = relevance.needed;
  // Owner, 23 Dec 2026: the server and web part of a mixed candidate lands without waiting for a Mac.
  // When the first commits reach no app build, that prefix is tested on its own in E2B and
  // fast-forwards dev at once; the rest still lands only after Apple. Put server/web commits first.
  let prefix = null;
  if (appleChanged && !checkOnly && !bootstrap && !batch) {
    for (const commit of git('rev-list', '--reverse', `${base}..${revision}`).split('\n').filter(Boolean)) {
      if (relevantAt(commit, git('diff', '--name-only', base, commit).split('\n')).needed) break;
      prefix = commit;
    }
  }
  log(appleChanged ? `Tier 1 Apple runs: ${relevance.reason}` : `Tier 1 Apple: no Apple run (${relevance.reason})`);
  // Safe default: a change that may reach an app build but selects no platform compiles all three.
  if (appleChanged && !applePlatforms.length) applePlatforms.push('ios', 'mac', 'watch');
  const apple = !appleChanged ? Promise.resolve({ conclusion: 'success', html_url: null }) : attempt();
  // A large selection runs in parallel E2B sandboxes of about 60 specs each, so a change to a shared
  // file (app shell, fixtures, i18n) still fits the 30 min limit (23 Dec: 4 commits selected all 290
  // specs and timed out). A batch of many commits is refused: each fix goes through on its own.
  const webSpecs = batch ? batchPlan.web : selected('web');
  // What is live already was checked one by one and only comes back with the merge of main.
  // The limit keeps the web round short. A repair of red tests starts none (--finished-on), so there it is the finished round that counts.
  const commits = Number(git('rev-list', '--count', '--no-merges', `${base}..${finishedOn ? sha(finishedOn) : revision}`, '--not', 'origin/main').trim());
  const batchLimit = Number(process.env.SOCIALHUB_TIER1_MAX_COMMITS ?? 25);
  if (!batch && commits > batchLimit && webSpecs.length > 120) {
    throw new Error(`Candidate is a batch of ${commits} commits selecting ${webSpecs.length} web specs: `
      + 'split it into one candidate per fix or feature and submit each on its own.');
  }
  const shardsOf = (specs) => {
    // About 30 specs per sandbox, up to 12 (23 Dec: 400-540 tests per 8 GiB sandbox lost browsers under
    // load in three runs in a row; the same tests passed alone). E2B is plentiful: time over credits.
    const count = Math.min(12, Math.max(1, Math.ceil(specs.length / 30)));
    return Array.from({ length: count }, (_, n) => specs.filter((_, i) => i % count === n));
  };
  const chunks = shardsOf(webSpecs);
  const shards = chunks.length;
  if (shards > 1) log(`Tier 1 web runs ${webSpecs.length} specs in ${shards} parallel sandboxes`);
  // A machine that is lost, or stops before any test has a result, is replaced for its own part (Marco, 26 Dec 2026: a broken
  // connection made a whole TestFlight round red). A part with a red test is never run again.
  const part = (name, run) => runPart(run, { name, done: ({ code, text }) => code === 0 || (code === 1 && failingTests(text).length > 0) });
  const webRun = (commit, specs) => processOutput('scripts/e2b.sh',
    ['--revision', commit, '--timeout', '1800', 'tier1-web', ...specs, '--skip-quarantined']);
  const realRun = (commit, specs) => processOutput('scripts/e2b.sh',
    ['--revision', commit, '--timeout', '3600', 'web-core', ...specs, '--retries=0', '--skip-quarantined']);
  // Owner, 23 Dec 2026: a test already red on dev never blocks a change that did not cause it. The
  // failing tests run on the base alone; tests that fail there too are reported to their owner and do
  // not block. Any failure the base does not have blocks as before. Web and real backend alike.
  const judge = async (name, field, runs, specs, rerun) => {
    // A test file dev does not have gives no answer there, however often it is asked (26 Dec 2026: 45 minutes for nothing).
    const onBase = async (wanted) => {
      const absent = wanted.filter((spec) => !existsAt(base, spec));
      if (!absent.length) return rerun(wanted);
      log(`Tier 1 ${name}: not on dev ${base.slice(0, 12)}, so nothing to compare with, and the red test blocks: ${absent.join(', ')}`);
      return { code: 1, text: '' };
    };
    const { code, red } = await verdict(runs, specs, onBase, (tests) =>
      log(`Tier 1 ${name}: ${tests.length} failing test(s); checking them on the base ${base.slice(0, 12)} alone`));
    const sensitive = batch ? sensitiveRed(red, batchConfig) : [];
    if (sensitive.length) {
      log(`Tier 1 ${name}: privacy-sensitive, so red blocks even if dev has it too: ${sensitive.join(', ')}`);
      return 1;
    }
    if (red.length) {
      record[field] = red;
      log(`Tier 1 ${name}: already red on dev, left to its owner, not blocking: ${red.join(', ')}`);
    }
    return code;
  };
  const finished = finishedLog && (() => {
    const log1 = readFileSync(finishedLog, 'utf8');
    const on = finishedOn ? sha(finishedOn) : revision;
    if (!webPassed(log1, { revision: on, specs: webSpecs.length, shards })) throw new Error(`${finishedLog}: not every web part of ${on.slice(0, 12)} passed there`);
    const first = realRunOf(log1, on, finishedLog);
    const missing = (batch ? batchPlan.real : selected('real')).filter((spec) => !first.found.some(({ file }) => file === spec));
    if (missing.length) throw new Error(`${finishedLog}: these real-server tests did not run there: ${missing.join(', ')}`);
    if (finishedOn) {
      if (on === revision || !ancestor(on, revision)) throw new Error(`${on.slice(0, 12)} is not an earlier commit of this candidate`);
      const files = repaired({ red: first.red, changed: git('diff', '--no-renames', '--name-only', on, revision).split('\n').filter(Boolean), repeats: runsIn(repeatsHere, revision) });
      log(`Tier 1: the results of ${on.slice(0, 12)} are kept (${finishedLog}); only the repaired file runs again: ${files.join(', ')}`);
      record.finished_round = { log: finishedLog, on, here: repeatsHere, again: files };
      // Every test of the file once, over four machines: on one it took 42 minutes (26 Dec 2026).
      const shares = files.flatMap((spec) => [1, 2, 3, 4].map((n) => [spec, '--fully-parallel', `--shard=${n}/4`]));
      return Promise.all(shares.map((share, n) => part(`Tier 1 real backend, repaired test ${n + 1}/${shares.length}`, () => realRun(revision, share))))
        .then((runs) => judge('real backend', 'real_red_on_dev', runs, files, (specs) => realRun(base, specs)));
    }
    // The live version the repeats ran on: main, or an earlier one that main contains when a web fix went live meanwhile.
    const liveCommit = option('live') ? sha(option('live')) : main;
    if (!ancestor(liveCommit, main) || first.red.some((title) => git('diff', '--name-only', liveCommit, main, '--', `frontend/${title.split(' › ')[0]}`))) {
      throw new Error(`${liveCommit.slice(0, 12)} is not the live version, or the red test changed on main since`);
    }
    const [here, live] = [[first, ...runsIn(repeatsHere, revision)], runsIn(repeatsLive, liveCommit)];
    const explained = JSON.parse(readFileSync(new URL('../../tests/web-release-explained.json', import.meta.url), 'utf8')).tests;
    const judged = first.red.map((title) => ({ title, ...redVerdict({ title, here, live, revision, entry: explained.find(({ id }) => id.replace(/ \[[\w-]+\]$/, '') === title) }) }));
    for (const { title, blocks, why } of judged) log(`Tier 1 real backend: ${blocks ? 'BLOCKS' : 'does not block'}: ${title}: ${why}`);
    log(`Tier 1: web and real-server results of the finished round are kept (${finishedLog}); live was ${liveCommit.slice(0, 12)}`);
    record.finished_round = { log: finishedLog, here: repeatsHere, live: repeatsLive, live_commit: liveCommit, judged };
    return judged.some(({ blocks }) => blocks) ? 1 : 0;
  })();
  const web = finishedLog ? Promise.resolve(0) : Promise.all(chunks.map((chunk, n) => part(`Tier 1 web ${n + 1}/${shards}`, () => webRun(revision, chunk))))
    .then((runs) => judge('web', 'web_red_on_dev', runs, webSpecs, (specs) => webRun(base, specs)));
  const real = batch ? batchPlan.real : selected('real');
  record.real_specs = real; // a release of this exact revision does not repeat what is green here
  save();
  // Like the release check: every selected test, each group on its own machine with its own server and
  // database (25 Dec: 63 files one after another took 40 minutes). A lost machine still blocks.
  const realParts = realGroups(real, JSON.parse(readFileSync('tests/release-selection.json', 'utf8')));
  if (realParts.length > 1) log(`Tier 1 real backend runs ${real.length} specs in ${realParts.length} parallel sandboxes`);
  const backend = finishedLog ? Promise.resolve(finished) : !real.length ? Promise.resolve(0) : Promise.all(realParts.map((group, n) => part(`Tier 1 real backend ${n + 1}/${realParts.length}`, () => realRun(revision, group))))
    .then((runs) => judge('real backend', 'real_red_on_dev', runs, real, (specs) => realRun(base, specs)));
  // Tier 1 leaves the server's own tests to the server release; a batch runs its own and the privacy-sensitive ones here.
  const rustTests = (tests) => tests.flatMap((name) => ['--test', name]);
  const serverParts = batch ? split(batchPlan.rust, JSON.parse(readFileSync('scripts/ci/rust-weights.json', 'utf8')), 4) : [];
  const server = Promise.all([
    ...(batch ? [processResult('scripts/e2b.sh', ['--revision', revision, '--timeout', '3600', 'rust-lint'])] : []),
    ...serverParts.map((names) => processResult('scripts/e2b.sh', ['--revision', revision, '--timeout', '3600', 'rust-test', '-p', 'socialhub-server', ...rustTests(names), '--no-fail-fast', '--', '--test-threads=2'])),
  ]).then((codes) => codes.find(Boolean) ?? 0);
  const existsAt = (commit, spec) => {
    try { git('cat-file', '-e', `${commit}:frontend/${spec.replace(/^frontend\//, '')}`); return true; } catch { return false; }
  };
  const early = !prefix || finishedLog ? Promise.resolve() : (async () => {
    log(`Tier 1: the server and web part ${prefix.slice(0, 12)} is tested on its own and lands without the Mac`);
    const real = selected('real', prefix);
    const codes = await Promise.all([
      // The early part must pass every web spec the whole candidate selects, not only its own: a
      // spec the later commits update then fails here and the part waits for the whole (23 Dec:
      // an early part landed half a web feature and turned post-documents red on dev).
      ...shardsOf([...new Set([...selected('web', prefix), ...webSpecs.filter((spec) => existsAt(prefix, spec))])])
        .map((chunk) => webRun(prefix, chunk).then((run) => run.code)),
      real.length ? processResult('scripts/e2b.sh', ['--revision', prefix, '--timeout', '3600', 'web-core', ...real, '--retries=0', '--skip-quarantined']) : 0,
    ]);
    if (codes.some(Boolean)) return log('Tier 1: the server and web part failed on its own; it waits for the whole candidate');
    if (readFileSync(current, 'utf8') !== token) return;
    fetchBranches();
    if (sha('origin/dev') !== base) return log('Tier 1: dev advanced; the server and web part waits for the whole candidate');
    status(prefix, tier1, 'success', 'server and web part of a mixed candidate; no app build reached');
    lockedGit(join(state, 'integration.lock'), 'push', 'origin', `${prefix}:refs/heads/dev`);
    record.early = prefix;
    save();
    log(`Tier 1 landed the server and web part ${prefix} on dev; the Apple part follows`);
  })().catch((error) => log(`Tier 1: the server and web part did not land early: ${error.message}`));
  const results = await Promise.allSettled([apple, web, backend, server]);
  await early;
  if (readFileSync(current, 'utf8') !== token) throw new Error('A newer candidate superseded this submission');
  for (const result of results) if (result.status === 'rejected') log(result.reason.message);
  const [appleResult, webResult, backendResult, serverResult] = results.map((r) => r.status === 'fulfilled' ? r.value : null);
  const green = appleResult?.conclusion === 'success' && webResult === 0 && backendResult === 0 && serverResult === 0;
  Object.assign(record, {
    // A run GitHub never started is no verdict on the change: an infrastructure error, not red.
    state: green ? 'success' : (record.capacity && webResult === 0 && backendResult === 0 && serverResult === 0 ? 'error' : 'failure'), apple: appleResult?.html_url, web: webResult, backend: backendResult, server: serverResult,
    seconds: Math.round((Date.now() - started) / 1000),
  });
  if (!checkOnly) status(revision, tier1, record.state, `Apple ${appleResult?.conclusion ?? 'error'}, web ${webResult}, real ${backendResult}; ${record.seconds}s`, record.apple);
  save();
  log(`Tier 1 ${record.state} ${revision} ${record.seconds}s (Apple ${record.apple ?? 'not started'})`);
  if (!green) process.exitCode = 1;
  else if (!checkOnly) {
    // The branch rules apply the same status on GitHub. The update can only fast-forward;
    // a candidate based on an older dev receives a rejection and must be retested after rebasing.
    if (bootstrap) {
      git('fetch', '--quiet', 'origin', 'main');
      if (remoteDev() !== devAtStart || sha('origin/main') !== main) throw new Error('Release branches changed during bootstrap');
      execFileSync('node', ['scripts/ci/rules.mjs', '--apply'], { stdio: 'inherit' });
    } else {
      fetchBranches();
      // Stacked candidates: when dev moved to a commit this revision already contains, the tested tree is
      // exactly what lands. Not when a failure was excused, because it was compared with the older base.
      const tip = sha('origin/dev');
      const excused = [record.web_red_on_dev, record.real_red_on_dev, record.apple_red_on_dev].some((list) => list?.length);
      if (![base, record.early].includes(tip) && (excused || !ancestor(tip, revision))) {
        throw new Error('Dev advanced. Rebase onto origin/dev and submit the new revision');
      }
    }
    lockedGit(join(state, 'integration.lock'), 'push', 'origin', `${revision}:refs/heads/dev`);
    record.integrated = true;
    save();
    if (chat) {
      lifecycle('register-candidate', 'socialhub', revision, ...(testflight ? ['--testflight'] : []));
      // TestFlight is built from dev three times a day (owner decision, 22 Dec 2026).
      if (testflight) execFileSync('scripts/testflight-batch.sh', ['request', '--chat', chat, '--commit', revision], { stdio: 'inherit' });
      lifecycle('wait-release', 'socialhub', revision, 'promotion');
    }
  }
} catch (error) {
  log(error.message);
  if (record.state === 'pending') {
    record.state = readFileSync(current, 'utf8') === token ? 'error' : 'superseded';
    save();
    if (!checkOnly && record.state === 'error') status(revision, tier1, 'error', 'Tier 1 did not complete');
  }
  process.exitCode = 1;
} finally {
  if (waitKey && !checkOnly && record.state !== 'superseded') {
    try {
      waiter('fire', chat, waitKey, ['--message', `SocialHub Tier 1 ${record.state} for ${revision} in ${record.seconds ?? '?'} s. ${record.integrated ? `Integrated on dev.${record.testflight ? ' Queued for the next TestFlight batch from dev (08, 13 and 18 UTC).' : ''}` : 'The candidate needs attention before integration.'} ${record.apple ?? ''}`]);
    } catch (error) {
      log(`Could not deliver Tier 1 result for ${revision}: ${error.message}`);
    }
  }
  try {
    if (waitKey && !checkOnly && record.state === 'superseded') waiter('clear', chat, waitKey, []);
    git('push', '--quiet', 'origin', `:refs/tags/${temporaryTag}`);
  } catch {
    log(`Could not remove temporary tag ${temporaryTag}`);
  }
}

// Runs a command, shows its output as it comes and keeps it for reading the failing tests.
