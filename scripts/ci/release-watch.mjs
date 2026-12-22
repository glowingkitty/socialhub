#!/usr/bin/env node
// Daily release watch (owner order, 22 Dec 2026): flags finished work that has waited more than
// 12 hours for integration into dev or promotion to main, and nudges the chat that owns it.
//
//   node scripts/ci/release-watch.mjs [--dry-run] [--hours 12]
//
// Reads the Tier 1 receipts in .local/ci/candidates. Per chat, the newest receipt decides:
//   integrated, not on main, older than the limit   -> "promotion" (reported; promotion is the CI owner's job)
//   green but not integrated (dev moved)             -> "rebase": nudge the chat
//   failure, error or a pending run past the limit   -> "fix": nudge the chat
// It also lists worktrees whose commits are ahead of dev with no receipt for their HEAD.
// Writes .local/ci/release-watch.json for the stand-up data. A nudge is a timer waiter that wakes
// (or reopens) the chat once per chat, revision and day.
import { execFileSync } from 'node:child_process';
import { readdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { ancestor, fetchBranches, git, home, mainCheckout, sha, state } from './github.mjs';

const args = process.argv.slice(2);
const dryRun = args.includes('--dry-run');
const hours = Number(args[args.indexOf('--hours') + 1]) || 12;
const now = Date.now();
const limit = hours * 3_600_000;
const age = (time) => Math.round((now - time) / 3_600_000);

fetchBranches();
const main = sha('origin/main');
const dev = sha('origin/dev');
const dir = join(state, 'candidates');
const receipts = readdirSync(dir).filter((name) => /^[0-9a-f]{40}\.json$/.test(name)).flatMap((name) => {
  try { return [JSON.parse(readFileSync(join(dir, name), 'utf8'))]; } catch { return []; }
}).filter((record) => record.chat && record.revision && record.started);

const newest = new Map();
for (const record of receipts) {
  if (record.state === 'superseded') continue;
  const previous = newest.get(record.chat);
  if (!previous || record.started > previous.started) newest.set(record.chat, record);
}

const known = (revision) => { try { sha(revision); return true; } catch { return false; } };
const items = [];
for (const record of newest.values()) {
  if (now - record.started < limit || !known(record.revision)) continue;
  const onMain = ancestor(record.revision, main);
  const onDev = ancestor(record.revision, dev);
  if (onMain) continue;
  const base = { chat: record.chat, revision: record.revision, state: record.state, hours: age(record.started) };
  if (onDev) items.push({ ...base, kind: 'promotion' });
  else if (record.state === 'success') items.push({ ...base, kind: 'rebase' });
  else items.push({ ...base, kind: 'fix' });
}

const covered = new Set(receipts.map((record) => record.revision));
const worktrees = [];
for (const block of git('-C', mainCheckout, 'worktree', 'list', '--porcelain').split('\n\n')) {
  const path = block.match(/^worktree (.+)$/m)?.[1];
  const head = block.match(/^HEAD ([0-9a-f]{40})$/m)?.[1];
  if (!path || !head || covered.has(head) || path.includes('/.local/ci/') || path.includes('/socialhub-staging/')) continue;
  let ahead = 0;
  try { ahead = Number(git('rev-list', '--count', `${dev}..${head}`)); } catch { continue; }
  const committed = Number(git('log', '-1', '--format=%ct', head)) * 1000;
  if (ahead > 0 && ahead < 300 && now - committed >= limit) worktrees.push({ path, head, ahead, hours: age(committed) });
}

const nudge = (item) => {
  const message = item.kind === 'rebase'
    ? `Release watch: your Tier 1 candidate ${item.revision.slice(0, 9)} passed ${item.hours} h ago but dev moved, so it is not integrated. Rebase onto origin/dev and resubmit with scripts/ci-submit.sh.`
    : `Release watch: your Tier 1 candidate ${item.revision.slice(0, 9)} ended "${item.state}" ${item.hours} h ago and is not on dev. Fix it (failures that also fail on main no longer block), rebase onto origin/dev and resubmit with scripts/ci-submit.sh, or say why it is parked.`;
  const key = `socialhub-release-watch-${item.chat}-${item.revision.slice(0, 12)}-${new Date(now).toISOString().slice(0, 10)}`;
  if (dryRun) return { key, message, sent: false };
  try {
    execFileSync('python3', [join(home, 'projects/OpenMates/scripts/claude_chat_waiters.py'), 'add', '--chat', item.chat,
      '--kind', 'timer', '--at', new Date(now + 60_000).toISOString(), '--key', key, '--message', message],
    { stdio: 'ignore', timeout: 20_000 });
    return { key, message, sent: true };
  } catch (error) {
    return { key, message, sent: false, error: error.message.split('\n')[0] };
  }
};
for (const item of items) if (item.kind !== 'promotion') item.nudge = nudge(item);

const report = { checked: new Date(now).toISOString(), hours, main, dev, items, worktrees };
const file = join(state, 'release-watch.json');
writeFileSync(`${file}.tmp`, JSON.stringify(report, null, 2), { mode: 0o600 });
renameSync(`${file}.tmp`, file);
const promotion = items.filter((item) => item.kind === 'promotion');
console.log(`Release watch: ${promotion.length} integrated chats waiting for promotion, `
  + `${items.length - promotion.length} chats ${dryRun ? 'to nudge' : 'nudged'}, ${worktrees.length} worktrees without a submission (over ${hours} h)`);
for (const item of items) console.log(`  ${item.kind} ${item.chat.slice(0, 8)} ${item.revision.slice(0, 9)} ${item.state} ${item.hours} h${item.nudge ? (item.nudge.sent ? ' nudged' : ' not nudged') : ''}`);
for (const tree of worktrees) console.log(`  unsubmitted ${tree.path} ${tree.head.slice(0, 9)} +${tree.ahead} ${tree.hours} h`);
