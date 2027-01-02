// Tier 2: the six-hourly (and on-demand) full run on the newest dev revision, promotion to main,
// and attribution of new failures to the chat whose change caused them.
//
// Gate (owner decision, 22 Dec 2026): tests in tests/quarantine.json are reported but do not block;
// every other failure, flaky test, missing shard or crash blocks. Core flows are never quarantined.
// Apple UI classes rotate (one sixth per run, core flows always) so a run fits in about an hour on
// three of GitHub's five free macOS slots; E2B runs every web, Rust and CLI suite each time.
// New failures are attributed with targeted reruns of only the failing tests at the integrated
// candidates since the previous full run, not with full-suite bisects.
import { execFileSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, readdirSync, renameSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { evaluateE2B } from './web-gate.mjs';
import { evaluateApple } from './apple-gate.mjs';
import { matcher } from './quarantine.mjs';
import { failingIds } from './web-red.mjs';
import { admit } from './apple-capacity.mjs';
import { ownerOfTest, revertCheck } from './revert.mjs';
import { readList, report as unreliable } from './flaky.mjs';
import {
  ancestor, checkStatus, dispatch, fetchBranches, gh, git, lockedGit, log, mainCheckout, processOutput, processResult,
  promotion, repo, sha, state, status, tier1, waiter, watch,
} from './github.mjs';

const runs = join(state, 'runs');
const latest = join(state, 'latest.json');
const request = join(state, 'request');
const culpritsFile = join(state, 'culprits.json');
mkdirSync(runs, { recursive: true, mode: 0o700 });
const read = (file) => JSON.parse(readFileSync(file, 'utf8'));
const maybeRead = (file) => existsSync(file) ? read(file) : undefined;
function save(file, value) {
  const temp = `${file}.tmp`;
  writeFileSync(temp, JSON.stringify(value, null, 2), { mode: 0o600 });
  renameSync(temp, file);
}

export const rotations = 6;
// Apple UI tests run overnight in slices (owner decision, 22 Dec 2026): one slice an hour from
// 22:00 to 03:00 UTC, so a night covers every class and the day's macOS slots stay with Tier 1.
const rotationOf = (time) => `${((new Date(time).getUTCHours() + 2) % 24) % rotations + 1}/${rotations}`;
const e2bJobs = ['frontend', 'playwright-1', 'playwright-2', 'playwright-3', 'playwright-4', 'motion',
  ...[1, 2, 3, 4].map((n) => `web-core-${n}`), ...[1, 2, 3, 4, 5, 6].map((n) => `rust-test-${n}`), 'rust-lint', 'cli', 'shell-lint'];
const appleWorkflowMinutes = 150;

/** The quarantine and core flows as committed at the tested revision. */
function quarantineAt(revision) {
  try {
    const at = (path) => JSON.parse(git('show', `${revision}:${path}`));
    return matcher(at('tests/quarantine.json'), at('tests/core-flows.json'));
  } catch {
    return () => null;
  }
}

async function appleRun(revision, id, dir, report, inputs = {}) {
  const deadline = Date.now() + appleWorkflowMinutes * 60_000;
  for (let attempt = 1; attempt <= 2; attempt++) {
    const date = `${id}-${attempt}`;
    const title = `Apple daily ${date} ${revision}`;
    // Admission through the shared Apple queue, like Tier 1 (one policy for both projects).
    const payload = { ref: 'dev', inputs: { source_commit: revision, date, ...inputs } };
    const runId = await admit(payload, { action: 'dispatch-nightly', maxMinutes: 60, onWait: (n) => log(`Apple full run waits for macOS slots (${n} min)`) })
      ?? await dispatch('apple-daily.yml', 'dev', payload.inputs, title);
    const evidence = { run_id: runId, url: `https://github.com/${repo}/actions/runs/${runId}`, ...inputs };
    report(evidence);
    const run = await watch(runId, title, Math.max(1, Math.ceil((deadline - Date.now()) / 60_000)));
    evidence.conclusion = run.conclusion;
    evidence.seconds = Math.round((Date.parse(run.updated_at) - Date.parse(run.created_at)) / 1000);
    const jobs = gh(`actions/runs/${runId}/jobs?per_page=100`).jobs;
    const capacity = jobs.some((job) => job.conclusion === 'cancelled'
      && !job.runner_name && !(job.steps ?? []).length);
    if (capacity && attempt === 1 && Date.now() < deadline) {
      log(`Retrying Apple for ${revision}: a hosted runner was unavailable`);
      continue;
    }
    if (capacity) return { ...evidence, capacity: true };
    execFileSync('gh', ['run', 'download', String(runId), '-R', repo, '-n', 'apple-daily-summary', '-D', dir], { timeout: 60_000 });
    const summary = read(join(dir, 'apple-daily-summary.json'));
    if (summary.source_sha !== revision) throw new Error(`Apple report does not cover ${revision}`);
    return { ...evidence, summary };
  }
}

async function full(revision, previous, purpose) {
  const started = Date.now();
  const id = `${new Date(started).toISOString().replaceAll(':', '')}-${randomUUID().slice(0, 8)}`;
  const dir = join(runs, id);
  const target = join(dir, 'result.json');
  mkdirSync(dir, { mode: 0o700 });
  const rotation = rotationOf(started);
  const result = {
    purpose, branch: 'dev', sha: revision, previous_sha: previous, started: new Date(started).toISOString(),
    rotation, status: 'running', finalization: 'open', areas: {}, failed_tests: [], flaky_tests: [], problems: [],
    commit_range: `${previous.slice(0, 9)}..${revision.slice(0, 9)}`, apple: {}, e2b: {},
  };
  save(target, result);
  if (purpose === 'batch') save(latest, result);
  const quarantined = quarantineAt(revision);

  const apple = (async () => {
    const { summary: data, ...metadata } = await appleRun(revision, id, dir, (evidence) => {
      result.apple = evidence;
      save(target, result);
      if (purpose === 'batch') save(latest, result);
    }, { rotation, tests_per_shard: '46' });
    result.apple = metadata;
    if (result.apple.capacity) {
      result.problems.push('Apple hosted runner capacity prevented complete verification');
      return;
    }
    Object.assign(result.areas, data.areas);
    result.failed_tests.push(...data.failed_tests);
    result.flaky_tests.push(...data.flaky_tests);
    result.problems.push(...data.problems);
    const evidence = evaluateApple(data, quarantined);
    result.apple.quarantined_failures = evidence.accepted;
    result.apple.blocking_failures = evidence.blocked;
    if (metadata.conclusion !== 'success'
      && (metadata.conclusion !== 'failure' || !data.failed_tests.length)) {
      result.problems.push(`Apple full suite: ${metadata.conclusion}`);
    }
  })();
  const e2b = (async () => {
    const file = join(dir, 'e2b.json');
    const e2bStarted = Date.now();
    const exit = await processResult('scripts/nightly-tests.sh', ['--revision', revision, '--no-notify'], {
      env: {
        ...process.env, SOCIALHUB_MAIN_CHECKOUT: mainCheckout, SOCIALHUB_CI_E2B_RESULT: file,
        ...(purpose !== 'batch' ? { SOCIALHUB_NIGHTLY_STATE: join(dir, 'logs'), SOCIALHUB_TEST_STATUS: join(dir, 'status.md') } : {}),
      },
    });
    const data = maybeRead(file);
    if (exit || data?.sha !== revision) throw new Error(`E2B did not produce evidence for ${revision} (exit ${exit})`);
    result.e2b = { logs: data.logs, infra: data.infra ?? [], seconds: Math.round((Date.now() - e2bStarted) / 1000) };
    for (const [suite, counts] of Object.entries(data.suites)) {
      result.areas[`e2b-${suite}`] = { ...counts, collected: counts.passed + counts.failed + counts.flaky + counts.skipped };
    }
    const evidence = evaluateE2B(data.checks ?? [], e2bJobs, quarantined);
    result.failed_tests.push(...evidence.failures);
    result.flaky_tests.push(...evidence.flaky);
    result.problems.push(...evidence.problems);
    result.e2b.quarantined_failures = evidence.accepted;
    result.e2b.blocking_failures = [...evidence.blocked, ...evidence.flaky.map((test) => ({ ...test, message: `flaky: ${test.message}` }))];
    for (const problem of data.infra ?? []) result.problems.push(`E2B infrastructure: ${problem}`);
  })();

  const settled = await Promise.allSettled([apple, e2b]);
  for (const [index, outcome] of settled.entries()) {
    if (outcome.status === 'rejected') result.problems.push(`${index === 0 ? 'Apple' : 'E2B'} evidence unavailable: ${outcome.reason.message.split('\n')[0]}`);
  }
  result.known_failed_tests = result.failed_tests.length;
  result.known_total_tests = Object.values(result.areas).reduce((sum, area) => sum + area.collected, 0);
  const blockingFailures = [...(result.apple.blocking_failures ?? []), ...(result.e2b.blocking_failures ?? [])];
  result.blocking = blockingFailures.length;
  result.status = result.apple.capacity ? 'waiting-for-runners'
    : result.problems.length || blockingFailures.length ? 'failed' : 'passed';
  result.finalization = 'final';
  result.seconds = Math.round((Date.now() - started) / 1000);
  save(target, result);
  if (purpose === 'batch') save(latest, result);
  log(`Tier 2 ${result.status} ${revision} ${result.seconds}s, rotation ${rotation}, ${blockingFailures.length} blocking, `
    + `${(result.apple.quarantined_failures?.length ?? 0) + (result.e2b.quarantined_failures?.length ?? 0)} quarantined (${result.apple.url ?? 'Apple run unavailable'})`);
  return result;
}

// ------------------------------------------------------------------ attribution

const key = ({ area, id }) => `${area}: ${id}`;
function candidates() {
  const dir = join(state, 'candidates');
  if (!existsSync(dir)) return [];
  return readdirSync(dir).filter((name) => /^[0-9a-f]{40}\.json$/.test(name))
    .map((file) => read(join(dir, file))).filter((record) => record.integrated && record.chat);
}
const appleDevice = { 'apple-iphone': 'iphone', 'apple-ipad': 'ipad', 'apple-macos': 'macos', 'apple-watch': 'watch' };
const e2bSuite = { 'e2b-playwright': 'playwright', 'e2b-motion': 'motion', 'e2b-web-core': 'web-core' };

/** Rerun only the given failures at a revision. Returns the keys that failed there, or null if inconclusive. */
async function probe(revision, failures, label) {
  const failing = new Set();
  const apple = failures.filter((failure) => appleDevice[failure.area]);
  const web = failures.filter((failure) => e2bSuite[failure.area]);
  if (failures.length !== apple.length + web.length) return null;
  const jobs = [];
  if (apple.length) {
    jobs.push((async () => {
      const id = `probe-${label}-${randomUUID().slice(0, 6)}`;
      const dir = join(runs, id);
      mkdirSync(dir, { mode: 0o700 });
      const only = [...new Set(apple.map((failure) => `${appleDevice[failure.area]}:${failure.id}`))].join(',');
      const outcome = await appleRun(revision, id, dir, () => {}, { only });
      if (!outcome?.summary || outcome.capacity) throw new Error('no Apple evidence');
      for (const failed of [...outcome.summary.failed_tests, ...outcome.summary.flaky_tests]) failing.add(key(failed));
    })());
  }
  for (const [area, suite] of Object.entries(e2bSuite)) {
    const tests = web.filter((failure) => failure.area === area);
    if (!tests.length) continue;
    const files = [...new Set(tests.map((test) => test.id.split(' › ')[0].replace(/^frontend\//, '')))];
    jobs.push((async () => {
      let ids = null;
      for (let n = 0; n < 3 && !ids; n++) {
        ids = failingIds(await processOutput('scripts/e2b.sh', ['--revision', revision, '--timeout', '3600', suite, ...files, '--retries=0']));
      }
      if (!ids) throw new Error('no E2B evidence');
      for (const test of tests) if (ids.includes(test.id)) failing.add(key(test));
    })());
  }
  const settled = await Promise.allSettled(jobs);
  if (settled.some((outcome) => outcome.status === 'rejected')) return null;
  return failing;
}

function batchesBefore(revision) {
  return readdirSync(runs).filter((name) => /^\d{4}-/.test(name)).sort().reverse()
    .map((name) => maybeRead(join(runs, name, 'result.json')))
    .filter((run) => run?.purpose === 'batch' && run.finalization === 'final' && run.sha !== revision
      && run.status !== 'waiting-for-runners' && ancestor(run.sha, revision));
}
const hasEvidence = (run, area) => (run.areas?.[area]?.collected ?? 0) > 0;
/** The latest earlier full run that ran this test: same rotation for rotating Apple UI classes. */
function earlierRunFor(failure, earlier, coreIds) {
  const rotating = /^apple-(?:iphone|ipad|macos|watch)$/.test(failure.area) && !coreIds.has(failure.id);
  return earlier.find((run) => hasEvidence(run, failure.area)
    && (!rotating || !run.rotation || run.rotation === earlier.current));
}

async function diagnose(result) {
  if (existsSync(request)) {
    log('A full run request is queued; attribution continues after the next batch');
    return;
  }
  const culprits = maybeRead(culpritsFile) ?? {};
  const blocking = [...(result.apple.blocking_failures ?? []), ...(result.e2b.blocking_failures ?? [])];
  const fresh = blocking.filter((failure) => !culprits[key(failure)] || culprits[key(failure)].resolved);
  // Still-red failures keep their culprit and red-since time; passing ones are resolved.
  const red = new Set(blocking.map(key));
  for (const [name, entry] of Object.entries(culprits)) {
    if (!red.has(name) && !entry.resolved) Object.assign(entry, { resolved: new Date().toISOString(), resolved_at: result.sha });
    else if (red.has(name)) entry.last_red = result.sha;
  }
  if (!fresh.length) {
    save(culpritsFile, culprits);
    return;
  }
  const earlier = batchesBefore(result.sha);
  earlier.current = result.rotation;
  let coreIds = new Set();
  try { coreIds = new Set(JSON.parse(git('show', `${result.sha}:tests/core-flows.json`)).apple.map((entry) => entry.id)); } catch { /* older revision */ }
  const stepsSince = (low) => candidates().filter((record) => ancestor(record.revision, result.sha) && !ancestor(record.revision, low))
    .sort((a, b) => (ancestor(a.revision, b.revision) ? -1 : 1));
  const attribute = (failure, record, how) => {
    culprits[key(failure)] = {
      area: failure.area, id: failure.id, message: failure.message, commit: record?.revision ?? null,
      base: record?.base ?? null, chat: record?.chat ?? null, owner: record?.chat ?? ownerOfTest(failure),
      since: new Date().toISOString(), found_at: result.sha, last_red: result.sha, how,
    };
  };
  // A test that failed already at its previous full run, or never ran in one (first rotation,
  // iPad, Mac and Watch before 22 Dec), goes to its area owner. The rest are attributed to the
  // first integrated candidate since that run where they fail.
  const ranges = new Map();
  for (const failure of fresh) {
    const before = earlierRunFor(failure, earlier, coreIds);
    const failedBefore = before && [...before.failed_tests, ...before.flaky_tests].some((test) => key(test) === key(failure));
    if (!before || failedBefore) {
      attribute(failure, null, before ? 'failed before this range' : 'first full-run result for this test');
      continue;
    }
    const steps = stepsSince(before.sha);
    if (steps.length === 1) {
      if (!ranges.has(`single-${steps[0].revision}`)) ranges.set(`single-${steps[0].revision}`, { steps, failures: [], single: true });
      ranges.get(`single-${steps[0].revision}`).failures.push(failure);
    }
    else if (!steps.length) attribute(failure, null, 'no integrated candidate in range');
    else {
      if (!ranges.has(before.sha)) ranges.set(before.sha, { steps, failures: [] });
      ranges.get(before.sha).failures.push(failure);
    }
  }
  // A single candidate in range is blamed only after one targeted rerun confirms the failure on it
  // and that the tests pass at its base: a flaky test (23 Dec: two of three real chat specs passed
  // on rerun, the third passed at the base and failed once on the CI-only change) goes to its owner.
  for (const [name, { steps, failures, single }] of ranges) {
    if (!single) continue;
    ranges.delete(name);
    const step = steps[0];
    const again = await probe(step.revision, failures, 'confirm');
    const atBase = again && step.base ? await probe(step.base, failures.filter((f) => again.has(key(f))), 'base') : null;
    for (const failure of failures) {
      if (!again) attribute(failure, null, 'probe inconclusive');
      else if (!again.has(key(failure))) attribute(failure, null, 'flaky: passed on a targeted rerun');
      else if (step.base && (!atBase || atBase.has(key(failure)))) attribute(failure, null, atBase ? 'fails at the base too' : 'probe inconclusive');
      else attribute(failure, step, 'only candidate in range, confirmed by rerun');
    }
  }
  // Binary search over the candidate tips with targeted reruns of only the failing tests.
  for (const { steps, failures } of ranges.values()) {
  const pending = new Map(failures.map((failure) => [key(failure), { failure, low: -1, high: steps.length - 1 }]));
  while ([...pending.values()].some((item) => item.high - item.low > 1) && !existsSync(request)) {
    const item = [...pending.values()].find((entry) => entry.high - entry.low > 1);
    const mid = Math.floor((item.high + item.low) / 2);
    const group = [...pending.values()].filter((entry) => entry.low < mid && mid < entry.high);
    const failing = await probe(steps[mid].revision, group.map((entry) => entry.failure), `${mid}`);
    if (!failing) {
      for (const entry of group) {
        attribute(entry.failure, null, 'probe inconclusive');
        pending.delete(key(entry.failure));
      }
      continue;
    }
    for (const entry of group) {
      if (failing.has(key(entry.failure))) entry.high = mid;
      else entry.low = mid;
    }
  }
  for (const entry of pending.values()) attribute(entry.failure, entry.high - entry.low <= 1 ? steps[entry.high] : null, 'targeted bisect');
  }
  save(culpritsFile, culprits);
  unreliable(readList()).forEach((line) => log(line)); // unreliable tests of releases: still run here, waiting for repair

  const byOwner = new Map();
  for (const failure of fresh) {
    const entry = culprits[key(failure)];
    if (!entry?.owner) continue;
    if (!byOwner.has(entry.owner)) byOwner.set(entry.owner, []);
    byOwner.get(entry.owner).push(entry);
  }
  for (const [owner, entries] of byOwner) {
    const commit = entries.find((entry) => entry.commit)?.commit;
    const notice = commit
      ? `Your change ${commit.slice(0, 12)} broke ${entries.length} test(s) on dev (found at ${result.sha.slice(0, 12)}). You own this red: fix it before other work and resubmit through Tier 1. If it stays red for 4 h and blocks other chats, the controller reverts your change on dev; your worktree keeps the work.`
      : `${entries.length} new failing test(s) in your area on dev ${result.sha.slice(0, 12)}; no single change could be named. Fix them first.`;
    const keyName = `socialhub-ci-failure-${result.sha}-${owner.slice(0, 8)}`;
    try {
      waiter('add', owner, keyName, ['--kind', 'background', '--on', 'SocialHub full run failure']);
      waiter('fire', owner, keyName, ['--message', `${notice} ${entries.slice(0, 5).map((entry) => `${entry.area}: ${entry.id}`).join('; ')}. Apple: ${result.apple.url ?? 'n/a'}. E2B logs: ${result.e2b.logs ?? 'n/a'}.`]);
    } catch (error) {
      log(`Could not wake ${owner}: ${error.message}`);
    }
  }
}

// ------------------------------------------------------------------ promotion

function releaseChats(from, tip, appleUrl) {
  for (const candidate of candidates()) {
    const { chat, revision } = candidate;
    if (candidate.released || !ancestor(revision, tip) || ancestor(revision, from)) continue;
    const keyName = `socialhub-release-${chat}-promotion-${revision}`;
    try {
      waiter('add', chat, keyName, ['--kind', 'background', '--on', 'SocialHub promotion']);
      waiter('fire', chat, keyName, ['--message', `SocialHub candidate ${revision} is included in promoted main ${tip}. ${appleUrl ?? ''}`]);
    } catch (error) {
      log(`Could not wake ${chat}: ${error.message}`);
    }
    save(join(state, 'candidates', `${revision}.json`), { ...candidate, released: new Date().toISOString() });
  }
}
function queueProduction(revision) {
  try {
    execFileSync('scripts/production-deploy.sh', ['request', revision], { stdio: 'inherit' });
  } catch (error) {
    log(`Production backend request failed for ${revision}: ${error.message}`);
  }
}

async function batch(force) {
  fetchBranches();
  const revision = sha('origin/dev');
  const previous = sha('origin/main');
  const last = maybeRead(latest);
  if (last?.status === 'passed' && ancestor(last.sha, previous)) {
    releaseChats(last.previous_sha, last.sha, last.apple.url);
    if (last.sha === previous) queueProduction(previous);
  }
  if (revision === previous && !force) { log('Dev and main match'); return; }
  if (!force && last?.sha === revision && (last.status === 'failed' || last.promoted)) return;
  if (!ancestor(previous, revision)) throw new Error('Main is not an ancestor of dev');
  if (checkStatus(revision, tier1) !== 'success') throw new Error(`Missing Tier 1 success for ${revision}`);
  status(revision, promotion, 'pending', 'Full dev batch running');
  const verified = maybeRead(latest);
  const result = !force && verified?.sha === revision && verified.status === 'passed'
    ? verified : await full(revision, previous, 'batch');
  if (result.status === 'waiting-for-runners') {
    status(revision, promotion, 'pending', 'Waiting to retry on hosted Apple runners', result.apple.url);
    return;
  }
  await diagnose(result);
  if (result.status !== 'passed') {
    status(revision, promotion, 'failure', `Full run failed: ${result.blocking ?? 0} blocking`, result.apple.url);
    return;
  }
  fetchBranches();
  if (!ancestor(revision, sha('origin/dev'))) throw new Error('The tested revision is no longer on dev');
  if (!ancestor(sha('origin/main'), revision)) throw new Error('Main already passed this batch');
  const quarantinedCount = (result.apple.quarantined_failures?.length ?? 0) + (result.e2b.quarantined_failures?.length ?? 0);
  status(revision, promotion, 'success',
    quarantinedCount ? `Full run passed; ${quarantinedCount} quarantined failures reported` : 'Full run passed', result.apple.url);
  // The host hook and GitHub rules both apply to the fast-forward.
  lockedGit(join(state, 'integration.lock'), 'push', 'origin', `${revision}:refs/heads/main`);
  fetchBranches();
  if (!ancestor(revision, sha('origin/main'))) throw new Error('Promotion was not visible on origin/main');
  save(latest, { ...result, promoted: new Date().toISOString() });
  log(`Promoted ${revision} to main`);
  releaseChats(previous, revision, result.apple.url);
  queueProduction(revision);
}

if (process.argv.includes('--revert-check')) {
  await revertCheck();
} else {
  const requested = existsSync(request);
  if (requested) renameSync(request, join(state, 'last-request'));
  await batch(requested || process.argv.includes('--force'));
  await revertCheck();
}
