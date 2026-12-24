import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import test from 'node:test';
import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';

const cli = fileURLToPath(new URL('./affected.mjs', import.meta.url));

test('Tier 1 selects changed tests, related tests and a smoke case for unmatched changes', (t) => {
  const checkout = mkdtempSync(join(tmpdir(), 'socialhub-ci-test-'));
  t.after(() => rmSync(checkout, { recursive: true, force: true }));
  const run = (cmd, ...args) => execFileSync(cmd, args, { cwd: checkout, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
  const git = (...args) => run('git', ...args);
  const write = (path, text) => {
    const file = join(checkout, path);
    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, text);
  };
  const commit = () => {
    git('add', '.');
    git('commit', '-qm', 'Fixture');
    return git('rev-parse', 'HEAD');
  };
  git('init', '-q');
  git('config', 'user.email', 'fixture@example.com');
  git('config', 'user.name', 'Fixture');
  write('tests/apple-selection.json', JSON.stringify({
    limit: 12, everything: ['^apple/project\\.yml$'],
    platforms: {
      ios: { compiles: ['^apple/SocialHub/'], tests_for: ['^apple/SocialHub/Sources/', '^apple/SocialHubUITests/'], sources: ['^apple/SocialHub/Sources/'], test_files: ['^apple/SocialHubUITests/'] },
      watch: { compiles: ['^apple/SocialHubWatch'], tests_for: ['^apple/SocialHubWatch'], sources: ['^apple/SocialHubWatch/'], test_files: ['^apple/SocialHubWatchUITests/'] },
    },
    smoke: { ios: [], watch: [] },
  }));
  write('frontend/tests/flows/hash-navigation.spec.ts', '// smoke');
  write('frontend/tests/flows/profile-images.spec.ts', '// related');
  write('frontend/tests/flows/direct-edit.spec.ts', '// directly edited');
  write('frontend/tests/flows/unrelated.spec.ts', '// unrelated');
  const tests = 'final class ProfileImagesUITests: XCTestCase {\n    func testExisting() {}\n}\n';
  write('apple/SocialHubUITests/ProfileImagesUITests.swift', tests);
  write('apple/SocialHubWatchUITests/WatchNavigationTests.swift', 'final class WatchNavigationTests: XCTestCase {}');
  write('apple/SocialHubKit/Tests/SocialHubKitTests/ProfileImagesTests.swift', 'struct ProfileImagesTests {}');
  const base = commit();
  write('frontend/src/lib/profile-images.ts', '// source edit');
  write('frontend/tests/flows/direct-edit.spec.ts', '// edited');
  write('apple/SocialHub/Sources/Profile/ProfileImages.swift', '// source edit');
  let head = commit();
  assert.equal(run('node', cli, base, head, 'web'), 'tests/flows/direct-edit.spec.ts\ntests/flows/profile-images.spec.ts');
  assert.equal(run('node', cli, base, head, 'kit'), 'ProfileImagesTests');
  assert.equal(run('node', cli, base, head, 'ios'), 'ProfileImagesUITests/testExisting');
  assert.equal(run('node', cli, base, head, 'watch'), '');
  assert.deepEqual(JSON.parse(run('node', cli, base, head, 'platforms')), { ios: { build: true, test: true, everything: false } });
  assert.throws(() => run('node', cli, base, base, 'web'), /Checkout differs from candidate/);
  const before = head;
  write('frontend/src/lib/other-feature.ts', '// unmatched source edit');
  head = commit();
  assert.equal(run('node', cli, before, head, 'web'), 'tests/flows/hash-navigation.spec.ts');
  // The server connection and type files: only what imports the connection, plus the start-up spec.
  write('frontend/src/lib/components/ProfileImages.tsx', 'import { core } from "#lib/backend/real";');
  write('frontend/src/lib/backend/real.ts', 'export const core = 1;');
  write('frontend/src/lib/backend/types.ts', 'export interface A { a: 1 }');
  const beforeConnection = commit();
  write('frontend/src/lib/backend/real.ts', 'export const core = 2;');
  write('frontend/src/lib/backend/types.ts', 'export interface A { a: 2 }');
  head = commit();
  assert.equal(run('node', cli, beforeConnection, head, 'web'), 'tests/flows/profile-images.spec.ts\ntests/flows/hash-navigation.spec.ts');
  const beforeTypes = head;
  write('frontend/src/lib/backend/types.ts', 'export interface A { a: 3 }');
  head = commit();
  assert.equal(run('node', cli, beforeTypes, head, 'web'), '');
  // Running code in a type file is shared code again: every spec.
  const beforeCode = head;
  write('frontend/src/lib/backend/types.ts', 'export const a = 3;');
  head = commit();
  assert.equal(run('node', cli, beforeCode, head, 'web').split('\n').length, 4);
  const beforeTest = head;
  write('apple/SocialHubUITests/ProfileImagesUITests.swift', tests.replace('\n}', '\n\n    /// Tests the new behavior.\n    func testAdded() {}\n}'));
  head = commit();
  assert.equal(run('node', cli, beforeTest, head, 'ios'), 'ProfileImagesUITests/testAdded');
});
