import assert from 'node:assert/strict';
import { test } from 'node:test';
import { inputs, keyOf } from './prebuilt-wasm.mjs';

const tree = (change = {}) => inputs.map((path) => `100644 blob ${change[path] ?? 'a'.repeat(40)}\t${path}`).join('\n');

test('the modules are reused only while everything that goes into them is the same', () => {
  assert.equal(keyOf(tree()), keyOf(tree().split('\n').reverse().join('\n')));
  for (const path of inputs) assert.notEqual(keyOf(tree({ [path]: 'b'.repeat(40) })), keyOf(tree()), path);
});

test('a missing source stops instead of giving a key', () => {
  assert.throws(() => keyOf(tree().split('\n').filter((line) => !line.endsWith('Cargo.lock')).join('\n')), /Cargo.lock is missing/);
});
