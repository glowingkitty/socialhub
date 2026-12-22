import assert from 'node:assert/strict';
import test from 'node:test';
import { matcher, partition, validate } from './quarantine.mjs';

const core = { web: [{ id: 'frontend/tests/real/login.spec.ts' }], apple: [{ id: 'ShellUITests/testColdLaunch' }] };
const areas = { default_owner: 'chat-1', areas: [{ name: 'shell', owner: null }] };
const entry = (id, suite = 'web') => ({ suite, id, area: 'shell', class: 'triage', deadline: '2026-12-29' });

test('a valid list passes and may shrink', () => {
  const base = { tests: [entry('a'), entry('b')] };
  assert.deepEqual(validate({ tests: [entry('a')] }, core, areas, base), []);
});

test('the list never grows, never holds a core flow, and every entry has an owner and deadline', () => {
  const base = { tests: [entry('a')] };
  assert.match(validate({ tests: [entry('a'), entry('b')] }, core, areas, base).join(), /only shrinks/);
  assert.match(validate({ tests: [entry('frontend/tests/real/login.spec.ts › signs in [chromium]')] }, core, areas).join(), /Core flow/);
  assert.match(validate({ tests: [{ ...entry('a'), area: 'nowhere' }] }, core, areas).join(), /No owner/);
  assert.match(validate({ tests: [{ ...entry('a'), deadline: '' }] }, core, areas).join(), /deadline/);
  assert.match(validate({ tests: [{ ...entry('a'), deadline: '2027-01-30' }] }, core, areas, base).join(), /earlier/);
});

test('matching uses the suite and id; core flows always block', () => {
  const list = { tests: [entry('frontend/tests/a.spec.ts › x [phone]'), entry('ShellUITests/testColdLaunch', 'apple'), entry('X/testY', 'apple')] };
  const known = matcher(list, core);
  assert.ok(known({ area: 'e2b-playwright', id: 'frontend/tests/a.spec.ts › x [phone]' }));
  assert.equal(known({ area: 'apple-iphone', id: 'ShellUITests/testColdLaunch' }), null);
  assert.ok(known({ area: 'apple-ipad', id: 'X/testY' }));
  assert.equal(known({ area: 'apple-kit', id: 'X/testY' }), null);
  const { accepted, blocked } = partition([{ area: 'apple-iphone', id: 'X/testY' }, { area: 'apple-iphone', id: 'X/testZ' }], list, core);
  assert.equal(accepted.length, 1);
  assert.equal(blocked.length, 1);
});
