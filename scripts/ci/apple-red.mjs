// Tier 1 Apple verdicts per platform (owner, 23 Dec 2026: a test already red on dev never blocks a
// change that did not cause it). Pure helpers; submit.mjs runs the base check.
import { neverRan } from './apple-capacity.mjs';
import { appleRelevant } from './apple-relevant.mjs';

export const platforms = ['ios', 'mac', 'watch'];
export const device = { ios: 'iphone', mac: 'macos', watch: 'watch' };
const testStep = 'Run affected tests';
const kitStep = 'Run affected Swift kit tests on the Mac lane';

/** What each platform job of a run proved: passed, failed (it ran and failed), or missing (dropped, cancelled, unfinished). */
export function outcomes(jobs, wanted = platforms) {
  return Object.fromEntries(wanted.map((platform) => {
    const job = jobs.find((item) => item.name === `tier1 (${platform})`);
    const state = job?.status !== 'completed' || neverRan(job) ? 'missing'
      : job.conclusion === 'success' ? 'passed' : job.conclusion === 'failure' ? 'failed' : 'missing';
    return [platform, { state, job }];
  }));
}

/** Failing UI tests named in a Tier 1 job log ("Failed XCTest: Class/testName"). */
export function failingAppleTests(text) {
  return [...new Set([...text.matchAll(/Failed XCTest: ([\w.]+\/\w+)/g)].map((match) => match[1]))];
}

/**
 * Whether a failed job may be judged by its named tests alone: only the UI test step failed, and
 * every later check still ran. A compile, kit or smoke failure names no UI test and always blocks.
 */
export function onlyTestsFailed(platform, job) {
  const steps = job.steps ?? [];
  const failed = steps.filter((step) => step.conclusion === 'failure').map((step) => step.name);
  if (failed.length !== 1 || failed[0] !== testStep) return false;
  return platform !== 'mac' || steps.some((step) => step.name === kitStep && step.conclusion === 'success');
}

/**
 * Whether a base run says anything about these failures: every platform concerned really ran there.
 * A dropped Mac job leaves an empty report, which is no proof that a test passes on dev (24 Dec).
 */
export function baseRan(failures, summary) {
  return failures.every(({ platform }) => {
    const area = summary.areas?.[`apple-${device[platform]}`];
    return area && area.not_run === 0 && area.passed + area.failed + (area.flaky ?? 0) > 0;
  });
}

/**
 * What finished comparison jobs of exactly this base already say about these failures (Marco, 26 Dec 2026: of a broken machine
 * only its own part is repeated; a dropped iPhone job had thrown away ten finished Mac answers). `runs`: [{ id, title, jobs,
 * summary, results: { platform: result.json } }]. An answer needs the job of that platform to have ended by itself, and the test
 * to have run in it. 'red' only if it failed in every such job; passed or unsteady in one of them is 'green', which blocks.
 * No answer: null.
 */
export function baseAnswers(failures, runs, base) {
  return failures.map(({ platform, id }) => {
    const seen = runs.flatMap((run) => {
      if (!new RegExp(`^Apple daily base-[0-9a-f]{8} ${base}$`).test(run.title) || run.summary?.source_sha !== base) return [];
      const job = run.jobs.find(({ name }) => name === `${device[platform]}-rerun`);
      if (job?.status !== 'completed' || !['success', 'failure'].includes(job.conclusion)) return [];
      const result = run.results[platform];
      const test = id && result?.device === device[platform] && result.build === 'ok' && result.tests.find((entry) => entry.id === id);
      if (!test || !['passed', 'failed', 'flaky'].includes(test.status)) return [];
      const red = test.status === 'failed' && !notRedOnBase([{ platform, id }], run.summary).length;
      return [{ run: run.id, red }];
    });
    if (!seen.length) return { platform, id, answer: null };
    const green = seen.find(({ red }) => !red);
    return { platform, id, answer: green ? 'green' : 'red', run: (green ?? seen[0]).run };
  });
}

/** The failures the base does not have. A test that is only flaky on the base stays blocking. */
export function notRedOnBase(failures, summary) {
  const red = new Set(summary.failed_tests.map((entry) => `${entry.area}: ${entry.id}`));
  return failures.filter(({ platform, id }) => !red.has(`apple-${device[platform]}: ${id}`));
}

// Files that build nothing but decide which tests an Apple job runs or skips.
const steering = /^(tests\/quarantine\.json|scripts\/ci\/quarantine\.mjs)$/;

/**
 * Whether Apple results of an earlier version of a candidate hold for this one: nothing between the
 * two trees reaches an app build or changes what an Apple job runs, and both select the same tests.
 * `changed` compares the two trees directly. No exception for added strings here: they are built in.
 */
export function sameAppleInputs({ changed, before, after, ...context }) {
  if (JSON.stringify(before) !== JSON.stringify(after)) return false;
  return !changed.some((file) => steering.test(file)) && !appleRelevant({ changed, ...context }).needed;
}
