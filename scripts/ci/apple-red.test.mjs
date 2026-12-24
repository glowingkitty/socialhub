import assert from 'node:assert/strict';
import test from 'node:test';
import { baseRan, failingAppleTests, notRedOnBase, onlyTestsFailed, outcomes, sameAppleInputs } from './apple-red.mjs';

const job = (platform, conclusion, extra = {}) => ({
  name: `tier1 (${platform})`, status: 'completed', conclusion, runner_name: 'GitHub Actions 1', labels: ['macos-26'],
  steps: [{ name: 'Compile targets', conclusion: 'success' }], ...extra,
});

test('a dropped platform is missing while its siblings keep their real results', () => {
  const result = outcomes([job('watch', 'failure'), job('mac', 'success'),
    job('ios', 'cancelled', { runner_name: null, steps: [] })]);
  assert.deepEqual(Object.entries(result).map(([name, { state }]) => [name, state]),
    [['ios', 'missing'], ['mac', 'passed'], ['watch', 'failed']]);
  assert.equal(outcomes([job('ios', null, { status: 'in_progress' })]).ios.state, 'missing');
});

test('failing tests are read once each from the job log', () => {
  const log = '2026-12-24T04:24:23Z \tWatchTests.testA()\n2026-12-24T04:24:25Z Failed XCTest: WatchTests/testA\nx Failed XCTest: WatchTests/testA\n';
  assert.deepEqual(failingAppleTests(log), ['WatchTests/testA']);
});

test('only a pure UI test failure can be compared with the base', () => {
  const failed = { name: 'Run affected tests', conclusion: 'failure' };
  const kit = (conclusion) => ({ name: 'Run affected Swift kit tests on the Mac lane', conclusion });
  assert.equal(onlyTestsFailed('watch', job('watch', 'failure', { steps: [failed] })), true);
  assert.equal(onlyTestsFailed('ios', job('ios', 'failure', { steps: [{ name: 'Compile targets', conclusion: 'failure' }] })), false);
  assert.equal(onlyTestsFailed('mac', job('mac', 'failure', { steps: [failed, kit('skipped')] })), false, 'the kit tests never ran');
  assert.equal(onlyTestsFailed('mac', job('mac', 'failure', { steps: [failed, kit('success')] })), true);
  assert.equal(onlyTestsFailed('mac', job('mac', 'failure', { steps: [failed, kit('failure')] })), false);
});

test('a failure blocks unless the same test fails on the same device on the base', () => {
  const failures = [{ platform: 'watch', id: 'W/testA' }, { platform: 'ios', id: 'I/testB' }, { platform: 'mac', id: 'W/testA' }];
  const summary = { failed_tests: [{ area: 'apple-watch', id: 'W/testA' }], flaky_tests: [{ area: 'apple-iphone', id: 'I/testB' }] };
  assert.deepEqual(notRedOnBase(failures, summary).map(({ platform }) => platform), ['ios', 'mac']);
});

test('Apple results survive a rebase only when no app input and no test selection changed', () => {
  const context = { crateToml: () => null, before: [['ios', ['A/testB']]], after: [['ios', ['A/testB']]] };
  const web = ['frontend/src/lib/pages/PostsPage.tsx', 'docs/areas.json', 'scripts/ci/web-red.mjs'];
  assert.equal(sameAppleInputs({ ...context, changed: web }), true);
  assert.equal(sameAppleInputs({ ...context, changed: [...web, 'apple/SocialHub/Sources/App/AppModel.swift'] }), false);
  assert.equal(sameAppleInputs({ ...context, changed: ['apple/SocialHub/Resources/Localizable.xcstrings'] }), false);
  assert.equal(sameAppleInputs({ ...context, changed: ['.github/workflows/apple.yml'] }), false);
  assert.equal(sameAppleInputs({ ...context, changed: ['tests/quarantine.json'] }), false);
  assert.equal(sameAppleInputs({ ...context, changed: web, after: [['ios', ['A/testC']]] }), false);
});

test('a base run whose Mac job was dropped proves nothing about dev', () => {
  const failures = [{ platform: 'ios', id: 'A/testB' }];
  const dropped = { areas: {}, failed_tests: [], problems: ['UI_RESULT: abandoned', 'Missing Apple result: iphone-rerun'] };
  const ran = { areas: { 'apple-iphone': { passed: 1, failed: 0, flaky: 0, skipped: 0, not_run: 0, collected: 1 } }, failed_tests: [] };
  assert.equal(baseRan(failures, dropped), false);
  assert.equal(baseRan(failures, ran), true);
  assert.equal(baseRan([...failures, { platform: 'mac', id: 'C/testD' }], ran), false, 'every failing platform must have run');
  assert.equal(baseRan(failures, { areas: { 'apple-iphone': { ...ran.areas['apple-iphone'], passed: 0, skipped: 1 } } }), false);
});
