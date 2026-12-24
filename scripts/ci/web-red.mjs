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
  const base = await rerun(affected);
  const red = new Set(base.code === 1 ? failingTests(base.text) : []);
  return tests.every((id) => red.has(id)) ? { code: 0, red: tests } : { code, red: [] };
}
