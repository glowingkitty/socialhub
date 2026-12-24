import assert from 'node:assert/strict';
import { test } from 'node:test';
import { appleHalf, dropped, identity, known, overall, webHalf } from './core-gate-result.mjs';

const summary = (more) => ({ failed_tests: [], flaky_tests: [], problems: [], ...more });
test('a job without a Mac is no answer, a failing or flaky test is a failure', () => {
  const lost = summary({ problems: ['UI_RESULT: abandoned', 'Missing Apple result: iphone-rerun'] });
  assert.equal(dropped([{ conclusion: 'success', steps: [{}] }, { conclusion: 'cancelled', steps: [] }]), true);
  assert.equal(dropped([{ conclusion: 'cancelled', steps: [{}] }, { conclusion: 'skipped', steps: [] }]), false);
  assert.equal(appleHalf(lost, true), 'no-result');
  assert.equal(appleHalf(lost, false), 'failed');
  assert.equal(appleHalf(summary({ failed_tests: [{}] }), true), 'failed');
  assert.equal(appleHalf(summary({ flaky_tests: [{}] }), false), 'failed');
  assert.equal(appleHalf(summary(), false), 'passed');
});
test('only two passed halves pass; a time-out or a full E2B is no answer', () => {
  assert.deepEqual([0, 1, 75, 124].map(webHalf), ['passed', 'failed', 'no-result', 'no-result']);
  assert.equal(overall({ apple: 'passed', web: 'passed' }), 'passed');
  assert.equal(overall({ apple: 'passed', web: 'no-result' }), 'no-result');
  assert.equal(overall({ apple: 'no-result', web: 'failed' }), 'failed');
  assert.equal(overall({ apple: 'passed' }), 'no-result');
});
test('answers carry over only between revisions with the same content', () => {
  const records = [
    { sha: 'a', identity: 'x', halves: { apple: 'no-result', web: 'failed' }, failed: ['e2b-web-core: login', 'apple-iphone: A'] },
    { sha: 'b', identity: 'x', halves: { apple: 'passed', web: 'passed' } },
    { sha: 'c', identity: 'y', halves: { apple: 'failed' } },
    { sha: 'd', status: 'failed', failed: ['old record'] },
  ];
  assert.deepEqual(known(records, 'x'), { web: { result: 'failed', sha: 'a', failed: ['e2b-web-core: login'] }, apple: { result: 'passed', sha: 'b', failed: [] } });
  assert.deepEqual(known(records, 'z'), {});
});
test('CI scripts do not change the content, any other script does', () => {
  const git = (scripts) => (...args) => (args.includes('-r') ? scripts : '040000 tree 1\tapple');
  const base = identity(git('100644 blob 1\tscripts/ci/a.mjs\n100644 blob 2\tscripts/e2b/suite.sh'), 'r');
  assert.equal(base, identity(git('100644 blob 9\tscripts/ci/a.mjs\n100644 blob 2\tscripts/e2b/suite.sh'), 'r'));
  assert.notEqual(base, identity(git('100644 blob 1\tscripts/ci/a.mjs\n100644 blob 3\tscripts/e2b/suite.sh'), 'r'));
});
