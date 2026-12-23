import assert from 'node:assert/strict';
import test from 'node:test';
import { ownerOfTest, revertDecisions } from './revert.mjs';

const now = Date.parse('2026-12-22T20:00:00Z');
const failure = { area: 'apple-iphone', id: 'ChatsUITests/testX' };
const latest = { status: 'failed', finalization: 'final', apple: { blocking_failures: [failure] }, e2b: {} };
const culprit = (since, extra = {}) => ({
  'apple-iphone: ChatsUITests/testX': { ...failure, commit: 'c'.repeat(40), base: 'b'.repeat(40), chat: 'culprit', since, ...extra },
});
const waiting = [{ revision: 'd'.repeat(40), chat: 'other', integrated: true }];
const decide = (input) => revertDecisions({ latest, candidates: waiting, core: () => false, now, limitHours: 4, ...input });

test('reverts only after 4 hours of red that blocks another chat', () => {
  assert.equal(decide({ culprits: culprit('2026-12-22T15:00:00Z') }).length, 1);
  assert.equal(decide({ culprits: culprit('2026-12-22T17:00:00Z') }).length, 0);
});

test('does not revert when nobody else is blocked, unless a core flow is red', () => {
  const culprits = culprit('2026-12-22T10:00:00Z');
  assert.equal(decide({ culprits, candidates: [] }).length, 0);
  assert.equal(decide({ culprits, candidates: [{ ...waiting[0], chat: 'culprit' }] }).length, 0);
  assert.equal(decide({ culprits, candidates: [], core: () => true }).length, 1);
});

test('never reverts resolved, already reverted, unattributed or no longer red failures', () => {
  assert.equal(decide({ culprits: culprit('2026-12-22T10:00:00Z', { resolved: 'x' }) }).length, 0);
  assert.equal(decide({ culprits: culprit('2026-12-22T10:00:00Z', { reverted: 'x' }) }).length, 0);
  assert.equal(decide({ culprits: culprit('2026-12-22T10:00:00Z', { commit: null }) }).length, 0);
  assert.equal(decide({ culprits: culprit('2026-12-22T10:00:00Z'), latest: { ...latest, apple: { blocking_failures: [] } } }).length, 0);
  assert.equal(decide({ culprits: culprit('2026-12-22T10:00:00Z'), latest: { ...latest, status: 'passed' } }).length, 0);
});

test('unattributed failures go to the owner of the test area', () => {
  const areas = { default_owner: 'fallback', areas: [{ name: 'calls', words: ['call'], owner: 'calls-chat' }, { name: 'chats', words: ['chat'], owner: null }] };
  assert.equal(ownerOfTest({ id: 'CallsUITests/testA' }, areas), 'calls-chat');
  assert.equal(ownerOfTest({ id: 'frontend/tests/real/chat-files.spec.ts › x [chromium]' }, areas), 'fallback');
});

test('one attempt per culprit, and a cleared blame is never reverted (owner, 23 Dec)', () => {
  assert.equal(decide({ culprits: culprit('2026-12-22T10:00:00Z', { revert_failed: 'x' }) }).length, 0, 'no repeat after a failed revert');
  assert.equal(decide({ culprits: culprit('2026-12-22T10:00:00Z', { cleared: 'x' }) }).length, 0);
});

test('the revert controller never messages Marco', async () => {
  const { readFileSync } = await import('node:fs');
  assert.doesNotMatch(readFileSync(new URL('./revert.mjs', import.meta.url), 'utf8'), /notify-marco|discord-notify/);
});
