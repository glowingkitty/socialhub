import assert from 'node:assert/strict';
import test from 'node:test';
import { failingIds, failingTests, verdict } from './web-red.mjs';

test('failing tests are read from the list reporter, one id per project', () => {
  const out = [
    '  ✓  1 [phone] › tests/flows/chat-list.spec.ts:10:1 › lists chats (2.1s)',
    '  ✘  2 [phone] › tests/flows/chat-scroll.spec.ts:28:1 › keeps the layout (5.0s)',
    '\x1b[31m  ✘  3 [laptop] › flows/chat-scroll.spec.ts:72:1 › reads older messages (4.0s)\x1b[39m',
    '  ✘  4 [phone] › tests/flows/chat-scroll.spec.ts:28:1 › keeps the layout (retry #1)',
  ].join('\n');
  assert.deepEqual(failingTests(out), ['flows/chat-scroll.spec.ts:28:1@phone', 'flows/chat-scroll.spec.ts:72:1@laptop']);
});

const row = (file, project = 'chromium') => `  ✘   40 [${project}] › tests/real/${file}:40:1 › title (38.1s)\n`;
const specs = ['tests/real/chat-receipts.spec.ts', 'tests/real/calls.spec.ts'];

test('real-backend failures that the base has too do not block; any other failure does', async () => {
  const asked = [];
  const base = (text, code = 1) => async (files) => { asked.push(files); return { code, text }; };
  const run = [{ code: 1, text: row('chat-receipts.spec.ts') }];
  assert.deepEqual(await verdict(run, specs, base(row('chat-receipts.spec.ts'))),
    { code: 0, red: ['real/chat-receipts.spec.ts:40:1@chromium'] });
  assert.deepEqual(asked, [['tests/real/chat-receipts.spec.ts']], 'only the failing file runs on the base');
  assert.equal((await verdict(run, specs, base('', 0))).code, 1, 'green on the base blocks');
  assert.equal((await verdict([{ code: 1, text: row('chat-receipts.spec.ts') + row('calls.spec.ts') }], specs, base(row('calls.spec.ts')))).code, 1);
});

test('a timeout, lost sandbox or failed build on either side is never excused', async () => {
  const never = async () => { throw new Error('the base must not run'); };
  assert.equal((await verdict([{ code: 124, text: row('calls.spec.ts') }], specs, never)).code, 124);
  assert.equal((await verdict([{ code: 1, text: 'error: could not compile' }], specs, never)).code, 1);
  const run = [{ code: 1, text: row('calls.spec.ts') }];
  assert.equal((await verdict(run, specs, async () => ({ code: 124, text: row('calls.spec.ts') }))).code, 1);
});

test('a base check without a result runs again; a finished one never does', async () => {
  const run = [{ code: 1, text: row('calls.spec.ts') }];
  const answers = (...list) => { const f = async () => { f.asked++; return list[Math.min(f.asked, list.length) - 1]; }; f.asked = 0; return f; };
  const lost = { code: 1, text: 'connectrpc.errors.ConnectError: connection reset' };
  const red = { code: 1, text: row('calls.spec.ts') };
  const recovered = answers(lost, red);
  assert.equal((await verdict(run, specs, recovered)).code, 0);
  assert.equal(recovered.asked, 2);
  const green = answers({ code: 0, text: '' }, red);
  assert.equal((await verdict(run, specs, green)).code, 1);
  assert.equal(green.asked, 1, 'a test that passes on the base is not tried again');
  const other = answers({ code: 1, text: row('chat-receipts.spec.ts') }, red);
  assert.equal((await verdict(run, specs, other)).code, 1);
  assert.equal(other.asked, 1);
  const gone = answers(lost);
  assert.equal((await verdict(run, specs, gone)).code, 1, 'no evidence after three tries still blocks');
  assert.equal(gone.asked, 3);
});

test('attribution names only the tests that failed, and a lost run names none', () => {
  const text = '  ✘   1 [chromium] › tests/real/post-drafts.spec.ts:54:1 › drafts are encrypted, kept apart (1.2m)\n'
    + '  ✓   2 [chromium] › tests/real/reminders.spec.ts:157:1 › a deleted chat stays gone (9.1s)\n'
    + '  ✘  957 [phone] › tests/flows/reply-reminders.spec.ts:174:3 › iPhone Safari (no Web Push) › settings explain (30.1s)\n';
  assert.deepEqual(failingIds({ code: 1, text }), [
    'frontend/tests/real/post-drafts.spec.ts › drafts are encrypted, kept apart [chromium]',
    'frontend/tests/flows/reply-reminders.spec.ts › iPhone Safari (no Web Push) › settings explain [phone]']);
  assert.deepEqual(failingIds({ code: 0, text: '' }), []);
  assert.equal(failingIds({ code: 124, text }), null);
  assert.equal(failingIds({ code: 1, text: 'RateLimitException' }), null);
});
