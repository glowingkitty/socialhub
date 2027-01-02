import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { newSpecParts, realGroups, realShards, releaseTests, split } from './release-tests.mjs';

const config = JSON.parse(readFileSync('tests/release-selection.json', 'utf8'));
const rust = ['login', 'contacts_sync', 'chat_sync', 'posting', 'billing', 'quotas', 'schema_upgrade', 'privacy', 'legal_kit', 'group_calls', 'calls'];
const web = ['login', 'account-contacts', 'chat-sending', 'posting', 'billing', 'billing-welcome', 'privacy', 'calls', 'group-calls'];
const pick = (changed, more = {}) => releaseTests({ config, changed, rust, web, ...more });

test('a release runs the core set, the changed areas and nothing else', () => {
  assert.deepEqual(pick(['docs/runbooks/x.md']).rust, ['chat_sync', 'contacts_sync', 'login', 'posting']);
  const billing = pick(['crates/socialhub-server/src/billing/stripe.rs']);
  assert.deepEqual(billing.rust, ['billing', 'chat_sync', 'contacts_sync', 'login', 'posting', 'quotas']);
  assert.ok(!billing.web.includes('calls'));
  assert.ok(pick(['crates/socialhub-server/migrations/0137_quota_posts.sql']).rust.includes('schema_upgrade'));
  assert.ok(pick(['crates/socialhub-server/tests/group_calls.rs']).rust.includes('group_calls'), 'a changed test');
  assert.ok(pick(['crates/socialhub-server/src/calls.rs']).rust.includes('calls'), 'named like the module');
});

test('what no test covers directly is named, and a green result of this revision is not repeated', () => {
  assert.deepEqual(pick(['crates/socialhub-server/src/state.rs']).uncovered, ['crates/socialhub-server/src/state.rs']);
  const reused = pick([], { green: ['login'] });
  assert.ok(!reused.web.includes('login'));
  assert.deepEqual(reused.reused, ['login']);
});

test('the parts hold every test once and are balanced', () => {
  const parts = split(['a', 'b', 'c', 'd'], { a: 100, b: 50, c: 40, d: 10 }, 2);
  assert.deepEqual(parts, [['a'], ['b', 'c', 'd']]);
  assert.deepEqual(split(['a'], {}, 3), [['a']]);
});

test('a web release always runs its gate, and a gate test that does not exist stops it', () => {
  assert.deepEqual(pick([], { always: ['calls'] }).web, ['account-contacts', 'calls', 'chat-sending', 'login', 'posting']);
  assert.throws(() => pick([], { always: ['calls', 'devices'] }), /missing in this release: devices/);
  const gate = config.web_release.web;
  assert.deepEqual(split(gate, config.seconds.web, config.web_release.sandboxes).flat().sort(), gate);
});

test("Tier 1's real-backend specs are spread over machines, each exactly once", () => {
  const specs = Array.from({ length: 60 }, (_, n) => `tests/real/spec-${n}.spec.ts`).concat(['tests/real/calls.spec.ts', 'tests/real/chat-files.spec.ts', 'tests/real/chat-media.spec.ts']);
  const parts = realShards(specs, config);
  assert.equal(parts.length, 8);
  assert.deepEqual(parts.flat().sort(), [...specs].sort());
  const slow = parts.filter((part) => part.some((spec) => /\/(calls|chat-files|chat-media)\.spec/.test(spec)));
  assert.equal(slow.length, 3, 'the slowest files do not share a machine');
  assert.deepEqual(realShards(specs.slice(0, 3), config).length, 1);
  assert.deepEqual(realShards([], config), []);
  assert.throws(() => realShards(['tests/real/a.spec.ts', 'tests/other/a.spec.ts'], config), /share a file name/);
});

test('a test file the live version lacks is split test by test, and never over more machines than it has tests', () => {
  const spec = (count) => `import { test } from 'x';\n${"test('a', async () => {});\n".repeat(count)}`;
  assert.deepEqual(newSpecParts('removed', spec(1)), [['new web-core removed 1/1', ['tests/real/removed.spec.ts']]]);
  const parts = newSpecParts('removed', spec(7));
  assert.equal(parts.length, 4);
  assert.deepEqual(parts[3], ['new web-core removed 4/4', ['tests/real/removed.spec.ts', '--fully-parallel', '--shard=4/4']]);
  // promote-server.mjs reads old logs by this name: one share must never count as the whole file.
  for (const [label] of parts) assert.doesNotMatch(`release-${label.replace(/\W+/g, '-')}.log`, /^release-(rust-test|web-core)-/);
});

test('a long real-backend file goes over several machines, every other file runs once', () => {
  const config = { seconds: { web: { long: 1600, a: 60 } }, web_release: { sandboxes: 6 } };
  const groups = realGroups(['tests/real/long.spec.ts', 'tests/real/a.spec.ts', 'tests/real/b.spec.ts'], config);
  assert.deepEqual(groups.slice(1), [1, 2, 3, 4].map((n) => ['tests/real/long.spec.ts', '--fully-parallel', `--shard=${n}/4`]));
  assert.deepEqual(groups[0].toSorted(), ['tests/real/a.spec.ts', 'tests/real/b.spec.ts']);
  assert.deepEqual(realGroups(['tests/real/long.spec.ts'], config).length, 4);
  assert.deepEqual(realGroups([], config), []);
});
