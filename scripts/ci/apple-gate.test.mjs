import assert from 'node:assert/strict';
import test from 'node:test';
import { evaluateApple } from './apple-gate.mjs';
import { matcher } from './quarantine.mjs';

const core = { web: [], apple: [{ id: 'ShellUITests/testColdLaunch' }] };
const quarantine = { tests: [{ suite: 'apple', id: 'EditorUITests/testDraft', class: 'triage', area: 'composer', deadline: '2026-12-29' }] };
const known = { area: 'apple-iphone', id: 'EditorUITests/testDraft', message: 'XCTAssertTrue failed' };

test('a quarantined UI test is reported on every device but does not block', () => {
  const ipad = { ...known, area: 'apple-ipad', message: 'a different message' };
  const { accepted, blocked } = evaluateApple({ failed_tests: [known, ipad] }, matcher(quarantine, core));
  assert.equal(accepted.length, 2);
  assert.deepEqual(blocked, []);
});

test('new failures, kit tests, core flows and new flaky tests block', () => {
  const fresh = { ...known, id: 'EditorUITests/testOther' };
  const kit = { ...known, area: 'apple-kit' };
  const coreFlow = { area: 'apple-iphone', id: 'ShellUITests/testColdLaunch', message: 'x' };
  const listedCore = { tests: [...quarantine.tests, { ...quarantine.tests[0], id: coreFlow.id }] };
  const flaky = { area: 'apple-iphone', id: 'NewUITests/testX', message: 'passed on retry' };
  const { blocked } = evaluateApple({ failed_tests: [fresh, kit, coreFlow], flaky_tests: [flaky] }, matcher(listedCore, core));
  assert.equal(blocked.length, 4);
});
