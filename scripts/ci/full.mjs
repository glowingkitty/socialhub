import { execFileSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, readdirSync, renameSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { evaluateE2B } from './web-gate.mjs';
import { appleBaselineMain, evaluateApple, makeAppleBaseline } from './apple-gate.mjs';
import {
  ancestor, checkStatus, dispatch, fetchBranches, git, lockedGit, log, mainCheckout, processResult,
  promotion, repo, sha, state, status, tier1, waiter, watch,
} from './github.mjs';

const runs = join(state, 'runs');
const latest = join(state, 'latest.json');
const request = join(state, 'request');
const appleBaselineFile = join(state, 'apple-baseline.json');
mkdirSync(runs, { recursive: true, mode: 0o700 });
const read = (file) => JSON.parse(readFileSync(file, 'utf8'));
const maybeRead = (file) => existsSync(file) ? read(file) : undefined;
function save(file, value) {
  const temp = `${file}.tmp`;
  writeFileSync(temp, JSON.stringify(value, null, 2), { mode: 0o600 });
  renameSync(temp, file);
}

const e2bJobs = ['frontend', 'playwright-1', 'playwright-2', 'playwright-3', 'playwright-4', 'motion', 'web-core', 'rust-test', 'rust-lint', 'cli', 'shell-lint'];
const appleWorkflowMinutes = 240;
async function appleRun(revision, id, dir, report) {
  const deadline = Date.now() + appleWorkflowMinutes * 60_000;
  for (let attempt = 1; attempt <= 2; attempt++) {
    const date = `${id}-${attempt}`;
    const title = `Apple daily ${date} ${revision}`;
    const runId = await dispatch('apple-daily.yml', 'dev', { source_commit: revision, date }, title);
    const evidence = { run_id: runId, url: `https://github.com/${repo}/actions/runs/${runId}` };
    report(evidence);
    const run = await watch(runId, title, Math.max(1, Math.ceil((deadline - Date.now()) / 60_000)));
    evidence.conclusion = run.conclusion;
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
  const result = {
    purpose, branch: 'dev', sha: revision, previous_sha: previous, started: new Date(started).toISOString(),
    status: 'running', finalization: 'open', areas: {}, failed_tests: [], flaky_tests: [], problems: [],
    commit_range: `${previous.slice(0, 9)}..${revision.slice(0, 9)}`, apple: {}, e2b: {},
  };
  save(target, result);
  if (purpose === 'batch') save(latest, result);

  const apple = (async () => {
    const { summary: data, ...metadata } = await appleRun(revision, id, dir, (evidence) => {
      result.apple = evidence;
      save(target, result);
      if (purpose === 'batch') save(latest, result);
    });
    result.apple = metadata;
    if (result.apple.capacity) {
      result.problems.push('Apple hosted runner capacity prevented complete verification');
      return;
    }
    Object.assign(result.areas, data.areas);
    result.failed_tests.push(...data.failed_tests);
    result.flaky_tests.push(...data.flaky_tests);
    result.problems.push(...data.problems);
    const evidence = evaluateApple(data, purpose === 'batch' ? maybeRead(appleBaselineFile) : undefined);
    result.apple.baseline_failures = evidence.accepted;
    result.apple.blocking_failures = evidence.blocked;
    if (metadata.conclusion !== 'success'
      && (metadata.conclusion !== 'failure' || !data.failed_tests.length)) {
      result.problems.push(`Apple full suite: ${metadata.conclusion}`);
    }
  })();
  const e2b = (async () => {
    const file = join(dir, 'e2b.json');
    const exit = await processResult('scripts/nightly-tests.sh', ['--revision', revision, '--no-notify'], {
      env: {
        ...process.env, SOCIALHUB_MAIN_CHECKOUT: mainCheckout, SOCIALHUB_CI_E2B_RESULT: file,
        ...(purpose !== 'batch' ? { SOCIALHUB_NIGHTLY_STATE: join(dir, 'logs'), SOCIALHUB_TEST_STATUS: join(dir, 'status.md') } : {}),
      },
    });
    const data = maybeRead(file);
    if (exit || data?.sha !== revision) throw new Error(`E2B did not produce evidence for ${revision} (exit ${exit})`);
    result.e2b = { logs: data.logs, infra: data.infra ?? [] };
    for (const [suite, counts] of Object.entries(data.suites)) {
      result.areas[`e2b-${suite}`] = { ...counts, collected: counts.passed + counts.failed + counts.flaky + counts.skipped };
    }
    const policy = purpose === 'batch' ? maybeRead('scripts/ci/web-baseline.json') : undefined;
    const evidence = evaluateE2B(data.checks ?? [], e2bJobs, policy);
    result.failed_tests.push(...evidence.failures);
    result.flaky_tests.push(...evidence.flaky);
    result.problems.push(...evidence.problems);
    result.e2b.baseline_failures = evidence.accepted;
    result.e2b.blocking_failures = evidence.blocked;
    for (const problem of data.infra ?? []) result.problems.push(`E2B infrastructure: ${problem}`);
  })();

  const settled = await Promise.allSettled([apple, e2b]);
  for (const [index, outcome] of settled.entries()) {
    if (outcome.status === 'rejected') result.problems.push(`${index === 0 ? 'Apple' : 'E2B'} evidence unavailable: ${outcome.reason.message.split('\n')[0]}`);
  }
  result.known_failed_tests = result.failed_tests.length;
  result.known_total_tests = Object.values(result.areas).reduce((sum, area) => sum + area.collected, 0);
  const blockingFailures = [...(result.apple.blocking_failures ?? []), ...(result.e2b.blocking_failures ?? [])];
  result.status = result.apple.capacity ? 'waiting-for-runners'
    : result.problems.length || blockingFailures.length || result.flaky_tests.length ? 'failed' : 'passed';
  result.finalization = 'final';
  result.seconds = Math.round((Date.now() - started) / 1000);
  save(target, result);
  if (purpose === 'batch') save(latest, result);
  log(`Tier 2 ${result.status} ${revision} ${result.seconds}s (${result.apple.url ?? 'Apple run unavailable'})`);
  return result;
}

const fingerprints = (result) => new Set([...result.failed_tests, ...result.flaky_tests].map(({ area, id }) => `${area}: ${id}`));
function hasComparableEvidence(result, area) {
  const counts = result.areas[area];
  if (!counts?.collected || counts.not_run) return false;
  if (area.startsWith('e2b-')) {
    const suite = area.slice('e2b-'.length);
    if (result.e2b.infra?.some((job) => job === suite || job.replace(/-\d+$/, '') === suite)) return false;
    return counts.result === 'passed' || counts.failed > 0;
  }
  const device = area.slice('apple-'.length);
  return !result.problems.some((problem) => problem.startsWith(`${area} `)
    || problem === `Missing Apple result: ${device}`
    || new RegExp(`^Missing Apple result: ${device}-(?:[0-9]+-of-[0-9]+|rerun)$`).test(problem));
}
function candidates() {
  const candidates = join(state, 'candidates');
  if (!existsSync(candidates)) return [];
  return readdirSync(candidates).filter((name) => /^[0-9a-f]{40}\.json$/.test(name))
    .map((file) => read(join(candidates, file))).filter((record) => record.integrated && record.chat);
}
function ownerOf(commit) {
  return candidates().find((record) => ancestor(commit, record.revision) && !ancestor(commit, record.base))?.chat;
}
function releaseChats(from, tip, appleUrl) {
  for (const candidate of candidates()) {
    const { chat, revision, testflight } = candidate;
    if (candidate.released || !ancestor(revision, tip) || ancestor(revision, from)) continue;
    if (testflight) {
      execFileSync('scripts/testflight-batch.sh', ['request', '--chat', chat, '--commit', revision], { stdio: 'inherit' });
    }
    const key = `socialhub-release-${chat}-promotion-${revision}`;
    waiter('add', chat, key, ['--kind', 'background', '--on', 'SocialHub promotion']);
    waiter('fire', chat, key, ['--message', `SocialHub candidate ${revision} is included in promoted main ${tip}. ${testflight ? 'TestFlight is queued from main.' : 'No TestFlight build was requested.'} ${appleUrl ?? ''}`]);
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
async function diagnose(previous, result) {
  if (existsSync(request)) {
    log('A full run request is queued; preserving this failure for diagnosis after the next batch');
    return;
  }
  const commits = git('rev-list', '--first-parent', '--reverse', `${previous}..${result.sha}`).split('\n').filter(Boolean);
  if (!commits.length) return;
  const targets = fingerprints(result);
  if (!targets.size) {
    log('No individual failing test was reported; inspect the Apple and E2B job results before attributing the batch');
    return;
  }

  const probes = new Map([[result.sha, result]]);
  const probe = async (revision) => {
    if (!probes.has(revision)) probes.set(revision, await full(revision, previous, 'bisect'));
    return probes.get(revision);
  };
  const lastGreen = checkStatus(previous, promotion) === 'success';
  const baselineResult = lastGreen ? null : await probe(previous);
  const baseline = baselineResult ? fingerprints(baselineResult) : new Set();
  const culprits = new Map();
  let inconclusive = 0;
  for (const fingerprint of targets) {
    if (existsSync(request)) break;
    if (baseline.has(fingerprint)) continue;
    const area = fingerprint.split(': ')[0];
    if (baselineResult && !hasComparableEvidence(baselineResult, area)) {
      inconclusive++;
      continue;
    }
    let low = -1;
    let high = commits.length - 1;
    let attributable = true;
    while (high - low > 1) {
      const mid = Math.floor((high + low) / 2);
      if (!probes.has(commits[mid]) && existsSync(request)) { attributable = false; break; }
      const candidate = await probe(commits[mid]);
      if (fingerprints(candidate).has(fingerprint)) high = mid;
      else if (hasComparableEvidence(candidate, area)) low = mid;
      else { attributable = false; break; }
    }
    if (!attributable) { inconclusive++; continue; }
    const commit = commits[high];
    if (!culprits.has(commit)) culprits.set(commit, []);
    culprits.get(commit).push(fingerprint);
  }
  if (existsSync(request)) log('Paused diagnosis because a full run request is queued');
  if (inconclusive) log(`Could not attribute ${inconclusive} failure(s) because the corresponding probe results were incomplete`);
  for (const [commit, failures] of culprits) {
    const chat = ownerOf(commit);
    log(`First failing revision ${commit} for ${failures.length} failure(s)`);
    if (!chat) continue;
    const key = `socialhub-ci-failure-${result.sha}-${commit}`;
    waiter('add', chat, key, ['--kind', 'background', '--on', 'SocialHub Tier 2 failure']);
    waiter('fire', chat, key, ['--message', `SocialHub Tier 2 blocked promotion at ${result.sha}. First failing commit: ${commit}. ${failures.slice(0, 4).join('; ')}. Apple: ${result.apple.url ?? 'unavailable'}. E2B logs: ${result.e2b.logs ?? 'unavailable'}. Submit a fix through Tier 1 on dev and request a full run.`]);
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
  if (result.status !== 'passed') {
    status(revision, promotion, 'failure', 'Full dev batch failed', result.apple.url);
    await diagnose(previous, result);
    return;
  }
  fetchBranches();
  if (!ancestor(revision, sha('origin/dev'))) throw new Error('The tested revision is no longer on dev');
  if (!ancestor(sha('origin/main'), revision)) throw new Error('Main already passed this batch');
  const baselineCount = (result.apple.baseline_failures?.length ?? 0) + (result.e2b.baseline_failures?.length ?? 0);
  const description = baselineCount
    ? `Full checks complete; ${baselineCount} tracked baseline test failures`
    : 'Exact dev revision passed full Apple and E2B';
  status(revision, promotion, 'success', description, result.apple.url);
  // The host hook and GitHub rules both apply to the fast-forward.
  lockedGit(join(state, 'integration.lock'), 'push', 'origin', `${revision}:refs/heads/main`);
  fetchBranches();
  if (!ancestor(revision, sha('origin/main'))) throw new Error('Promotion was not visible on origin/main');
  save(latest, { ...result, promoted: new Date().toISOString() });
  log(`Promoted ${revision} to main`);
  releaseChats(previous, revision, result.apple.url);
  queueProduction(revision);
}

const requested = existsSync(request);
const claimedRequest = join(state, 'last-request');
if (requested) renameSync(request, claimedRequest);
const baselineRequested = requested && readFileSync(claimedRequest, 'utf8').trim() === 'apple-baseline';
if (baselineRequested || process.argv.includes('--apple-baseline')) {
  const id = `baseline-${Date.now()}`;
  const dir = join(runs, id);
  mkdirSync(dir, { mode: 0o700 });
  const { summary, run_id, capacity } = await appleRun(appleBaselineMain, id, dir,
    ({ url }) => log(`Historical Apple UI baseline ${url}`));
  if (capacity) throw new Error('Historical Apple baseline is waiting for hosted runners');
  save(appleBaselineFile, makeAppleBaseline(summary, run_id));
  log(`Saved the historical Apple baseline from run ${run_id}`);
} else {
  await batch(requested || process.argv.includes('--force'));
}
