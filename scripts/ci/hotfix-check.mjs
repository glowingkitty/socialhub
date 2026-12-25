// Tier 1 for a server fix built on main instead of dev, while dev holds app changes that a server-only
// release cannot take (24 Dec 2026). It skips nothing: it runs what Tier 1 runs for a change inside the
// server crate, on the exact revision, and gives that revision the Tier 1 status promote-server.mjs asks for.
//
//   1. Commit the fix on origin/main. 2. Merge it into dev and land that merge with scripts/ci-submit.sh.
//   3. From a clean checkout of origin/dev: node scripts/ci/hotfix-check.mjs FULL_SHA
//   4. promote-server.mjs FULL_SHA --check, then --release (its owner), as for every server release.
import { pathToFileURL } from 'node:url';
import { ancestor, fetchBranches, git, isSha, log, processResult, sha, status, tier1 } from './github.mjs';
import { appleRelevant } from './apple-relevant.mjs';

/** Files a fix may not touch: everything outside the server crate's code and tests. The real-backend web tests
 * may come along when they are exactly dev's version (`sameAsDev`): main still has outdated ones, and with the
 * repaired tests inside the release they have to pass on it instead of being excused (25 Dec 2026). */
export const outside = (changed, sameAsDev = () => false) => changed.filter((file) => !/^crates\/socialhub-server\/(?:src|tests)\/.+\.rs$/.test(file)
  && !(/^frontend\/tests\/real\/[\w-]+(?:\.spec)?\.ts$/.test(file) && sameAsDev(file)));

async function run(revision) {
  if (!isSha(revision ?? '')) throw new Error('usage: hotfix-check.mjs FULL_SHA');
  fetchBranches();
  const main = sha('origin/main');
  const dev = sha('origin/dev');
  if (!ancestor(dev, 'HEAD') || git('status', '--porcelain', '--untracked-files=no')) throw new Error('Run this from a clean checkout of origin/dev');
  if (main === revision || !ancestor(main, revision)) throw new Error('The fix must sit directly on origin/main');
  if (!ancestor(revision, dev)) throw new Error('Land the merge of this fix on dev first (scripts/ci-submit.sh)');
  const changed = git('diff', '--name-only', main, revision).split('\n').filter(Boolean);
  const blob = (commit, file) => { try { return git('rev-parse', `${commit}:${file}`); } catch { return null; } };
  const extra = outside(changed, (file) => blob(revision, file) !== null && blob(revision, file) === blob(dev, file));
  if (!changed.length || extra.length) throw new Error(`Only code and tests of the server crate and dev's own real-backend web tests are allowed: ${extra.join(', ') || 'nothing changed'}`);
  const relevance = appleRelevant({ changed, crateToml: (name) => git('show', `${revision}:crates/${name}/Cargo.toml`), lock: { before: '', after: '' } });
  if (relevance.needed) throw new Error(`Not server-only: ${relevance.reason}`);
  log(`Hotfix check of ${revision.slice(0, 12)} over main ${main.slice(0, 12)}: ${changed.join(', ')}`);
  status(revision, tier1, 'pending', 'Server fix on main: checks in progress');
  const codes = await Promise.all([
    processResult('scripts/e2b.sh', ['--revision', revision, '--timeout', '1200', 'tier1-web']),
    processResult('scripts/e2b.sh', ['--revision', revision, '--timeout', '1200', 'rust-lint']),
  ]);
  const green = codes.every((code) => code === 0);
  status(revision, tier1, green ? 'success' : 'failure', `Server fix on main: tier1-web ${codes[0]}, rust-lint ${codes[1]}`);
  log(`Hotfix check ${green ? 'success' : 'failure'} ${revision} (tier1-web ${codes[0]}, rust-lint ${codes[1]})`);
  process.exitCode = green ? 0 : 1;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await run(process.argv[2]);
