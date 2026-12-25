// GitHub macOS capacity handling for Apple runs (owner decision, 22 Dec 2026).
// GitHub sometimes never assigns a runner to a macOS job and cancels it after about 15-30 min
// ("The job was not acquired by Runner of type hosted even after multiple attempts"), even with
// free account slots. Such a job ran no test, so it is never a test result: it is detected within
// minutes and the run is dispatched again, alternating between the free arm64 and Intel pools.
// Watch always runs on arm64 (Rust ships no std for the x86_64 watch simulator).
import { execFileSync, spawnSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { gh, log } from './github.mjs';

const api = (path) => JSON.parse(execFileSync('gh', ['api', path], { encoding: 'utf8', timeout: 60_000 }));

export const labels = ['macos-26', 'macos-26-intel'];
export const accountSlots = 5;
// Giving up early only pays when the retry goes to another pool. With Intel off it goes back to the
// same one and loses its place (23-24 Dec: 23 of the 96 jobs that ran had waited over 8 min, while 74
// were cancelled at 8-12 min). GitHub drops a job itself after about 12-16 min; 20 catches the rest.
const stallMinutes = Number(process.env.SOCIALHUB_APPLE_STALL_MINUTES ?? (process.env.SOCIALHUB_APPLE_INTEL === '1' ? 8 : 20));
const notAcquired = /not acquired by Runner|could not find any runners|no runner/i;
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/** True for a job GitHub ended without ever running it on a runner. */
export function neverRan(job) {
  return job.status === 'completed' && job.conclusion === 'cancelled' && !job.runner_name
    && !(job.steps ?? []).some((step) => step.conclusion && step.conclusion !== 'skipped');
}

/**
 * Decide about one Apple run from its jobs.
 * - 'dropped': GitHub cancelled at least one macOS job unrun (annotation names it, or no runner and no step).
 * - 'stalled': a job has waited longer than the stall limit although the account has a free macOS slot.
 * - 'ok': anything else (running, queued behind our own jobs, finished).
 */
export function classify(jobs, { now = Date.now(), freeSlots = 0, annotations = () => [], stall = stallMinutes } = {}) {
  const macos = jobs.filter((job) => (job.labels ?? []).some((label) => /^macos/.test(label)));
  // A platform job that ran and failed is a real result even when GitHub dropped a sibling (24 Dec:
  // two failed platforms were reported as "no test result" and the same run was repeated).
  if (macos.some((job) => job.conclusion === 'failure' && job.runner_name && /^tier1 \(/.test(job.name ?? ''))) return 'ok';
  // While a platform still runs, a sibling's drop waits: retrying cancels the run, and with it the
  // work in progress (24 Dec: an iPhone build 8 min in was cancelled because the Mac job was dropped).
  if (macos.some((job) => job.status === 'in_progress' && job.runner_name && /^tier1 \(/.test(job.name ?? ''))) return 'ok';
  if (macos.some((job) => neverRan(job) && (annotations(job).some((text) => notAcquired.test(text)) || !job.runner_name))) {
    return 'dropped';
  }
  const waiting = macos.filter((job) => job.status === 'queued' && job.created_at
    && now - Date.parse(job.created_at) > stall * 60_000);
  // Never throw away work: once a test job of this run has a runner, a slow sibling only waits
  // (GitHub's own drop of it is still caught above when it ends).
  const working = macos.some((job) => job.runner_name && !/prepare/.test(job.name ?? '')
    && (job.status === 'in_progress' || job.conclusion === 'success' || job.conclusion === 'failure'));
  return waiting.length && freeSlots > 0 && !working ? 'stalled' : 'ok';
}

/** True while a macOS job of the run is on a runner: GitHub ends it at the job's own time limit. */
export function macJobWorking(jobs) {
  return jobs.some((job) => job.status === 'in_progress' && job.runner_name && (job.labels ?? []).some((label) => /^macos/.test(label)));
}

/** macOS jobs in progress across the account's public repositories that share the 5-slot limit. */
export function busyMacosJobs(repositories = (process.env.SOCIALHUB_MACOS_REPOS ?? 'glowingkitty/socialhub glowingkitty/OpenMates').split(/\s+/)) {
  let busy = 0;
  for (const repository of repositories) {
    const runs = api(`repos/${repository}/actions/runs?status=in_progress&per_page=50`).workflow_runs ?? [];
    for (const run of runs) {
      const jobs = api(`repos/${repository}/actions/runs/${run.id}/jobs?per_page=100`).jobs ?? [];
      busy += jobs.filter((job) => job.status === 'in_progress' && (job.labels ?? []).some((label) => /^macos/.test(label))).length;
    }
  }
  return busy;
}

const annotationsOf = (job) => {
  try { return gh(`check-runs/${job.id}/annotations`).map((item) => item.message); } catch { return []; }
};

/**
 * Watch an Apple run; returns {run} when it finished with a real result, or {retry: reason} after
 * cancelling it when GitHub dropped or stalled it. Checks every minute, capacity every third.
 */
export async function watchCapacity(id, title, minutes, cancel = (runId) => gh(`actions/runs/${runId}/cancel`, {})) {
  let deadline = Date.now() + minutes * 60_000;
  for (let check = 0; Date.now() < deadline; check++) {
    let run;
    try { run = gh(`actions/runs/${id}`); } catch (error) {
      log(`GitHub run ${id} is temporarily unavailable (${error.status ?? error.code})`);
      await sleep(20_000);
      continue;
    }
    const jobs = gh(`actions/runs/${id}/jobs?per_page=100`).jobs ?? [];
    // The limit covers waiting for a Mac. Working jobs have their own (timeout-minutes in apple.yml), so
    // they always get to finish (25 Dec: an iPhone job ended 30 s before the limit and its result was lost).
    if (macJobWorking(jobs) || run.status === 'completed') deadline = Math.max(deadline, Date.now() + 3 * 60_000);
    const queued = jobs.some((job) => job.status === 'queued');
    const freeSlots = queued && check % 3 === 0 ? accountSlots - busyMacosJobs() : 0;
    const verdict = classify(jobs, { freeSlots, annotations: annotationsOf });
    if (verdict !== 'ok') {
      if (run.status !== 'completed') cancel(id);
      return { retry: verdict === 'dropped' ? 'GitHub dropped a macOS job without running it' : `a macOS job waited over ${stallMinutes} min with ${freeSlots} free account slot(s)` };
    }
    if (run.status === 'completed') {
      // GitHub shows the bare workflow name until it expands run-name, so check identity at the end.
      if (run.display_title !== title || run.event !== 'workflow_dispatch') throw new Error(`Unexpected GitHub run ${id}: ${run.event} ${run.display_title}`);
      return { run };
    }
    await sleep(60_000);
  }
  cancel(id);
  throw new Error(`Timed out waiting for Apple run ${id}`);
}

// One queue for both projects (owner decision, 22 Dec 2026): Tier 1 asks the shared Apple queue
// for admission (fair per-project slots, urgent fixes first, never above the account limit)
// instead of dispatching on its own. Exit 75 means "wait"; the request keeps its place while it
// asks again within three minutes.
export const sharedQueue = process.env.SOCIALHUB_APPLE_QUEUE ?? '/home/superdev/projects/openmates-dev-mcp/apple_ci_queue.py';
export async function admit(payload, { onWait = () => {}, maxMinutes = 360, action = 'dispatch-exact' } = {}) {
  if (!existsSync(sharedQueue)) return null; // no shared queue on this host: dispatch directly
  const deadline = Date.now() + maxMinutes * 60_000;
  for (let n = 0; Date.now() < deadline; n++) {
    const result = spawnSync('python3', [sharedQueue, action, 'socialhub'], {
      input: JSON.stringify(payload), encoding: 'utf8', timeout: 120_000,
    });
    if (result.status === 0) {
      const id = JSON.parse(result.stdout.trim().split('\n').at(-1)).workflow_run_id;
      if (id) return id;
      throw new Error('The shared Apple queue admitted the run but GitHub returned no run id');
    }
    const output = (result.stderr || result.stdout || '').trim();
    // GitHub trouble (rate limit, 5xx, a timeout) is not a refusal: keep the place and ask again.
    const transient = result.status === null || /HTTP (403|429|5\d\d)|rate limit|timed out|temporarily/i.test(output);
    if (result.status !== 75 && !transient) throw new Error(`The shared Apple queue refused the run: ${output}`);
    if (transient) log(`The shared Apple queue could not reach GitHub (${output.split('\n').at(-1).slice(0, 120)}); asking again`);
    if (n % 10 === 0) onWait(n);
    await sleep(60_000);
  }
  throw new Error(`No shared Apple queue slot within ${maxMinutes} min`);
}
