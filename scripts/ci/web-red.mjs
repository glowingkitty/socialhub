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
