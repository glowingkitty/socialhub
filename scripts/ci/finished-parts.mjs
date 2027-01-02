// The web and real-server results of a finished round of exactly this commit, read from its log, so that a red test is judged
// without a new round (Marco, 26 Dec 2026, receipts 343c2c2cb5b42e99 "only the red test is repeated, on the release and on
// live" and 03adcf7380e4792c: a sensitive test with a written cause does not block while live is red at least as often).
// Only finished runs count: the closing line of scripts/e2b.sh with the commit, and as many results as it announces.
import { readFileSync } from 'node:fs';
import { errorsOf } from './flaky.mjs';

const plain = (text) => text.replace(/\x1b\[[0-9;]*m/g, '').replace(/\r/g, '');
const closing = (text, suite) => [...text.matchAll(new RegExp(`^E2B ${suite} (passed|failed\\((\\d+)\\)) ([0-9a-f]{12}) `, 'gm'))]
  .map(([, state, code, commit]) => ({ code: state === 'passed' ? 0 : Number(code), commit }));
const row = /^\s*(✓|✘|-)\s+\d+\s+\[([\w-]+)\]\s+›\s+(tests\/real\/[\w.-]+\.spec\.ts):\d+:\d+\s+›\s+(.*?)(?:\s+\(repeat[^)]*\))?(?:\s+\(\d[\d.]*(?:ms|s|m|h)\))?\s*$/u;
const rows = (text) => text.split('\n').map((line) => line.match(row)).filter(Boolean)
  .map(([, mark, project, file, title]) => ({ mark, project, file, title: `${file} › ${title}` }));

/** Whether every web part of the round passed: as many machines as it announced for the same number of specs. */
export function webPassed(log, { revision, specs, shards }) {
  const text = plain(log);
  const parts = closing(text, 'tier1-web').filter(({ commit }) => revision.startsWith(commit));
  return text.includes(shards > 1 ? `Tier 1 web runs ${specs} specs in ${shards} parallel sandboxes\n` : 'Tier 1 ')
    && parts.length === shards && parts.every(({ code }) => code === 0);
}

/** One finished real-server run of `revision`: its rows. Throws when it did not finish, ran another commit, or lost results. */
export function realRun(log, revision, name = 'the log') {
  const text = plain(log);
  const own = closing(text, 'web-core').filter(({ commit }) => revision.startsWith(commit));
  if (own.length !== 1 || ![0, 1].includes(own[0].code)) throw new Error(`${name}: no single finished real-server run of ${revision.slice(0, 12)}`);
  const found = rows(text);
  const [passed, failed] = ['✓', '✘'].map((mark) => found.filter((entry) => entry.mark === mark).length);
  if (!text.includes(`Real-backend e2e: ${passed} passed, ${failed} failed.`) || (own[0].code === 1) !== (failed > 0)) {
    throw new Error(`${name}: its results are not complete`);
  }
  return { text, found, red: [...new Set(found.filter(({ mark }) => mark === '✘').map(({ title }) => title))] };
}

/**
 * The verdict on a red test: `here` and `live` are finished runs of the candidate and of the live version, the first runs of both
 * included. Counted per test in all window sizes, alike on both sides. It does not block only if its cause is written down
 * (entry: error, cause, proof, fix, owner, due), every red run has that error, and live is red at least as often.
 * An open cause passes only for the one commit the owner allowed (entry.open: commit, receipt); every other condition stays.
 */
export function verdict({ title, here, live, entry, revision, now = new Date(), least = 20 }) {
  const count = (runs) => {
    const all = runs.flatMap(({ found }) => found.filter((one) => one.title === title && one.mark !== '-'));
    const errors = runs.flatMap(({ text }) => [...errorsOf(text)].filter(([id]) => id.replace(/ \[[\w-]+\]$/, '') === title).flatMap(([, texts]) => texts));
    return { total: all.length, red: all.filter(({ mark }) => mark === '✘').length,
      same: errors.filter((text) => entry?.error?.length && entry.error.every((words) => text.includes(words))).length };
  };
  const [a, b] = [count(here), count(live)];
  const says = `candidate ${a.red} of ${a.total} red, live ${b.red} of ${b.total} red`;
  const open = entry?.cause === 'open' && /^[0-9a-f]{40}$/.test(entry.open?.commit ?? '') && entry.open.commit === revision && /^[0-9a-f]{16}$/.test(entry.open.receipt ?? '');
  const no = !entry ? 'its cause is not written down'
    : ['cause', 'owner', 'due', ...(open ? [] : ['fix'])].some((field) => !entry[field]) || !entry.error?.length ? 'its written cause is not complete'
      : !open && !entry.proof ? 'its written cause is not proven yet'
      : entry.due < now.toISOString().slice(0, 10) ? 'its repair is overdue'
        : Math.min(a.total, b.total) < least ? `too few repeats, at least ${least} on both sides`
          : a.same !== a.red ? 'the candidate is also red with another error'
            : !b.same ? 'live is not red with this error'
              : a.red * b.total > b.same * a.total ? 'the candidate is red more often than live' : null;
  return no ? { blocks: true, why: `${no} (${says})` }
    : { blocks: false, why: `live has it too, ${says}, all with the written error; cause: ${entry.cause}; ${open ? `allowed for this commit only, receipt ${entry.open.receipt}` : `fix: ${entry.fix}`}; owner ${entry.owner}, repair by ${entry.due}` };
}

/**
 * The candidate is the finished round's commit plus the repair of its red real-server tests, and nothing else: the files that
 * have to run again. `changed`: every file that differs. `repeats`: finished runs of the candidate itself, in which each
 * formerly red test, under its old name, was green at least `least` times and never red. Throws otherwise.
 */
export function repaired({ red, changed, repeats, least = 20 }) {
  const files = [...new Set(red.map((title) => title.split(' › ')[0]))];
  const other = changed.filter((file) => !files.includes(file.replace(/^frontend\//, '')));
  if (!red.length || !changed.length || other.length) throw new Error(`Not only the red tests were repaired: ${other.join(', ') || 'nothing changed'}`);
  for (const title of red) {
    const all = repeats.flatMap(({ found }) => found.filter((one) => one.title === title && one.mark !== '-'));
    const bad = all.filter(({ mark }) => mark !== '✓').length;
    if (bad || all.length < least) throw new Error(`The repaired test needs ${least} green repeats and no red one: ${title}: ${bad} of ${all.length} red`);
  }
  return files;
}

/** `files`: comma-separated logs. */
export const runsIn = (files, revision) => files.split(',').filter(Boolean).map((file) => realRun(readFileSync(file, 'utf8'), revision, file));
