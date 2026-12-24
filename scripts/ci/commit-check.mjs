// Deterministic commit checks: "a test is part of the change" (owner decision, 22 Dec 2026).
//
//   node scripts/ci/commit-check.mjs pre-commit        identifier contract + quarantine rules
//   node scripts/ci/commit-check.mjs commit-msg FILE   UI change without test change needs Test-Impact:
//
// Identifier contract: a commit may not remove an accessibility identifier, data-testid or English
// UI string from the app while a test still looks for it. Update or delete those tests in the same
// commit. This catches the most common way UI tests went stale in December 2026.
import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { basename } from 'node:path';
import { fileURLToPath } from 'node:url';

const git = (...args) => execFileSync('git', args, { encoding: 'utf8', maxBuffer: 64 << 20 });
const appSource = /^(?:apple\/(?:SocialHub|SocialHubWatch|SocialHubWidgets|SocialHubShare)\/|apple\/SocialHubKit\/Sources\/|frontend\/src\/)/;
const testFile = /^(?:apple\/\w*Tests\/|apple\/SocialHubKit\/Tests\/|frontend\/tests\/|frontend\/src\/.*\.(?:test|spec)\.tsx?$)/;
const testRoots = ['apple/SocialHubUITests', 'apple/SocialHubMacUITests', 'apple/SocialHubWatchUITests', 'apple/SocialHubKit/Tests', 'frontend/tests'];
const englishMessages = /^frontend\/src\/lib\/i18n\/messages\/en\/.*\.json$/;

/** Literals that tests can depend on, from diff lines of app sources. */
export function contractLiterals(diff) {
  const removed = new Set();
  const added = new Set();
  let file = '';
  for (const line of diff.split('\n')) {
    if (line.startsWith('+++ ')) { file = line.slice(6); continue; }
    if (line.startsWith('--- ') || !appSource.test(file) || testFile.test(file)) continue;
    const sign = line[0];
    if (sign !== '+' && sign !== '-') continue;
    const into = sign === '-' ? removed : added;
    for (const match of line.matchAll(/accessibilityIdentifier\(\s*"([^"\\]{3,})"\s*\)/g)) into.add(match[1]);
    for (const match of line.matchAll(/data-testid=(?:"|\{\s*['"`])([^"'`{}$]{3,})/g)) into.add(match[1]);
    if (englishMessages.test(file)) {
      const message = line.match(/^[+-]\s*"[^"]+":\s*"([^"\\{}]{4,})",?\s*$/);
      if (message) into.add(message[1]);
    }
  }
  return [...removed].filter((literal) => !added.has(literal));
}

function stillInApp(literal) {
  try {
    git('grep', '-q', '-F', '--cached', literal, '--', 'apple/SocialHub', 'apple/SocialHubWatch', 'apple/SocialHubKit/Sources', 'frontend/src');
    return true;
  } catch {
    return false;
  }
}

function testsUsing(literal) {
  try {
    return git('grep', '-l', '-F', '--cached', '-e', `"${literal}"`, '-e', `'${literal}'`, '--', ...testRoots.filter(existsSync))
      .split('\n').filter(Boolean);
  } catch {
    return [];
  }
}

function preCommit() {
  const problems = [];
  const diff = git('diff', '--cached', '--unified=0', '--no-color', '--no-ext-diff');
  for (const literal of contractLiterals(diff)) {
    if (stillInApp(literal)) continue;
    const tests = testsUsing(literal);
    if (tests.length) problems.push(`"${literal}" is removed from the app but still used by: ${tests.slice(0, 6).join(', ')}`);
  }
  const staged = git('diff', '--cached', '--name-only').split('\n');
  if (staged.some((file) => ['tests/quarantine.json', 'tests/core-flows.json', 'docs/areas.json'].includes(file))) {
    try {
      execFileSync('node', ['scripts/ci/quarantine.mjs', 'check', 'HEAD'], { stdio: 'inherit' });
    } catch {
      problems.push('tests/quarantine.json may only shrink and never list a core flow (see the messages above)');
    }
  }
  if (staged.includes('tests/release-excused.json')) {
    try {
      execFileSync('node', ['scripts/ci/release-red.mjs', 'check', 'HEAD'], { stdio: 'inherit' });
    } catch {
      problems.push('tests/release-excused.json may only shrink (see the messages above)');
    }
  }
  if (problems.length) {
    console.error('Test contract: update or delete the tests in this same commit.');
    for (const problem of problems) console.error(`  - ${problem}`);
    process.exit(1);
  }
}

const words = (value) => value.replace(/([a-z])([A-Z])/g, '$1 $2').toLowerCase().split(/[^a-z0-9]+/)
  .filter((word) => word.length > 2 && !['tests', 'test', 'spec', 'view', 'views', 'model', 'screen', 'social', 'hub', 'swift', 'tsx', 'css', 'json'].includes(word))
  .map((word) => word.replace(/s$/, ''));

/** Tests whose name words all appear in one of the changed source names (as in affected.mjs). */
export function mappedTests(sources, tests) {
  return tests.filter((test) => {
    const feature = words(basename(test).replace(/(UI)?Tests\.swift$|\.spec\.ts$/g, ''));
    return feature.length && sources.some((source) => {
      const tokens = new Set(words(basename(source)));
      return feature.every((token) => tokens.has(token));
    });
  });
}

function commitMessage(file) {
  const message = readFileSync(file, 'utf8');
  if (/^(?:Revert|Merge|fixup!|squash!)/.test(message) || /^Test-Impact: \S/m.test(message)) return;
  const staged = git('diff', '--cached', '--name-only').split('\n').filter(Boolean);
  const sources = staged.filter((file) => appSource.test(file) && !testFile.test(file) && /\.(?:swift|tsx?|css)$/.test(file));
  if (!sources.length || staged.some((file) => testFile.test(file))) return;
  const all = git('ls-files', ...testRoots).split('\n').filter((file) => /UITests\.swift$|Tests\.swift$|\.spec\.ts$/.test(file));
  const mapped = mappedTests(sources, all);
  console.error('Test impact: this commit changes app UI or logic but no test.');
  if (mapped.length) console.error(`  Tests that match the changed files: ${mapped.slice(0, 10).join(', ')}`);
  console.error('  Update those tests in this commit, or add a trailer that says why none needs a change:');
  console.error('    Test-Impact: none - <reason>   (for example: copy only, covered by <test>)');
  process.exit(1);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [mode, file] = process.argv.slice(2);
  if (mode === 'pre-commit') preCommit();
  else if (mode === 'commit-msg') commitMessage(file);
  else {
    console.error('usage: commit-check.mjs pre-commit | commit-msg FILE');
    process.exit(2);
  }
}
