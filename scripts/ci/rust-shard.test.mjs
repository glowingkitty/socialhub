import assert from 'node:assert/strict';
import { test } from 'node:test';
import { shares, targets } from './rust-shard.mjs';

const target = (name, kind = 'test') => ({ name, kind: [kind], test: true });
const metadata = { packages: [
  { name: 'socialhub-server', targets: [target('login'), target('browser'), target('posting'), target('socialhub_server', 'lib'), { ...target('off'), test: false }] },
  { name: 'socialhub-cli', targets: [target('login'), target('cli')] },
  { name: 'socialhub-vad', targets: [target('noisy_speech')] },
] };

test('test targets come from Cargo, once per name', () => {
  assert.deepEqual(targets(metadata).map(({ name, special }) => `${name}${special ? '*' : ''}`), ['browser*', 'cli', 'login', 'noisy_speech*', 'posting']);
});
test('every target is in exactly one share, whatever the number of shares and weights', () => {
  const list = [...targets(metadata), ...Array.from({ length: 40 }, (_, n) => ({ name: `t${n}`, special: false }))];
  for (const count of [1, 2, 6, 9]) {
    const all = shares(list, count, { login: 96, t3: 169, 'unit tests': 110, gone: 500 });
    assert.equal(all.length, count);
    assert.deepEqual(all.flatMap((share) => share.names).sort(), list.map(({ name }) => name).sort());
    for (const name of ['browser', 'noisy_speech']) assert.ok(all[0].names.includes(name));
  }
});
test('long tests are spread', () => {
  const list = ['a', 'b', 'c', 'd'].map((name) => ({ name, special: false }));
  const all = shares(list, 2, { a: 100, b: 90, c: 80, d: 70, 'unit tests': 0 });
  assert.deepEqual(all.map((share) => share.seconds), [170, 170]);
});
