import assert from 'node:assert/strict';
import test from 'node:test';
import { classify, macJobWorking, neverRan } from './apple-capacity.mjs';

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
  const waiting = job({ created_at: '2026-12-22T18:35:00Z' });
  assert.equal(classify([waiting], { now, freeSlots: 2 }), 'stalled');
  assert.equal(classify([waiting], { now, freeSlots: 0 }), 'ok', 'all five slots busy is ordinary queueing');
  assert.equal(classify([job({})], { now, freeSlots: 5 }), 'ok', 'a short wait is fine');
  assert.equal(classify([job({ labels: ['ubuntu-24.04'], created_at: '2026-12-22T18:00:00Z' })], { now, freeSlots: 5 }), 'ok', 'only macOS jobs count');
});

test('a stalled sibling never cancels a test job that already runs', () => {
  const running = job({ name: 'tier1 (ios)', status: 'in_progress', runner_name: 'GitHub Actions 3' });
  const waiting = job({ name: 'tier1 (mac)', created_at: '2026-12-22T18:35:00Z' });
  assert.equal(classify([running, waiting], { now, freeSlots: 2 }), 'ok');
  const prepared = job({ name: 'tier1-prepare', status: 'completed', conclusion: 'success', runner_name: 'GitHub Actions 4' });
  assert.equal(classify([prepared, waiting], { now, freeSlots: 2 }), 'stalled', 'a finished prepare is reused by the retry');
});

test('a platform that ran and failed is a result even when a sibling was dropped', () => {
  const failed = job({ name: 'tier1 (watch)', status: 'completed', conclusion: 'failure', runner_name: 'GitHub Actions 5' });
  assert.equal(classify([failed, dropped], { now }), 'ok');
});

test('without a second pool a job keeps its place until GitHub has had time to drop it', () => {
  const waiting = job({ created_at: '2026-12-22T18:45:00Z' });
  assert.equal(classify([waiting], { now, freeSlots: 3 }), 'ok');
  assert.equal(classify([waiting], { now, freeSlots: 3, stall: 8 }), 'stalled');
});

test('a dropped platform is repeated only after its running siblings finished', () => {
  const ios = job({ name: 'tier1 (ios)', status: 'in_progress', runner_name: 'GitHub Actions 6' });
  assert.equal(classify([ios, dropped], { now }), 'ok');
  assert.equal(classify([{ ...ios, status: 'completed', conclusion: 'success' }, dropped], { now }), 'dropped');
});

test('only a macOS job that is on a runner extends the wait for a run', () => {
  assert.equal(macJobWorking([job({ status: 'in_progress', runner_name: 'GitHub Actions 6' })]), true);
  assert.equal(macJobWorking([job({})]), false, 'waiting for a Mac still ends at the limit');
  assert.equal(macJobWorking([job({ status: 'completed', conclusion: 'success', runner_name: 'GitHub Actions 6' })]), false);
  assert.equal(macJobWorking([job({ labels: ['ubuntu-24.04'], status: 'in_progress', runner_name: 'GitHub Actions 7' })]), false);
});
