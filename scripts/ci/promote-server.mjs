// Targeted promotion of a server-only revision to main (owner, 23 Dec 2026: dev to main uses the
// last result plus the tests of what changed since, not another full run).
//
//   node scripts/ci/promote-server.mjs REV
//
// Allowed only when nothing between main and REV reaches an app build (scripts/ci/apple-relevant.mjs;
// otherwise the full run promotes) and REV is an integrated dev revision with Tier 1 success. Then the
// server, migration and real-backend suites (E2B rust-test and web-core) must pass on exactly REV.
// Only then: socialhub/promotion success on REV, main fast-forwards to REV through the integration
// lock and the host hook, and the production backend request is queued, as after a full run.
import { execFileSync } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import {
  ancestor, checkStatus, fetchBranches, git, isSha, lockedGit, log, processResult, promotion, sha, state, status, tier1,
} from './github.mjs';
import { appleRelevant } from './apple-relevant.mjs';

const revision = process.argv[2];
if (!isSha(revision ?? '')) throw new Error('usage: promote-server.mjs FULL_SHA');
fetchBranches();
const main = sha('origin/main');
if (!ancestor(revision, sha('origin/dev'))) throw new Error('The revision is not on dev');
if (!ancestor(main, revision) || main === revision) throw new Error('Main is already at or past this revision');
if (checkStatus(revision, tier1) !== 'success') throw new Error(`Missing Tier 1 success for ${revision}`);
const changed = git('diff', '--name-only', main, revision).split('\n').filter(Boolean);
const crateToml = (name) => { try { return git('show', `${revision}:crates/${name}/Cargo.toml`); } catch { return null; } };
const lockAt = (commit) => { try { return git('show', `${commit}:Cargo.lock`); } catch { return ''; } };
const relevance = appleRelevant({ changed, crateToml, lock: { before: lockAt(main), after: lockAt(revision) } });
if (relevance.needed) throw new Error(`Not server-only (${relevance.reason}); the full run promotes this revision`);
const commits = git('log', '--format=%h %s', `${main}..${revision}`).trim();
log(`Server-only promotion of ${revision.slice(0, 12)} over main ${main.slice(0, 12)}:\n${commits}`);

const started = Date.now();
status(revision, promotion, 'pending', 'Server-only release: rust-test and web-core running');
// web-core alone takes over 70 min in one sandbox (24 Dec 2026), so three run it: Playwright's shards
// split the spec files, every test still runs exactly once and every part must pass.
const parts = 3;
const jobs = [
  // rust-test reached 57-67 min by 24 Dec 2026, so it gets 90 min; cargo takes no --retries.
  ['rust-test', '5400', 'rust-test'],
  ...Array.from({ length: parts }, (_, n) => [`web-core ${n + 1}/${parts}`, '3600', 'web-core', `--shard=${n + 1}/${parts}`, '--retries=0']),
];
const suites = jobs.map(([name]) => name);
const codes = await Promise.all(jobs.map(([, timeout, ...suite]) =>
  processResult('scripts/e2b.sh', ['--revision', revision, '--timeout', timeout, ...suite, '--skip-quarantined'])));
const record = {
  sha: revision, previous_sha: main, kind: 'server-only', started: new Date(started).toISOString(),
  suites: Object.fromEntries(suites.map((suite, index) => [suite, codes[index]])), seconds: Math.round((Date.now() - started) / 1000),
};
mkdirSync(join(state, 'promotions'), { recursive: true, mode: 0o700 });
const save = () => writeFileSync(join(state, 'promotions', `${revision}.json`), JSON.stringify(record, null, 2), { mode: 0o600 });
if (codes.some((code) => code !== 0)) {
  status(revision, promotion, 'failure', `Server-only release: ${suites.filter((_, i) => codes[i]).join(', ')} failed`);
  record.status = 'failed';
  save();
  log(`Server-only promotion stopped: ${JSON.stringify(record.suites)}`);
  process.exit(1);
}
fetchBranches();
if (sha('origin/main') !== main) throw new Error('Main moved during the run; start again');
status(revision, promotion, 'success', 'Server-only release: rust-test and web-core passed on this revision');
lockedGit(join(state, 'integration.lock'), 'push', 'origin', `${revision}:refs/heads/main`);
fetchBranches();
if (!ancestor(revision, sha('origin/main'))) throw new Error('Promotion was not visible on origin/main');
record.status = 'promoted';
record.promoted = new Date().toISOString();
save();
log(`Promoted ${revision} to main (server-only, ${record.seconds}s)`);
execFileSync('scripts/production-deploy.sh', ['request', revision], { stdio: 'inherit' });
