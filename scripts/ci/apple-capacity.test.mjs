import assert from 'node:assert/strict';
import test from 'node:test';
import { classify, neverRan } from './apple-capacity.mjs';

const now = Date.parse('2026-12-22T19:00:00Z');
const job = (overrides) => ({ id: 1, labels: ['macos-26'], status: 'queued', created_at: '2026-12-22T18:58:00Z', steps: [], ...overrides });
const dropped = job({ status: 'completed', conclusion: 'cancelled', runner_name: null });

test('a job GitHub cancelled without a runner is a drop, never a test result', () => {
  assert.equal(neverRan(dropped), true);
  assert.equal(classify([job({ status: 'completed', conclusion: 'success', runner_name: 'GitHub Actions 1' }), dropped], { now }), 'dropped');
  const annotated = job({ status: 'completed', conclusion: 'cancelled', runner_name: 'x' });
  assert.equal(classify([annotated], { now, annotations: () => ['The job was not acquired by Runner of type hosted even after multiple attempts'] }), 'ok',
    'a job that had a runner is not treated as dropped');
});

test('a cancelled job that ran steps (our own cancel, a real timeout) is not a drop', () => {
  const ran = job({ status: 'completed', conclusion: 'cancelled', runner_name: 'GitHub Actions 2', steps: [{ conclusion: 'success' }] });
  assert.equal(neverRan(ran), false);
  assert.equal(classify([ran], { now }), 'ok');
});

test('a long wait counts as stalled only when the account has a free macOS slot', () => {
  const waiting = job({ created_at: '2026-12-22T18:40:00Z' });
  assert.equal(classify([waiting], { now, freeSlots: 2 }), 'stalled');
  assert.equal(classify([waiting], { now, freeSlots: 0 }), 'ok', 'all five slots busy is ordinary queueing');
  assert.equal(classify([job({})], { now, freeSlots: 5 }), 'ok', 'a short wait is fine');
  assert.equal(classify([job({ labels: ['ubuntu-24.04'], created_at: '2026-12-22T18:00:00Z' })], { now, freeSlots: 5 }), 'ok', 'only macOS jobs count');
});
