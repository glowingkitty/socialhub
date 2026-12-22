import assert from 'node:assert/strict';
import test from 'node:test';
import { evaluateE2B } from './web-gate.mjs';

const browser = {
  name: 'playwright-1', suite: 'playwright', kind: 'test', rc: 1, incomplete: 0,
  counts: { passed: 6, failed: 1 }, tests: [{ id: 'existing', error: 'known assertion' }], flakies: [],
};
const entry = { class: 'triage', area: 'shell', deadline: '2026-12-29' };
const listed = (failure) => (failure.id === 'existing' ? entry : null);
const evaluate = (checks, quarantined = listed) => evaluateE2B(checks, [browser.name], quarantined);

test('keeps the original exact failure visible while supporting promotion', () => {
  const { failures, accepted, blocked, problems } = evaluate([browser]);
  assert.equal(failures.length, 1);
  assert.deepEqual(accepted, [{ ...failures[0], reason: 'quarantined (triage, shell, until 2026-12-29)' }]);
  assert.deepEqual(blocked, []);
  assert.deepEqual(problems, []);
});

test('a quarantined test may fail with any message; an unlisted test blocks', () => {
  const changed = { ...browser, tests: [{ id: 'existing', error: 'new assertion' }] };
  assert.equal(evaluate([changed]).blocked.length, 0);
  assert.equal(evaluate([browser], () => null).blocked.length, 1);
});

test('blocks interrupted, missing, flaky and mismatched evidence', () => {
  assert.equal(evaluate([]).problems.length, 1);
  for (const invalid of [
    { ...browser, incomplete: 1 },
    { ...browser, counts: { passed: 6, failed: 2 } },
    { ...browser, rc: 124 },
    { ...browser, kind: 'infra' },
    { ...browser, flakies: [{ id: 'flaky', error: 'passed on retry' }] },
    { ...browser, rc: 0, counts: null, tests: [] },
  ]) {
    const result = evaluate([invalid]);
    assert.equal(result.accepted.length, 0);
    assert.equal(result.problems.length, 1);
  }
});

test('reports identified flaky tests separately from reproduced failures', () => {
  const { accepted, flaky, problems } = evaluate([{
    ...browser, counts: { ...browser.counts, flaky: 1 },
    flakies: [{ id: 'flaky', error: 'passed on retry' }],
  }]);
  assert.equal(accepted.length, 1);
  assert.equal(flaky.length, 1);
  assert.deepEqual(problems, []);
});
