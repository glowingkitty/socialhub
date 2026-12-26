import assert from 'node:assert/strict';
import test from 'node:test';
import { realRun, repaired, verdict, webPassed } from './finished-parts.mjs';

const [mine, theirs] = ['a'.repeat(40), 'b'.repeat(40)];
const line = (mark, project, title, n = 1) => `  ${mark}  ${n} [${project}] › tests/real/x.spec.ts:9:1 › ${title} (1.2m)\n`;
const failure = (project, title, words) => `  1) [${project}] › tests/real/x.spec.ts:9:1 › ${title} ───\n\n    Error: ${words}\n\n`;
const log = (commit, { red = 0, green = 0, words = 'chat not found', project = 'phone', title = 'photo' } = {}) => [...Array(green)].map(() => line('✓', project, title)).join('')
  + [...Array(red)].map(() => line('✘', project, title)).join('') + [...Array(red)].map(() => failure(project, title, words)).join('')
  + `  ${red} failed\n  ${green} passed (3m)\nReal-backend e2e: ${green} passed, ${red} failed.\n\nE2B web-core ${red ? 'failed(1)' : 'passed'} ${commit.slice(0, 12)} 9m00s\n`;

test('only a finished run of the right commit with all its results counts', () => {
  assert.deepEqual(realRun(log(mine, { red: 1, green: 2 }), mine).red, ['tests/real/x.spec.ts › photo']);
  assert.throws(() => realRun(log(theirs, { green: 2 }), mine), /no single finished/);
  assert.throws(() => realRun(log(mine, { green: 2 }).replace(/E2B web-core.*/, ''), mine), /no single finished/);
  assert.throws(() => realRun(log(mine, { red: 1, green: 2 }).replace('failed(1)', 'failed(124)'), mine), /no single finished/);
  assert.throws(() => realRun(log(mine, { green: 2 }).replace('✓', '?'), mine), /not complete/);
  const web = (n, bad = '') => `CI Tier 1 web runs 40 specs in 2 parallel sandboxes\n${`E2B tier1-web passed ${mine.slice(0, 12)} 8m\n`.repeat(n)}${bad}`;
  const ask = { revision: mine, specs: 40, shards: 2 };
  assert.equal(webPassed(web(2), ask), true);
  assert.equal(webPassed(web(1), ask), false);
  assert.equal(webPassed(web(2, `E2B tier1-web failed(1) ${mine.slice(0, 12)} 8m\n`), ask), false);
  assert.equal(webPassed(web(2), { ...ask, specs: 41 }), false);
});

test('a red test with a written cause does not block only while live is red with the same error at least as often', () => {
  const entry = { error: ['chat not found'], cause: 'c', proof: 'p', fix: 'f', owner: 'o', due: '2026-12-29' };
  const now = new Date('2026-12-26T18:00:00Z');
  const go = (here, live, more = {}) => verdict({ title: 'tests/real/x.spec.ts › photo', entry, now, here: here.map((one) => realRun(log(mine, one), mine)), live: live.map((one) => realRun(log(theirs, one), theirs)), ...more });
  const [one, none] = [{ red: 1, green: 23 }, { green: 24 }];
  assert.equal(go([one], [one]).blocks, false);
  assert.equal(go([one], [{ ...one, project: 'chromium' }]).blocks, false, 'every window size counts, on both sides');
  assert.match(go([one], [none]).why, /live is not red/);
  assert.match(go([{ red: 2, green: 22 }], [one]).why, /more often/);
  assert.match(go([one, { ...one, words: 'private photo visible' }], [{ red: 2, green: 22 }]).why, /another error/);
  assert.match(go([one], [{ ...one, words: 'something else' }]).why, /live is not red with this error/);
  assert.match(go([{ red: 1, green: 3 }], [one]).why, /too few/);
  assert.match(go([one], [one], { entry: undefined }).why, /not written down/);
  assert.match(go([one], [one], { entry: { ...entry, owner: '' } }).why, /not complete/);
  assert.match(go([one], [one], { entry: { ...entry, proof: '' } }).why, /not proven/);
  const open = { ...entry, cause: 'open', fix: '', proof: '', open: { commit: mine, receipt: '0123456789abcdef' } };
  assert.equal(go([one], [one], { entry: open, revision: mine }).blocks, false, 'an open cause, allowed by the owner for this commit');
  assert.equal(go([one], [one], { entry: open, revision: theirs }).blocks, true, 'not for another commit');
  assert.equal(go([one], [one], { entry: open }).blocks, true);
  assert.equal(go([one], [one], { entry: { ...open, open: { commit: mine } }, revision: mine }).blocks, true, 'not without a receipt');
  assert.match(go([one], [none], { entry: open, revision: mine }).why, /live is not red/);
  assert.match(go([{ red: 2, green: 22 }], [one], { entry: open, revision: mine }).why, /more often/);
  assert.match(go([{ ...one, words: 'private photo visible' }], [one], { entry: open, revision: mine }).why, /another error/);
  assert.match(go([one], [one], { now: new Date('2026-12-30T00:00:00Z') }).why, /overdue/);
});

test('after a repair only the repaired file runs again, and only once its test is green in enough repeats', () => {
  const [red, file] = [['tests/real/x.spec.ts › photo'], 'frontend/tests/real/x.spec.ts'];
  const go = (one, changed = [file], names = red) => repaired({ red: names, changed, repeats: [realRun(log(mine, one), mine)] });
  assert.deepEqual(go({ green: 24 }), ['tests/real/x.spec.ts']);
  assert.throws(() => go({ green: 23, red: 1 }), /1 of 24 red/);
  assert.throws(() => go({ green: 5 }), /0 of 5 red/);
  assert.throws(() => go({ green: 24, title: 'renamed' }), /0 of 0 red/);
  assert.throws(() => go({ green: 24 }, [file, 'frontend/src/lib/share-intake.ts']), /Not only .*share-intake/);
  assert.throws(() => go({ green: 24 }, []), /nothing changed/);
  assert.throws(() => go({ green: 24 }, [file], []), /Not only/);
});
