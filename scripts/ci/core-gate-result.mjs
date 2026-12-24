// Pure decisions of the core gate (core-gate.mjs), so they can be tested without GitHub or E2B.
import { createHash } from 'node:crypto';

// Everything the core flows build or run. Two revisions with the same content here give the same app and
// the same tests; scripts/ci only decides what runs, and docs reach no build.
export const inputPaths = ['apple', 'crates', 'frontend', 'Cargo.toml', 'Cargo.lock', 'rust-toolchain.toml', 'tests/core-flows.json', '.github/workflows/apple-daily.yml'];
export function identity(git, revision) {
  const trees = git('ls-tree', revision, '--', ...inputPaths);
  const scripts = git('ls-tree', '-r', revision, '--', 'scripts').split('\n').filter((line) => !line.includes('\tscripts/ci/')).join('\n');
  return createHash('sha256').update(`${trees}\n${scripts}`).digest('hex');
}

// A job GitHub cancelled before its first step never had a Mac: that says nothing about the app.
export const dropped = (jobs) => jobs.some((job) => job.conclusion === 'cancelled' && !(job.steps ?? []).length);

// passed and failed are answers. Anything else (no Mac, time-out, no E2B place) is no answer: it still
// blocks the release, but it is asked again later and never blamed on the revision.
export const webHalf = (code) => (code === 0 ? 'passed' : code === 1 ? 'failed' : 'no-result');
export function appleHalf(summary, wasDropped) {
  if (summary.failed_tests.length || summary.flaky_tests.length) return 'failed';
  if (!summary.problems.length) return 'passed';
  return wasDropped ? 'no-result' : 'failed';
}
export function overall({ apple, web }) {
  if (apple === 'failed' || web === 'failed') return 'failed';
  return apple === 'passed' && web === 'passed' ? 'passed' : 'no-result';
}
// The answered halves of earlier gates on the same content.
export function known(records, id) {
  const halves = {};
  for (const record of records) {
    if (record.identity !== id) continue;
    for (const half of ['apple', 'web']) if (['passed', 'failed'].includes(record.halves?.[half])) halves[half] ??= { result: record.halves[half], sha: record.sha, failed: (record.failed ?? []).filter((line) => line.startsWith('e2b-web-core') === (half === 'web')) };
  }
  return halves;
}
