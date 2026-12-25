import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { appCrates, appleRelevant, pathDependencies } from './apple-relevant.mjs';

const tomls = {
  'socialhub-apple-core': '[package]\nname = "socialhub-apple-core"\n[dependencies]\nsocialhub-client-core = { path = "../socialhub-client-core" }\n[dev-dependencies]\nsocialhub-server = { path = "../socialhub-server" }\n',
  'socialhub-client-core': '[dependencies]\nsocialhub-crypto = { path = "../socialhub-crypto" }\nserde = "1"\n',
  'socialhub-crypto': '[dependencies]\nring = "0.17"\n',
  'socialhub-server': '[dependencies]\nsocialhub-crypto = { path = "../socialhub-crypto" }\nstripe = "1"\n',
};
const crateToml = (name) => tomls[name] ?? null;
const lock = (stripe, ring) => `version = 3\n\n[[package]]\nname = "ring"\nversion = "${ring}"\n\n[[package]]\nname = "socialhub-crypto"\nversion = "0.1.0"\ndependencies = [\n "ring",\n]\n\n[[package]]\nname = "socialhub-server"\nversion = "0.1.0"\ndependencies = [\n "socialhub-crypto",\n "stripe",\n]\n\n[[package]]\nname = "stripe"\nversion = "${stripe}"\n`;
const decide = (changed, lockPair) => appleRelevant({ changed, crateToml, lock: lockPair }).needed;

test('the app crates are found through path dependencies, not dev-dependencies', () => {
  assert.deepEqual([...appCrates(crateToml)].sort(), ['socialhub-apple-core', 'socialhub-client-core', 'socialhub-crypto']);
  assert.deepEqual(pathDependencies(tomls['socialhub-apple-core']), ['socialhub-client-core']);
});

test('server, infra, docs, licence, web and CI-script changes need no Apple run', () => {
  assert.equal(decide(['crates/socialhub-server/src/billing.rs', 'infra/hetzner/setup.sh', 'docs/runbooks/x.md',
    'LICENSE', 'README.md', 'THIRD_PARTY_NOTICES.md', 'frontend/src/App.tsx', 'scripts/ci/submit.mjs', 'AGENTS.md', 'compose.yaml',
    'privacy/proposals/billing.json', 'apple/README.md', 'apple/AGENTS.md', '.githooks/pre-commit']), false);
});

test('app code, shared Rust the apps build, and anything unclassified keep the Apple run', () => {
  for (const file of ['apple/SocialHub/Sources/App/SocialHubApp.swift', 'crates/socialhub-crypto/src/lib.rs',
    'Cargo.toml', 'rust-toolchain.toml', 'tests/core-flows.json', 'catalog/new.json', '.github/workflows/apple.yml', 'scripts/apple-remote-release.sh',
    'apple/SocialHub/Resources/Legal/privacy-policy.md']) {
    assert.equal(decide([file]), true, file);
  }
});

test('a Cargo.lock change counts only when it touches a package the apps use', () => {
  assert.equal(decide(['Cargo.lock'], { before: lock('1.0.0', '0.17.1'), after: lock('1.1.0', '0.17.1') }), false);
  assert.equal(decide(['Cargo.lock'], { before: lock('1.0.0', '0.17.1'), after: lock('1.0.0', '0.17.2') }), true);
});

test('new keys in the generated string catalogs need no Apple run; a removed or changed key does', () => {
  const file = 'apple/SocialHubKit/Sources/SocialHubKit/L10n/Strings.generated.swift';
  const added = '--- a\n+++ b\n@@\n   static let a = "A"\n+  static let b = "B"\n';
  const changed = '--- a\n+++ b\n@@\n-  static let a = "A"\n+  static let a = "Z"\n';
  const json = '--- a\n+++ b\n@@\n-    "a": {}\n+    "a": {},\n+    "b": {}\n';
  assert.equal(appleRelevant({ changed: [file], crateToml, patch: () => added }).needed, false);
  assert.equal(appleRelevant({ changed: [file], crateToml, patch: () => changed }).needed, true);
  assert.equal(appleRelevant({ changed: ['apple/SocialHub/Resources/Localization/Localizable.xcstrings'], crateToml, patch: () => json }).needed, false);
  assert.equal(appleRelevant({ changed: [file], crateToml }).needed, true);
});

test('the nightly workflow is not used by Tier 1, so changing it needs no Tier 1 Mac run', () => {
  const needed = (file) => appleRelevant({ changed: [file], crateToml: () => null }).needed;
  assert.equal(needed('.github/workflows/apple-daily.yml'), false);
  assert.equal(needed('.github/workflows/apple.yml'), true);
  assert.equal(needed('tests/release-excused.json'), false, 'server releases only');
  assert.equal(needed('tests/release-exceptions.json'), false, 'server releases only');
  assert.equal(needed('tests/core-flows.json'), true);
  assert.equal(needed('.github/apple-daily.py'), true);
});

test('a finished core is reused over server changes only while no app crate uses the server', () => {
  const read = (file) => readFileSync(new URL(`../../${file}`, import.meta.url), 'utf8');
  const toml = (name) => { try { return read(`crates/${name}/Cargo.toml`); } catch { return null; } };
  const apps = appCrates(toml);
  assert.ok(apps.has('socialhub-apple-core') && apps.has('socialhub-client-core'), [...apps].join(', '));
  assert.ok(!apps.has('socialhub-server'), 'an app crate uses the server: remove the exclusion in submit.mjs and apple.yml');
  // Built by name: a workspace build could pull features of the server's packages into the core.
  const builds = read('apple/scripts/build-core.sh').split('\n').filter((line) => /\bcargo\b.*\bbuild\b/.test(line));
  assert.ok(builds.length && builds.every((line) => / -p socialhub-/.test(line) && !/--workspace|--all\b/.test(line)), builds.join('\n'));
  // The host picks the core and the runner verifies it: both compare the same paths.
  const host = read('scripts/ci/submit.mjs').match(/const nativePaths = \[([^\]]+)\]/)[1].match(/'[^']+'/g).map((path) => path.slice(1, -1));
  const runner = read('.github/workflows/apple.yml').match(/git diff --exit-code "\$NATIVE_COMMIT" "\$SOURCE_COMMIT" -- (.+)/)[1]
    .match(/'[^']+'|\S+/g).map((path) => path.replace(/^'|'$/g, ''));
  assert.deepEqual(host, runner);
  assert.ok(host.includes(':(exclude)crates/socialhub-server'));
});
