export const appleBaselineMain = '4879de0e9a2cfb3a231b50b76313511e7f4ded11';
const uiArea = /^apple-(?:iphone(?:-mini|-promax)?|ipad|macos|watch)$/;
const assertion = /\b(?:XCTAssert\w* failed|Failed to tap|Failed to synthesize event|Failed to get matching snapshot)\b/i;
const unsafe = /crash|timed? out|timeout|fatal error|lost connection|failed to launch|terminated unexpectedly|signal \d/i;
const fingerprint = ({ area, id, message }) => JSON.stringify([area, id, message]);

function eligible(test) {
  return uiArea.test(test.area) && /\/test\w+/.test(test.id)
    && assertion.test(test.message) && !unsafe.test(test.message);
}

export function makeAppleBaseline(summary, runId) {
  if (summary.source_sha !== appleBaselineMain || !Number.isSafeInteger(runId)) {
    throw new Error('Apple baseline needs an exact historical main report and run ID');
  }
  return {
    main: appleBaselineMain, run_id: runId,
    tests: summary.failed_tests.filter(eligible).map((test) => ({
      ...test, reason: 'The same Apple UI assertion failed on the exact historical main revision.',
    })),
  };
}

export function evaluateApple(summary, baseline) {
  const known = new Map((baseline?.main === appleBaselineMain ? baseline.tests : [])
    .filter(eligible).map((failure) => [fingerprint(failure), failure.reason]));
  const accepted = [];
  const blocked = [];
  for (const test of summary.failed_tests) {
    const reason = eligible(test) && known.get(fingerprint(test));
    if (reason) accepted.push({ ...test, reason });
    else blocked.push(test);
  }
  return { accepted, blocked };
}
