import assert from 'node:assert/strict';
import test from 'node:test';
import { appleBaselineMain, evaluateApple, makeAppleBaseline } from './apple-gate.mjs';

const known = { area: 'apple-iphone', id: 'EditorUITests/testDraft', message: 'Draft.swift:9: XCTAssertTrue failed' };
const crash = { ...known, message: 'XCTAssertTrue failed: app crashed' };
const unit = { ...known, area: 'apple-kit' };

test('records only the exact historical main and eligible UI failures', () => {
  const summary = { source_sha: appleBaselineMain, failed_tests: [known, crash, unit] };
  assert.throws(() => makeAppleBaseline({ ...summary, source_sha: 'dev' }, 12), /exact historical main/);
  const baseline = makeAppleBaseline(summary, 12);
  assert.equal(baseline.run_id, 12);
  assert.equal(baseline.tests.length, 1);
});

test('only matches an exact device, test, and diagnostic', () => {
  const baseline = makeAppleBaseline({ source_sha: appleBaselineMain, failed_tests: [known] }, 12);
  const differentDevice = { ...known, area: 'apple-ipad' };
  const newFailure = { ...known, message: 'Draft.swift:9: XCTAssertFalse failed' };
  const { accepted, blocked } = evaluateApple({ failed_tests: [known, differentDevice, newFailure, crash, unit] }, baseline);
  assert.equal(accepted.length, 1);
  assert.deepEqual(blocked, [differentDevice, newFailure, crash, unit]);
  assert.deepEqual(evaluateApple({ failed_tests: [known] }).blocked, [known]);
});
