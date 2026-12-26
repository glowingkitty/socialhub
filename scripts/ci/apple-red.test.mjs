import assert from 'node:assert/strict';
import test from 'node:test';
import { baseAnswers, baseRan, failingAppleTests, notRedOnBase, onlyTestsFailed, outcomes, sameAppleInputs } from './apple-red.mjs';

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

test('finished comparison jobs of the same dev version answer per platform and test; anything unclear stays open or blocks', () => {
  const base = 'a'.repeat(40);
  const run = (tests, more = {}) => ({ id: 1, title: `Apple daily base-0123abcd ${base}`, jobs: [{ name: 'macos-rerun', status: 'completed', conclusion: 'failure' }, { name: 'iphone-rerun', status: 'completed', conclusion: 'cancelled' }],
    summary: { source_sha: base, failed_tests: Object.entries(tests).filter(([, status]) => status === 'failed').map(([id]) => ({ area: 'apple-macos', id })) },
    results: { mac: { device: 'macos', build: 'ok', tests: Object.entries(tests).map(([id, status]) => ({ id, status })) } }, ...more });
  const ask = (runs, platform = 'mac', id = 'C/testA') => baseAnswers([{ platform, id }], runs, base)[0].answer;
  assert.equal(ask([run({ 'C/testA': 'failed' })]), 'red', 'the cancelled iPhone job does not take the Mac answer away');
  assert.equal(ask([run({ 'C/testA': 'passed' })]), 'green');
  assert.equal(ask([run({ 'C/testA': 'flaky' })]), 'green', 'unsteady on dev is no excuse');
  assert.equal(ask([run({ 'C/testA': 'failed' }), run({ 'C/testA': 'passed' }, { id: 2 })]), 'green', 'one pass is enough to block');
  assert.equal(ask([run({ 'C/testB': 'failed' })]), null, 'never ran there');
  assert.equal(ask([run({ 'C/testA': 'skipped' })]), null);
  assert.equal(ask([run({ 'C/testA': 'failed' })], 'ios'), null, 'platforms never mix');
  const red = run({ 'C/testA': 'failed' });
  assert.equal(ask([{ ...red, results: { ios: { ...red.results.mac, device: 'iphone' } } }], 'ios'), null, 'a cancelled job answers nothing');
  assert.equal(ask([{ ...red, title: `Apple daily base-0123abcd ${'b'.repeat(40)}` }]), null, 'another dev version');
  assert.equal(ask([{ ...red, summary: { ...red.summary, source_sha: 'b'.repeat(40) } }]), null);
  assert.equal(ask([{ ...red, summary: null }]), null);
  assert.equal(ask([{ ...red, results: { mac: { ...red.results.mac, build: 'failed' } } }]), null);
  assert.equal(ask([{ ...red, jobs: [{ name: 'macos-rerun', status: 'in_progress', conclusion: null }] }]), null);
  assert.equal(ask([red], 'mac', null), null, 'a failure without a test name');
});
