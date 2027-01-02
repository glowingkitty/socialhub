import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import test from 'node:test';
import { testsIn } from './apple-select.mjs';
import { batchApple, batchTests, sensitiveRed } from './batch.mjs';

const config = { privacy: { real: ['privacy'], rust: ['blocks'], ios: ['LockdownUITests'], mac: [], watch: [] } };
const files = ['frontend/tests/real/privacy.spec.ts', 'frontend/tests/real/events.spec.ts', 'frontend/tests/flows/home.spec.ts',
  'frontend/tests/flows/other.spec.ts', 'crates/socialhub-server/tests/blocks.rs', 'crates/socialhub-server/tests/event_rush.rs'];

test('a batch runs its own test files and the privacy-sensitive ones, nothing else', () => {
  const changed = ['frontend/src/lib/types.ts', 'frontend/tests/flows/home.spec.ts', 'frontend/tests/real/events.spec.ts',
    'frontend/tests/flows/deleted.spec.ts', 'crates/socialhub-server/tests/event_rush.rs'];
  assert.deepEqual(batchTests({ config, changed, files }), {
    web: ['tests/flows/home.spec.ts'], real: ['tests/real/events.spec.ts', 'tests/real/privacy.spec.ts'], rust: ['blocks', 'event_rush'],
  });
});

test('a privacy-sensitive test that no longer exists stops the batch', () => {
  assert.throws(() => batchTests({ config, changed: [], files: files.slice(1) }), /missing in this batch: .*privacy/);
});

test('Apple: own tests, the start of the app and privacy run; what only looks related waits for the night', () => {
  const report = { tests: ['HomeUITests/testA', 'ShellUITests/testStart', 'ChatsUITests/testB'], deferred: ['ChatsUITests/testC'],
    reasons: { 'HomeUITests/testA': 'changed test', 'ShellUITests/testStart': 'smoke', 'ChatsUITests/testB': 'related' } };
  assert.deepEqual(batchApple({ config, platform: 'ios', report, all: ['LockdownUITests/testL', 'ChatsUITests/testB'] }), {
    tests: ['HomeUITests/testA', 'ShellUITests/testStart', 'LockdownUITests/testL'], deferred: ['ChatsUITests/testB', 'ChatsUITests/testC'],
  });
});

test('a privacy-sensitive red blocks even when dev has it red too', () => {
  const ids = ['real/privacy.spec.ts:45:1@chromium', 'real/privacy-notes.spec.ts:1:1@chromium', 'LockdownUITests/testL', 'ChatsUITests/testB'];
  assert.deepEqual(sensitiveRed(ids, config), ['real/privacy.spec.ts:45:1@chromium', 'LockdownUITests/testL']);
});

test('every name in tests/batch-selection.json exists', () => {
  const text = (path) => readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8');
  const has = (path) => existsSync(new URL(`../../${path}`, import.meta.url));
  const { privacy } = JSON.parse(text('tests/batch-selection.json'));
  for (const name of privacy.real) assert.ok(has(`frontend/tests/real/${name}.spec.ts`), name);
  for (const name of privacy.rust) assert.ok(has(`crates/socialhub-server/tests/${name}.rs`), name);
  for (const id of privacy.ios) {
    const [cls] = id.split('/');
    assert.ok(has(`apple/SocialHubUITests/${cls}.swift`), id);
    assert.ok(testsIn(text(`apple/SocialHubUITests/${cls}.swift`)).some(({ name }) => name === cls), id);
  }
});
