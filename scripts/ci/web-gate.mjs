const browser = new Set(['playwright', 'motion', 'web-core']);
const fingerprint = (suite, id, message) => JSON.stringify([suite, id, message]);

export function evaluateE2B(checks, expected, policy, now = new Date()) {
  const allowed = new Map();
  if (policy && now < new Date(policy.expires)) {
    for (const [suite, id, message, reason] of policy.tests) {
      if (browser.has(suite) && id && message && policy.reasons[reason]) {
        allowed.set(fingerprint(suite, id, message), policy.reasons[reason]);
      }
    }
  }
  const result = { problems: [], failures: [], blocked: [], accepted: [], flaky: [] };
  for (const name of expected) {
    const matches = checks.filter((check) => check.name === name);
    if (matches.length !== 1 || matches[0].kind !== 'test') {
      result.problems.push(`Missing or incomplete E2B job: ${name}`);
      continue;
    }
    const { suite, counts, rc, tests, flakies, incomplete } = matches[0];
    const area = `e2b-${suite}`;
    result.flaky.push(...flakies.map(({ id, error }) => ({ area, id, message: error })));
    if (rc === 0 && !incomplete && !flakies.length && !tests.length
      && !counts?.failed && !counts?.flaky && (!browser.has(suite) || counts?.passed > 0)) continue;

    const completeBrowserResult = browser.has(suite) && rc === 1 && !incomplete
      && counts?.failed > 0 && counts.failed === tests.length && (counts.flaky ?? 0) === flakies.length;
    for (const { id, error } of tests) {
      const failure = { area, id, message: error };
      result.failures.push(failure);
      const reason = completeBrowserResult && allowed.get(fingerprint(suite, id, error));
      if (reason) result.accepted.push({ ...failure, reason });
      else result.blocked.push(failure);
    }
    if (!completeBrowserResult) result.problems.push(`E2B ${name} did not complete successfully`);
  }
  return result;
}
