#!/usr/bin/env node
// Correct a wrong blame (owner, 23 Dec 2026): `node scripts/ci/culprit.mjs clear <commit> --reason "…"`
// moves every open failure blamed on <commit> to its area owner (docs/areas.json). The entry keeps
// its history (cleared time, reason, previous commit and chat), the change is never reverted for
// it and its chat is no longer held back. Use it only with evidence, such as a targeted rerun that
// passes before and after the change; the reason is recorded and printed.
import { existsSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { log, state } from './github.mjs';
import { ownerOfTest } from './revert.mjs';

const [action, commit, flag, reason] = process.argv.slice(2);
if (action !== 'clear' || !/^[0-9a-f]{7,40}$/.test(commit ?? '') || flag !== '--reason' || !reason || reason.length < 20) {
  throw new Error('Usage: node scripts/ci/culprit.mjs clear <commit> --reason "<evidence, at least 20 characters>"');
}
const file = join(state, 'culprits.json');
if (!existsSync(file)) throw new Error('No culprits recorded');
const culprits = JSON.parse(readFileSync(file, 'utf8'));
let count = 0;
for (const entry of Object.values(culprits)) {
  if (!entry.commit?.startsWith(commit) || entry.resolved || entry.cleared) continue;
  Object.assign(entry, {
    cleared: new Date().toISOString(), cleared_reason: reason,
    previous: { commit: entry.commit, chat: entry.chat, how: entry.how },
    commit: null, base: null, chat: null, owner: ownerOfTest(entry), how: 'cleared: wrong blame',
  });
  count += 1;
}
if (!count) throw new Error(`No open failure is blamed on ${commit}`);
writeFileSync(`${file}.tmp`, JSON.stringify(culprits, null, 2), { mode: 0o600 });
renameSync(`${file}.tmp`, file);
log(`Cleared ${count} failure(s) blamed on ${commit}, now with their area owners: ${reason}`);
