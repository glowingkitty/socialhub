// Failing Playwright tests from list-reporter output, as file:line:column ids with the project
// ("[phone] › tests/flows/chat-scroll.spec.ts:28:1" -> "flows/chat-scroll.spec.ts:28:1@phone").
const line = /(?:✘|×)\s+\d+\s+(?:\[([\w-]+)\]\s+›\s+)?((?:[\w.-]+\/)*[\w.-]+\.spec\.ts):(\d+):(\d+)/u;

export function failingTests(text) {
  const ids = new Set();
  for (const row of text.split('\n')) {
    const match = row.replace(/\x1b\[[0-9;]*m/g, '').match(line);
    if (match) ids.add(`${match[2].replace(/^tests\//, '')}:${match[3]}:${match[4]}@${match[1] ?? ''}`);
  }
  return [...ids];
}

/**
 * Judge finished E2B browser runs against the base (owner, 23 Dec 2026: a test already red on dev never
 * blocks a change that did not cause it). `rerun(specs)` runs the failing tests' files on the base.
 * Only exit code 1 (Playwright finished with failures) is comparable, on both sides: a timeout, a lost
 * sandbox or a failed build leaves tests unrun and always blocks.
 */
export async function verdict(runs, specs, rerun, note = () => {}) {
  const failed = runs.filter((run) => run.code !== 0);
  if (!failed.length) return { code: 0, red: [] };
  const code = failed[0].code;
  if (failed.some((run) => run.code !== 1 || !failingTests(run.text).length)) return { code, red: [] };
  const tests = [...new Set(failed.flatMap((run) => failingTests(run.text)))];
  const files = [...new Set(tests.map((id) => id.split(':')[0]))];
  const affected = specs.filter((spec) => files.some((file) => spec.endsWith(file)));
  if (!affected.length) return { code, red: [] };
  note(tests);
  // A lost sandbox or connection says nothing about the base, so it runs again, up to twice (24 Dec: a
  // connection reset after 2 min blocked a candidate). A finished base run is never repeated: a test
  // that passes there blocks.
  const noResult = (run) => ![0, 1].includes(run.code) || (run.code === 1 && !failingTests(run.text).length);
  let base = await rerun(affected);
  for (let n = 0; n < 2 && noResult(base); n++) base = await rerun(affected);
  const red = new Set(base.code === 1 ? failingTests(base.text) : []);
  return tests.every((id) => red.has(id)) ? { code: 0, red: tests } : { code, red: [] };
}

const titled = /(?:✘|×)\s+\d+\s+\[([\w-]+)\]\s+›\s+((?:[\w.-]+\/)*[\w.-]+\.spec\.ts):\d+:\d+\s+›\s+(.+?)\s+\([\d.]+(?:ms|s|m|h)\)\s*$/u;

/**
 * The failing tests of a finished Playwright run under their full-run ids ("frontend/tests/x.spec.ts ›
 * title [project]"), or null when the run gave no result: a lost sandbox, timeout or failed build is
 * no evidence that any test failed (24 Dec: such runs blamed a payment fix for tests it never broke).
 */
export function failingIds({ code, text }) {
  if (code === 0) return [];
  const rows = text.split('\n').map((row) => row.replace(/\x1b\[[0-9;]*m/g, '').match(titled)).filter(Boolean);
  if (code !== 1 || !rows.length) return null;
  return [...new Set(rows.map(([, project, file, title]) => `frontend/${file} › ${title} [${project}]`))];
}
