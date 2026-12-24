// Core-flow gate for a TestFlight build from dev (owner decision, 22 Dec 2026): before the batch
// releases a dev revision, its core flows (tests/core-flows.json: login, chat message, photo post,
// calls, adding a contact) run on iPhone (GitHub macOS) and against the real backend (E2B).
// They can never be quarantined; any failure stops the release.
//
//   node scripts/ci/core-gate.mjs SHA     exit 0 passed, 1 a core flow failed, 3 no answer (no Mac, time-out)
// The result is kept in .local/ci/core-gate/SHA.json. An answer also counts for a later revision with
// the same app, tests and build scripts (core-gate-result.mjs), so a CI-only commit repeats nothing.
// No answer blocks the release too, and is asked again after an hour.
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { dispatch, gh, git, isSha, log, processResult, repo, state, watch } from './github.mjs';
import { admit } from './apple-capacity.mjs';
import { appleHalf, dropped, identity, known, overall, webHalf } from './core-gate-result.mjs';

const revision = process.argv[2];
if (!isSha(revision ?? '')) throw new Error('usage: core-gate.mjs SHA');
const dir = join(state, 'core-gate');
mkdirSync(dir, { recursive: true, mode: 0o700 });
const file = join(dir, `${revision}.json`);
const exits = { passed: 0, failed: 1, 'no-result': 3 };
if (existsSync(file)) {
  const done = JSON.parse(readFileSync(file, 'utf8'));
  const fresh = Date.now() - Date.parse(done.started) < 60 * 60_000;
  if (done.status !== 'no-result' || fresh) {
    log(`Core gate for ${revision.slice(0, 12)} already ${done.status}`);
    process.exit(exits[done.status] ?? 1);
  }
}
const records = readdirSync(dir).filter((name) => /^[0-9a-f]{40}\.json$/.test(name)).map((name) => JSON.parse(readFileSync(join(dir, name), 'utf8')));
const content = identity(git, revision);
const before = known(records, content);
const core = JSON.parse(git('show', `${revision}:tests/core-flows.json`));
const started = Date.now();
const result = { sha: revision, started: new Date(started).toISOString(), status: 'running', identity: content, halves: {}, failed: [], problems: [] };
for (const [half, { result: answer, sha, failed }] of Object.entries(before)) {
  result.halves[half] = answer;
  result.failed.push(...failed);
  log(`Core gate ${half}: ${answer} on ${sha.slice(0, 12)} with the same app and tests, not repeated`);
}

const askApple = async () => {
  const only = core.apple.map((entry) => `iphone:${entry.id}`).join(',');
  const date = `core-${new Date().toISOString().replaceAll(':', '')}`;
  const title = `Apple daily ${date} ${revision}`;
  // A TestFlight gate is urgent work, but it still takes its slots from the shared Apple queue.
  const id = await admit({ ref: 'dev', inputs: { source_commit: revision, date, only } }, { action: 'dispatch-nightly', maxMinutes: 90 })
    ?? await dispatch('apple-daily.yml', 'dev', { source_commit: revision, date, only }, title);
  result.apple = `https://github.com/${repo}/actions/runs/${id}`;
  await watch(id, title, 120);
  const out = join(dir, `apple-${revision.slice(0, 12)}-${id}`);
  execFileSync('gh', ['run', 'download', String(id), '-R', repo, '-n', 'apple-daily-summary', '-D', out], { timeout: 60_000 });
  const summary = JSON.parse(readFileSync(join(out, 'apple-daily-summary.json'), 'utf8'));
  if (summary.source_sha !== revision) throw new Error('Apple report covers another revision');
  return { summary, half: appleHalf(summary, dropped(gh(`actions/runs/${id}/jobs?per_page=100`).jobs)) };
};
const apple = (async () => {
  if (result.halves.apple) return;
  result.halves.apple = 'no-result';
  let answer = await askApple();
  if (answer.half === 'no-result') {
    log('GitHub gave the iPhone job no Mac; asking once more');
    answer = await askApple();
  }
  const { summary, half } = answer;
  result.halves.apple = half;
  result.failed.push(...summary.failed_tests.map((test) => `${test.area}: ${test.id}`));
  result.failed.push(...summary.flaky_tests.map((test) => `${test.area}: ${test.id} (flaky)`));
  if (summary.problems.length) result.problems.push(...summary.problems);
})();
const web = (async () => {
  if (result.halves.web) return;
  result.halves.web = 'no-result';
  const specs = [...new Set(core.web.map((entry) => entry.id.split(' › ')[0].replace(/^frontend\//, '')))];
  // A flow given as a spec file covers every test in it; otherwise the named test (title prefix).
  const escape = (text) => text.replace(/[.*+?^${}()|[\]\\/]/g, '\\$&');
  const titles = core.web.flatMap((entry) => {
    if (entry.id.includes(' › ')) return [escape(entry.id.split(' › ')[1])];
    const source = git('show', `${revision}:${entry.id}`);
    return Array.from(source.matchAll(/^\s*test\((['"`])(.+?)\1/gm), (match) => escape(match[2]));
  });
  const args = ['--revision', revision, '--timeout', '3600', 'web-core', ...specs, '--retries=0', `--grep=${titles.join('|')}`];
  const code = await processResult('scripts/e2b.sh', args);
  result.halves.web = webHalf(code);
  if (code === 1) result.failed.push(`e2b-web-core: core flow specs exited ${code} (${specs.join(', ')})`);
  else if (code) result.problems.push(`e2b-web-core gave no answer: exit ${code}`);
})();
const settled = await Promise.allSettled([apple, web]);
for (const outcome of settled) if (outcome.status === 'rejected') result.problems.push(outcome.reason.message.split('\n')[0]);
result.status = overall(result.halves);
result.seconds = Math.round((Date.now() - started) / 1000);
writeFileSync(file, JSON.stringify(result, null, 2), { mode: 0o600 });
log(`Core gate ${result.status} ${revision} ${result.seconds}s ${result.failed.slice(0, 5).join('; ')} ${result.problems.slice(0, 2).join('; ')}`);
process.exit(exits[result.status]);
