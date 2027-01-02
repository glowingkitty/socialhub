import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { everFailed, exceptionFor, failures, greenSpecs, judge, onlyAddsTexts, readRun, validate, repeatWebReds } from './release-red.mjs';

const row = (mark, title, file = 'calls.spec.ts', project = 'chromium') => `  ${mark}   4 [${project}] › tests/real/${file}:40:1 › ${title} (38.1s)`;
const run = (rows, code) => readRun({ code, text: [...rows,
  ...['failed', 'passed'].map((word) => [rows.filter((r) => r.includes(word === 'passed' ? '✓' : '✘')).length, word])
    .filter(([n]) => n).map(([n, word]) => `  ${n} ${word}${word === 'passed' ? ' (3.2m)' : ''}`)].join('\n') });
const entry = (title, more = {}) => ({ id: `calls.spec.ts › ${title} [chromium]`, area: 'other', cause: 'unknown', owner: 'chat', status: 'open', ...more });
const fixed = 'a'.repeat(40);
const verdict = (release, main, tests, contains = () => false, core = { web: [] }) => judge({ release, main, list: { tests }, core, contains });

test('results are read per test and browser; counts must match', () => {
  const read = run([row('✓', 'rings'), `\x1b[31m${row('✘', 'video › both ways')}\x1b[39m`], 1);
  assert.equal(read.complete, true);
  assert.deepEqual(failures([read]), ['calls.spec.ts › video › both ways [chromium]']);
  assert.equal(readRun({ code: 1, text: `${row('✘', 'rings')}\n  2 failed\n` }).complete, false, 'a failure line is missing');
  assert.equal(readRun({ code: 1, text: `${row('✘', 'rings')}\n  1 failed\n  3 did not run\n` }).complete, false);
  assert.equal(readRun({ code: 124, text: `${row('✓', 'rings')}\n  1 passed (3.2m)\n` }).complete, false);
  assert.equal(readRun({ code: 1, text: 'error: could not compile' }).complete, false);
  assert.equal(readRun({ code: 0, text: '' }).complete, false);
});

test('a listed test that is broken on main too is excused; the same test green on main blocks', () => {
  const red = run([row('✘', 'video'), row('✓', 'rings')], 1);
  const result = verdict([red], [red], [entry('video')]);
  assert.equal(result.ok, true);
  assert.deepEqual(result.excused.map((e) => e.id), ['calls.spec.ts › video [chromium]']);
  const green = run([row('✓', 'video'), row('✓', 'rings')], 0);
  assert.deepEqual(verdict([red], [green], [entry('video')]).blocked.map((b) => b.new), [true]);
  assert.equal(verdict([red], [run([row('✓', 'rings')], 0)], [entry('video')]).ok, false, 'no result on main');
  assert.equal(verdict([red], [red], []).ok, false, 'not on the list');
  assert.equal(verdict([green], [], []).ok, true, 'a green release needs no comparison');
});

test('payments, login and privacy always block, and so does a fixed test', () => {
  const red = run([row('✘', 'video')], 1);
  for (const area of ['payments', 'login', 'privacy', undefined]) assert.equal(verdict([red], [red], [entry('video', { area })]).ok, false, String(area));
  const core = { web: [{ id: 'frontend/tests/real/calls.spec.ts › vid' }] };
  assert.equal(verdict([red], [red], [entry('video')], undefined, core).ok, false, 'core flow');
  const listed = [entry('video', { status: 'fixed', fixed_in: fixed })];
  assert.equal(verdict([red], [red], listed, () => true).ok, false, 'the release contains the fix');
  assert.equal(verdict([red], [red], listed, () => false).ok, true, 'the release is older than the fix');
});

test('a repeat counts as failed when any of its runs failed', () => {
  assert.deepEqual([...everFailed(`${row('✘', 'video')}\n${row('✓', 'video')}\n${row('✓', 'rings')}`)], ['calls.spec.ts › video [chromium]']);
});

test('an incomplete run on either side blocks', () => {
  const red = run([row('✘', 'video')], 1);
  const lost = readRun({ code: 124, text: row('✘', 'video') });
  assert.equal(verdict([red, lost], [red], [entry('video')]).ok, false);
  assert.equal(verdict([red], [red, lost], [entry('video')]).ok, false);
});

test('the list only gets shorter and a fix cannot be taken back', () => {
  const base = { tests: [entry('a'), entry('b', { status: 'fixed', fixed_in: fixed }), entry('c', { area: 'privacy' })] };
  assert.deepEqual(validate({ tests: [entry('a')] }, base), []);
  assert.equal(validate({ tests: [entry('new')] }, base).length, 1);
  assert.equal(validate({ tests: [entry('b')] }, base).length, 1);
  assert.equal(validate({ tests: [entry('c')] }, base).length, 1);
  assert.equal(validate({ tests: [entry('a', { status: 'fixed' })] }, base).length, 1);
  assert.deepEqual(validate(JSON.parse(readFileSync('tests/release-excused.json', 'utf8'))), []);
});

test("Marco's exception covers one exact release and main, and never a new failure", () => {
  const all = JSON.parse(readFileSync('tests/release-exceptions.json', 'utf8'));
  for (const { release, main } of all.releases) {
    assert.equal(exceptionFor(all, release, main).release, release);
    assert.equal(exceptionFor(all, release, fixed), null);
    assert.equal(exceptionFor(all, fixed, main), null);
  }
  const bad = { releases: [{ ...all.releases[0], files: ['frontend/src/app.ts'] }] };
  assert.throws(() => exceptionFor(bad, bad.releases[0].release, bad.releases[0].main), /bad entry/);
  const exception = all.releases[0];
  const red = run([row('✘', 'video')], 1), green = run([row('✓', 'video')], 0);
  const id = 'calls.spec.ts › video [chromium]';
  const check = (release, main, tests, more = {}) => judge({ release, main, list: { tests }, core: { web: [{ id: 'frontend/tests/real/calls.spec.ts › vid' }] }, contains: () => false, exception, ...more });
  assert.equal(check([red], [red], [entry('video', { area: 'privacy' })]).ok, true, 'privacy and core, broken on main');
  assert.deepEqual(check([red], [red], []).excused.map((e) => e.id), [id], 'not listed, still reported');
  assert.equal(check([red], [green], [entry('video')]).ok, false, 'new');
  assert.equal(check([red], [green], [], { mainAlso: new Set([id]) }).ok, true, 'main failed it in a repeat');
  assert.equal(check([red], [green], [], { mainAlso: new Set(['other']) }).ok, false);
  assert.equal(check([red], [red], [entry('video', { status: 'fixed', fixed_in: fixed })], { contains: () => true }).ok, false, 'the release contains the fix');
  assert.equal(check([red], [readRun({ code: 124, text: row('✘', 'video') })], []).ok, false, 'main gave no complete result');
});

test('an app text file may only gain texts', () => {
  const catalog = (strings, version = '1.0') => JSON.stringify({ sourceLanguage: 'en', strings, version });
  const x = 'apple/Localizable.xcstrings', swift = 'apple/L10n/Strings.generated.swift';
  assert.equal(onlyAddsTexts(x, catalog({ a: { v: 1 } }), catalog({ b: { v: 2 }, a: { v: 1 } })), true);
  assert.equal(onlyAddsTexts(x, catalog({ a: { v: 1 } }), catalog({ a: { v: 2 } })), false, 'changed');
  assert.equal(onlyAddsTexts(x, catalog({ a: { v: 1 } }), catalog({ b: { v: 1 } })), false, 'removed');
  assert.equal(onlyAddsTexts(x, catalog({}), catalog({}, '1.1')), false);
  assert.equal(onlyAddsTexts(swift, 'a\nb\n', 'a\nnew\nb\n'), true);
  assert.equal(onlyAddsTexts(swift, 'a\nb\n', 'a\nB\n'), false);
  assert.equal(onlyAddsTexts('apple/App.swift', 'a', 'a\nb'), false, 'no other app file');
});

test('only specs without any failure in a complete run count as passed', () => {
  const rows = [row('✓', 'a'), row('✘', 'b'), row('✓', 'c', 'login.spec.ts'), row('-', 'd', 'billing.spec.ts')];
  assert.deepEqual(greenSpecs(run(rows, 1)), ['login', 'billing']);
  assert.deepEqual(greenSpecs(readRun({ code: 124, text: rows.join('\n') })), []);
});

test('web release: a red real-server test is repeated on both versions; unreliable passes, sensitive and worse block', async () => {
  const one = (id, why = 'only on the release (main: passed)', isNew = true) => ({ id: `${id}.spec.ts › works [chromium]`, why, new: isNew });
  const machine = (id, bad) => ({ text: [0, 1].map(() => `  ${bad ? '✘' : '✓'}  1 [chromium] › tests/real/${id}.spec.ts:3:1 › works (9.0s)`).join('\n') });
  const facts = { list: { tests: [] }, sensitive: (id) => id.includes('login'), unstable: { tests: [] }, ownerOf: () => 'chat' };
  const go = async (blocked, reds) => {
    const verdict = { ok: false, problems: [], blocked, excused: [] };
    const asked = [];
    const unstable = await repeatWebReds({ verdict, ...facts, repeat: async (side, ids) => { asked.push(ids); return [1, 2, 3].map(() => ({ text: ids.map((id) => machine(id.split('/').at(-1).split('.')[0], reds(side, id)).text).join('\n') })); } });
    return { verdict, unstable, asked };
  };
  const green = await go([one('events')], () => false);
  assert.deepEqual([green.verdict.ok, green.unstable.map(({ id }) => id), green.verdict.excused[0].owner], [true, ['tests/real/events.spec.ts › works [chromium]'], 'chat']);
  assert.match(green.unstable[0].why, /release 0 of 6 red, live 0 of 6 red/);
  assert.equal((await go([one('login')], () => false)).verdict.ok, false, 'sign-in');
  assert.equal((await go([one('events')], (side) => side === 'release')).verdict.ok, false, 'worse than live');
  const both = await go([one('events', 'not on tests/release-excused.json', false)], () => true);
  assert.deepEqual([both.verdict.ok, both.unstable], [true, []], 'red on live too');
  const fixed = await go([one('events', 'payments: always blocks', false)], () => false);
  assert.deepEqual([fixed.verdict.ok, fixed.asked], [false, []]);
});
