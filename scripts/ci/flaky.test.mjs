import assert from 'node:assert/strict';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { chance, changeList, counts, finished, groups, isOverdue, noted, readList, repaired, report, selection, decide, errorsOf, explanation } from './flaky.mjs';

test('repeats are counted per test and project', () => {
  const text = ['  ✓  1 [phone] › tests/flows/a.spec.ts:3:1 › group › opens (1.0s)', '\x1b[31m  ✘  2 [phone] › tests/flows/a.spec.ts:3:1 › group › opens (30.1s)\x1b[39m', '  ✘  3 [laptop] › tests/flows/a.spec.ts:3:1 › group › opens (1.2m)', '  -  4 [phone] › tests/flows/a.spec.ts:9:1 › skipped'].join('\n');
  assert.deepEqual([...counts(text)], [['tests/flows/a.spec.ts › group › opens [phone]', { red: 1, total: 2, at: 'flows/a.spec.ts:3:1' }], ['tests/flows/a.spec.ts › group › opens [laptop]', { red: 1, total: 1, at: 'flows/a.spec.ts:3:1' }]]);
});
test('a machine is finished only with its last line and every test run', () => {
  const end = '=== screen tests finished ===';
  assert.equal(finished({ code: 1, text: end }), true);
  assert.equal(finished({ code: 1, text: 'Downloading' }), false);
  assert.equal(finished({ code: 124, text: end }), false);
  assert.equal(finished({ code: 1, text: `  3 did not run\n${end}` }), false);
});
test('exactly the red tests are selected again', () => {
  assert.deepEqual(selection(['tests/a.spec.ts › g › opens (big) [phone]', 'tests/a.spec.ts › closes [laptop]'], 5),
    ['tests/a.spec.ts', '--project=phone', '--project=laptop', '--grep', 'g opens \\(big\\)|closes', '--repeat-each=5']);
});
test('clearly more often red is told from bad luck', () => {
  assert.ok(chance({ red: 15, total: 20 }, { red: 5, total: 20 }) < 0.05);
  assert.ok(chance({ red: 7, total: 20 }, { red: 5, total: 20 }) > 0.05);
  assert.ok(chance({ red: 32, total: 40 }, { red: 32, total: 40 }) > 0.5);
});
test('the repair list never empties itself, and being red again buys no time', () => {
  const list = { tests: [] };
  const now = new Date('2026-12-26T12:00:00Z');
  const entry = noted(list, { id: 'x', why: 'w', release: 'r1', owner: 'chat', now });
  assert.deepEqual([entry.since, entry.due, entry.owner], ['2026-12-26', '2026-12-29', 'chat']);
  noted(list, { id: 'x', why: 'w', release: 'r2', owner: 'chat', now: new Date('2026-12-28T12:00:00Z') });
  assert.deepEqual([list.tests.length, list.tests[0].due, list.tests[0].seen], [1, '2026-12-29', ['r1', 'r2']]);
  assert.equal(isOverdue(list, 'x', new Date('2026-12-29T12:00:00Z')), false);
  assert.equal(isOverdue(list, 'x', new Date('2026-12-30T12:00:00Z')), true);
  assert.match(report(list, new Date('2026-12-30T12:00:00Z')).join(), /OVERDUE 2026-12-29, owner chat: x/);
  assert.throws(() => repaired(list, 'x', 'c', { landed: false, files: ['frontend/a.ts'] }), /not on dev or main/);
  assert.throws(() => repaired(list, 'x', 'c', { landed: true, files: ['docs/a.md'] }), /changed nothing/);
  repaired(list, 'x', 'c', { landed: true, files: ['frontend/a.ts'], now });
  assert.deepEqual([list.tests.length, list.tests[0].status, isOverdue(list, 'x', new Date('2027-01-30T12:00:00Z'))], [1, 'repaired', false]);
});
test('releases checked at the same time do not lose each other’s entries', async () => {
  const file = join(mkdtempSync(join(tmpdir(), 'list-')), 'list.json');
  await Promise.all(['a', 'b', 'c'].map((id) => changeList((list) => noted(list, { id, why: 'w', release: 'r', owner: 'chat' }), file)));
  assert.deepEqual(readList(file).tests.map(({ id }) => id).sort(), ['a', 'b', 'c']);
});
test('a red test in two screen sizes is repeated on one machine only', () => {
  const ids = Array.from({ length: 30 }, (_, n) => [`tests/a.spec.ts › t${n} [phone]`, `tests/a.spec.ts › t${n} [laptop]`]).flat();
  const made = groups(ids);
  assert.equal(made.length, 12);
  assert.deepEqual(made.flat().sort(), [...ids].sort());
  const titles = made.map((some) => new Set(some.map((id) => id.replace(/ \[.*/, ''))));
  assert.equal(titles.reduce((sum, set) => sum + set.size, 0), 30, 'no title on two machines');
  assert.deepEqual(groups([]), []);
});

test('an explained red run of a sensitive test does not block; anything else about it does', () => {
  const id = 'tests/real/chat-files.spec.ts › a PDF arrives [chromium]';
  const entry = { id, error: ['toBeHidden() failed'], cause: 'known cause', fix: 'abc', owner: 'chat', due: '2026-12-29' };
  const block = (n, message) => `  ${n}) [chromium] › tests/real/chat-files.spec.ts:35:1 › a PDF arrives ─────\n\n    Error: expect(locator).${message} failed\n\n`;
  const log = (...messages) => `${messages.map((message, n) => block(n + 1, message)).join('')}  ${messages.length} failed\n`;
  assert.equal(errorsOf(log('toBeHidden()', 'toBeVisible()')).get(id).length, 2);
  const now = new Date('2026-12-26T12:00:00Z');
  const go = (release, live, { entries = [entry], first = ['toBeHidden()'], at = now } = {}) => decide({ guarded: true, known: undefined, overdue: false, repeats: 6, before: first.length,
    release: { red: release.length, total: 6 }, live: { red: live.length, total: 6 }, explained: explanation(entries, { id, before: [log(...first)], release: [log(...release)], live: [log(...live)], now: at }) });
  const hidden = 'toBeHidden()'; const other = 'toBeVisible()';
  const fine = go([hidden], [hidden, other, other]);
  assert.deepEqual([fine.blocks, fine.kind], [false, 'explained']);
  assert.match(fine.why, /known cause; fix: abc; owner chat, repair by 2026-12-29; with this message: release 1 of 6, live 1 of 6/);
  assert.match(go([other], [hidden, other]).why, /another message/);
  assert.match(go([], [hidden], { first: [other] }).why, /another message/, 'the first run counts too');
  assert.match(go([hidden], [other, other]).why, /live is not red with this message/);
  assert.match(go([hidden, hidden], [hidden, other]).why, /more often than live/);
  assert.match(go([hidden], [hidden], { at: new Date('2026-12-30T12:00:00Z') }).why, /overdue/);
  assert.equal(go([hidden], [hidden], { entries: [] }).kind, 'sensitive', 'unexplained');
  assert.throws(() => go([hidden], [hidden], { entries: [{ ...entry, owner: '' }] }), /without owner/);
  assert.throws(() => go([hidden], [hidden], { entries: [{ ...entry, error: [] }] }), /without its error message/);
});
