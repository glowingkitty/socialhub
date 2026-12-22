// Culprit auto-revert (owner decision, 22 Dec 2026). A change is reverted on dev only when all hold:
//   1. its failures were attributed to it and are still red at the newest full run,
//   2. they have been red for at least 4 hours,
//   3. they block other chats: another chat's integrated work waits for promotion, or a core flow
//      (which gates the TestFlight batch from dev) is among the failures,
//   4. Marco got one Discord line first.
// The revert goes through Tier 1 like any change. The culprit chat keeps its work in its worktree
// and is woken to fix and resubmit.
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync, renameSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { ancestor, fetchBranches, git, log, mainCheckout, sha, state, waiter } from './github.mjs';

const hours = Number(process.env.SOCIALHUB_REVERT_HOURS ?? 4);
const culpritsFile = join(state, 'culprits.json');
const read = (file) => JSON.parse(readFileSync(file, 'utf8'));
const maybeRead = (file) => (existsSync(file) ? read(file) : undefined);
function save(file, value) {
  writeFileSync(`${file}.tmp`, JSON.stringify(value, null, 2), { mode: 0o600 });
  renameSync(`${file}.tmp`, file);
}

/** The owner chat of a test's area (docs/areas.json), for failures no single change explains. */
export function ownerOfTest(failure, areas = maybeRead('docs/areas.json')) {
  if (!areas) return null;
  const name = (failure.id.includes(' › ') ? failure.id.split(' › ')[0].split('/').pop() : failure.id.split('/')[0]).toLowerCase();
  const area = areas.areas.find((entry) => entry.words.some((word) => name.includes(word)));
  return area?.owner ?? areas.default_owner ?? null;
}

/** Pure decision, unit-tested: which culprit commits to revert now. */
export function revertDecisions({ culprits, latest, candidates, core, now = Date.now(), limitHours = hours }) {
  if (latest?.status !== 'failed' || latest.finalization !== 'final') return [];
  const blocking = new Set([...(latest.apple?.blocking_failures ?? []), ...(latest.e2b?.blocking_failures ?? [])]
    .map(({ area, id }) => `${area}: ${id}`));
  const byCommit = new Map();
  for (const [name, entry] of Object.entries(culprits)) {
    if (!entry.commit || !entry.chat || entry.resolved || entry.reverted || !blocking.has(name)) continue;
    if (now - Date.parse(entry.since) < limitHours * 3600_000) continue;
    if (!byCommit.has(entry.commit)) byCommit.set(entry.commit, []);
    byCommit.get(entry.commit).push(entry);
  }
  const decisions = [];
  for (const [commit, entries] of byCommit) {
    const chat = entries[0].chat;
    const waiting = candidates.filter((record) => record.integrated && !record.released && record.chat !== chat);
    const coreFailure = entries.some((entry) => core(entry));
    if (!waiting.length && !coreFailure) continue;
    decisions.push({ commit, base: entries[0].base, chat, entries, waitingChats: new Set(waiting.map((r) => r.chat)).size, coreFailure });
  }
  return decisions;
}

function candidates() {
  const dir = join(state, 'candidates');
  if (!existsSync(dir)) return [];
  return readdirSync(dir).filter((name) => /^[0-9a-f]{40}\.json$/.test(name)).map((name) => read(join(dir, name)));
}

function isCoreFailure(entry) {
  const core = maybeRead('tests/core-flows.json');
  if (!core) return false;
  const list = entry.area.startsWith('apple-') ? core.apple : core.web;
  return list.some((flow) => entry.id.startsWith(flow.id));
}

export async function revertCheck() {
  const culprits = maybeRead(culpritsFile);
  if (!culprits) return;
  fetchBranches();
  const latest = maybeRead(join(state, 'latest.json'));
  const decisions = revertDecisions({ culprits, latest, candidates: candidates().filter((r) => {
    try { return ancestor(r.revision, sha('origin/dev')); } catch { return false; }
  }), core: isCoreFailure });
  for (const decision of decisions) {
    const short = decision.commit.slice(0, 12);
    const reason = decision.coreFailure ? 'a core flow is red' : `${decision.waitingChats} other chat(s) are waiting`;
    // One Discord line to Marco before anything changes on dev.
    try {
      execFileSync('/home/superdev/bin/notify-marco', ['progress', '--text',
        `SocialHub: reverting ${short} on dev; red for ${hours} h and ${reason}. The chat keeps its work and is asked to resend.`], { stdio: 'inherit', timeout: 120_000 });
    } catch (error) {
      log(`Discord line for the revert of ${short} failed (${error.message}); not reverting without it`);
      continue;
    }
    const dir = join(mainCheckout, '.local/ci/revert');
    let revertSha = null;
    try {
      if (!existsSync(join(dir, '.git'))) {
        mkdirSync(join(mainCheckout, '.local/ci'), { recursive: true });
        git('-C', mainCheckout, 'worktree', 'add', '--quiet', '--detach', dir, 'origin/dev');
      }
      const at = (...args) => execFileSync('git', ['-C', dir, ...args], { encoding: 'utf8' }).trim();
      at('checkout', '--quiet', '--force', '--detach', 'origin/dev');
      at('clean', '-fdq');
      at('revert', '--no-commit', `${decision.base}..${decision.commit}`);
      at('commit', '--quiet', '--no-verify', '-m', `Revert ${short}: red on dev for ${hours} h and ${reason}\n\n`
        + `Failing: ${decision.entries.slice(0, 6).map((entry) => `${entry.area}: ${entry.id}`).join('; ')}\n`
        + `The original chat keeps its work and resubmits a fixed version.`);
      revertSha = at('rev-parse', 'HEAD');
      execFileSync('scripts/ci-submit.sh', [], { cwd: dir, stdio: 'inherit', env: { ...process.env, OPENMATES_CHAT_ID: '', CLAUDE_CODE_SESSION_ID: '' } });
    } catch (error) {
      log(`Revert of ${short} did not land: ${error.message.split('\n')[0]}`);
      try { execFileSync('git', ['-C', dir, 'revert', '--abort'], { stdio: 'ignore' }); } catch { /* nothing to abort */ }
    }
    const landed = revertSha && (() => { fetchBranches(); return ancestor(revertSha, sha('origin/dev')); })();
    for (const entry of decision.entries) Object.assign(entry, landed ? { reverted: new Date().toISOString(), revert: revertSha } : { revert_failed: new Date().toISOString() });
    save(culpritsFile, culprits);
    const message = landed
      ? `Your change ${short} was reverted on dev by ${revertSha.slice(0, 12)}: it stayed red for ${hours} h and ${reason}. Your work is still in your worktree. Rebase onto origin/dev, re-apply it (git revert ${revertSha.slice(0, 12)}) together with the fix, and resubmit through Tier 1.`
      : `Your change ${short} has been red on dev for ${hours} h and ${reason}. An automatic revert was not possible; fix it now or revert it yourself through Tier 1.`;
    try {
      const keyName = `socialhub-ci-revert-${decision.commit}`;
      waiter('add', decision.chat, keyName, ['--kind', 'background', '--on', 'SocialHub revert']);
      waiter('fire', decision.chat, keyName, ['--message', `${message} Failing: ${decision.entries.slice(0, 4).map((entry) => entry.id).join('; ')}`]);
    } catch (error) {
      log(`Could not wake ${decision.chat}: ${error.message}`);
    }
  }
}
