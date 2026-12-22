const browser = new Set(['playwright', 'motion', 'web-core']);

// `quarantined(failure)` returns the quarantine entry of a known failing test (scripts/ci/quarantine.mjs)
// or null. Quarantined failures stay in the report; incomplete or interrupted suites always block.
export function evaluateE2B(checks, expected, quarantined = () => null) {
  const result = { problems: [], failures: [], blocked: [], accepted: [], flaky: [] };
  for (const name of expected) {
    const matches = checks.filter((check) => check.name === name);
    if (matches.length !== 1 || matches[0].kind !== 'test') {
      result.problems.push(`Missing or incomplete E2B job: ${name}`);
      continue;
    }
    const { suite, counts, rc, tests, flakies, incomplete } = matches[0];
    const area = `e2b-${suite}`;
    for (const { id, error } of flakies) {
      const flaky = { area, id, message: error };
      if (quarantined(flaky)) result.accepted.push({ ...flaky, reason: 'quarantined (flaky)' });
      else result.flaky.push(flaky);
    }
    if (rc === 0 && !incomplete && !flakies.length && !tests.length
      && !counts?.failed && !counts?.flaky && (!browser.has(suite) || counts?.passed > 0)) continue;

    const completeResult = rc === 1 && !incomplete && counts?.failed > 0
      && counts.failed === tests.length && (counts.flaky ?? 0) === flakies.length;
    for (const { id, error } of tests) {
      const failure = { area, id, message: error };
      result.failures.push(failure);
      const entry = completeResult && quarantined(failure);
      if (entry) result.accepted.push({ ...failure, reason: `quarantined (${entry.class}, ${entry.area}, until ${entry.deadline})` });
      else result.blocked.push(failure);
    }
    if (!completeResult) result.problems.push(`E2B ${name} did not complete successfully`);
  }
  return result;
}
