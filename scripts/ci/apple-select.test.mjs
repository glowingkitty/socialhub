import test from 'node:test';
import assert from 'node:assert/strict';
import { budget, fixesRedFrom, platformsFor, selectTests } from './apple-select.mjs';

const config = {
  limit: 4,
  everything: ['^apple/project\\.yml$'],
  platforms: {
    ios: { compiles: ['^apple/App/', '^apple/Kit/'], tests_for: ['^apple/App/', '^apple/UITests/'], sources: ['^apple/App/'], test_files: ['^apple/UITests/'] },
    mac: { compiles: ['^apple/App/'], tests_for: ['Mac\\w*\\.swift$'], sources: ['Mac\\w*\\.swift$'], test_files: ['^apple/MacUITests/'] },
    watch: { compiles: ['^apple/Watch', '^apple/Kit/'], tests_for: ['^apple/Watch'], sources: ['^apple/Watch/'], test_files: ['^apple/WatchUITests/'] },
  },
  smoke: { ios: ['ShellUITests/testLaunch'], mac: [], watch: ['WatchUITests/testOpen'] },
  areas: [{ name: 'photo', sources: ['/Photo\\w*\\.swift$'], tests: { ios: ['PostsUITests/testPhoto'] } }],
};
const code = {
  'apple/UITests/ShellUITests.swift': 'final class ShellUITests: XCTestCase {\n func testLaunch() {}\n}',
  'apple/UITests/PostsUITests.swift': 'final class PostsUITests: XCTestCase {\n func testPhoto() {}\n func testLike() {}\n}',
  'apple/UITests/PhotoPickerUITests.swift': 'final class PhotoPickerUITests: XCTestCase {\n' + [1, 2, 3, 4, 5].map((n) => ` func testCase${n}() {}`).join('\n') + '\n}',
  'apple/UITests/CallsUITests.swift': 'final class CallsUITests: XCTestCase {\n func testMute() {}\n}',
  'apple/WatchUITests/WatchUITests.swift': 'final class WatchUITests: XCTestCase {\n func testOpen() {}\n}',
};
const files = Object.keys(code);
const select = (changed, extra = {}) => selectTests({
  config, platform: 'ios', changed, files, read: (file) => code[file], changedMethods: () => null, ...extra,
});

test('a photo picker change compiles iPhone and Mac, tests only iPhone and leaves the Watch alone', () => {
  assert.deepEqual(platformsFor(config, ['apple/App/PhotoPicker.swift']), {
    ios: { build: true, test: true, everything: false }, mac: { build: true, test: false, everything: false },
  });
});

test('a shared kit change compiles every platform that uses it without running all their tests', () => {
  const plan = platformsFor(config, ['apple/Kit/Strings.swift']);
  assert.equal(plan.watch.test, false);
  assert.equal(plan.ios.test, false);
});

test('the project file means every platform, with its smoke tests', () => {
  assert.equal(Object.values(platformsFor(config, ['apple/project.yml'])).every((p) => p.test), true);
});

test('the selection is the fixed test, the area, related tests up to the limit and the smoke test', () => {
  const result = select(['apple/App/PhotoPicker.swift'], { fixesRed: ['CallsUITests/testMute'] });
  assert.deepEqual(result.tests, ['CallsUITests/testMute', 'PostsUITests/testPhoto', 'PhotoPickerUITests/testCase1', 'ShellUITests/testLaunch']);
  assert.equal(result.deferred.length, 4);
});

test('a test already red on dev is left to its owner unless the change touches it', () => {
  const knownRed = new Map([['ios:PostsUITests/testPhoto', 'chat-a'], ['ios:CallsUITests/testMute', 'chat-b']]);
  const result = select(['apple/App/PhotoPicker.swift'], { knownRed, fixesRed: ['CallsUITests/testMute'] });
  assert.deepEqual(result.red, [{ test: 'PostsUITests/testPhoto', owner: 'chat-a' }]);
  assert.ok(result.tests.includes('CallsUITests/testMute'));
  assert.ok(!result.tests.includes('PostsUITests/testPhoto'));
});

test('a core smoke test always runs, even when the limit is full', () => {
  const result = select(['apple/App/PhotoPicker.swift', 'apple/UITests/PhotoPickerUITests.swift']);
  assert.ok(result.tests.includes('ShellUITests/testLaunch'));
});

test('the limit only cuts tests found by name, never the change\'s own, fixed or area tests', () => {
  // Limit 4: five changed cases, the fixed one, the area's and the smoke test are eight; all run.
  const own = select(['apple/App/PhotoPicker.swift', 'apple/UITests/PhotoPickerUITests.swift'], { fixesRed: ['CallsUITests/testMute'] });
  assert.equal(own.tests.length, 8);
  assert.deepEqual(own.deferred, []);
  const named = select(['apple/App/PhotoPicker.swift']);
  assert.equal(named.tests.length, 4);
  assert.ok(named.deferred.every((id) => id.startsWith('PhotoPickerUITests/')));
});

test('Fixes-Red trailers name the tests a change fixes', () => {
  assert.deepEqual(fixesRedFrom('Fix\n\nFixes-Red: PostsUITests/testPhoto and CallsUITests\nOther: x'), ['PostsUITests/testPhoto', 'CallsUITests']);
});

test('the budget splits waiting, building and testing and names the longest step when over', () => {
  const at = (minute) => new Date(Date.UTC(2026, 11, 23, 12, minute)).toISOString();
  const jobs = [{ name: 'tier1 (ios)', created_at: at(0), started_at: at(2), completed_at: at(20), conclusion: 'success', steps: [
    { name: 'Compile targets', started_at: at(2), completed_at: at(10) },
    { name: 'Run affected tests', started_at: at(10), completed_at: at(20) },
  ] }];
  const result = budget(jobs, { queueSeconds: 60, runCreated: at(0) });
  assert.deepEqual([result.total, result.waiting, result.building, result.testing, result.over], [21, 3, 8, 10, true]);
  assert.match(result.line, /longest: tier1 \(ios\): Run affected tests \(10 min\)/);
});
