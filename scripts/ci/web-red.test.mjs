import assert from 'node:assert/strict';
import test from 'node:test';
import { failingTests } from './web-red.mjs';

test('failing tests are read from the list reporter, one id per project', () => {
  const out = [
    '  ✓  1 [phone] › tests/flows/chat-list.spec.ts:10:1 › lists chats (2.1s)',
    '  ✘  2 [phone] › tests/flows/chat-scroll.spec.ts:28:1 › keeps the layout (5.0s)',
    '\x1b[31m  ✘  3 [laptop] › flows/chat-scroll.spec.ts:72:1 › reads older messages (4.0s)\x1b[39m',
    '  ✘  4 [phone] › tests/flows/chat-scroll.spec.ts:28:1 › keeps the layout (retry #1)',
  ].join('\n');
  assert.deepEqual(failingTests(out), ['flows/chat-scroll.spec.ts:28:1@phone', 'flows/chat-scroll.spec.ts:72:1@laptop']);
});
