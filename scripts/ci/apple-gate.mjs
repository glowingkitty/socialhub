// Apple full-run failures: quarantined UI tests are reported but do not block. Kit and bridge
// smoke tests, core flows and every failure of an unlisted test block, and so does a new flaky test.
export function evaluateApple(summary, quarantined = () => null) {
  const accepted = [];
  const blocked = [];
  for (const test of summary.failed_tests) {
    const entry = quarantined(test);
    if (entry) accepted.push({ ...test, reason: `quarantined (${entry.class}, ${entry.area}, until ${entry.deadline})` });
    else blocked.push(test);
  }
  for (const test of summary.flaky_tests ?? []) {
    if (!quarantined(test)) blocked.push({ ...test, message: `flaky: ${test.message}` });
  }
  return { accepted, blocked };
}
