// Spec check (PA list in docs/specs/privacy-architecture.md): a requirement marked "done" must
// name a test that exists and is not skipped. A requirement without a passing test is NOT done;
// CI runs the named tests, so a failing test fails CI.
const ROW = /^\|\s*(PA-\d+)\s*\|\s*([^|]+?)\s*\|\s*([^|]*?)\s*\|\s*([^|]+?)\s*\|\s*`([^`]+)`\s*\|\s*$/;
const STATUSES = new Set(['done', 'not done', 'partial']);

/** Problems with the requirement table: [string]. `read(path)` returns file text or null. */
export function checkSpec(text, read) {
  const problems = [];
  const rows = text.split('\n').filter((l) => /^\|\s*PA-/.test(l));
  if (!rows.length) return ['docs/specs/privacy-architecture.md has no PA requirements'];
  const seen = new Set();
  rows.forEach((line, i) => {
    const m = ROW.exec(line);
    if (!m) { problems.push(`unreadable requirement row: ${line.slice(0, 60)}`); return; }
    const [, id, status, , , test] = m;
    if (seen.has(id)) problems.push(`${id} appears twice`);
    seen.add(id);
    if (id !== `PA-${i + 1}`) problems.push(`${id} is out of order (expected PA-${i + 1}); never renumber or delete a requirement`);
    if (!STATUSES.has(status)) problems.push(`${id}: status must be done, partial or not done`);
    if (status !== 'done') return;
    const [file, name] = test.split('::');
    const body = read(file);
    if (body == null) { problems.push(`${id} is marked done but its test ${file} does not exist`); return; }
    if (name && !new RegExp(`\\b${name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\b`).test(body)) {
      problems.push(`${id} is marked done but ${file} has no test named ${name}`);
    }
    const near = name ? body.slice(Math.max(0, body.search(new RegExp(`\\b${name}\\b`)) - 200), body.search(new RegExp(`\\b${name}\\b`)) + 200) : body;
    if (/#\[ignore|\.skip\(|test\.fixme|\bxit\(|todo!\(/.test(near)) problems.push(`${id} is marked done but its test is skipped`);
  });
  return problems;
}
