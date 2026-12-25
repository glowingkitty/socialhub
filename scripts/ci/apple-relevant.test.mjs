import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { appCrates, appleRelevant, compiledIn, pathDependencies } from './apple-relevant.mjs';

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

test('a file the shared core compiles in needs an Apple run although it lies in the web app', () => {
  assert.equal(appleRelevant({ changed: ['frontend/src/lib/story-prompts.json'], crateToml }).needed, true);
});

// 25 Dec 2026: every server change rebuilt the shared core for five targets, about 50 Mac minutes.
test('the core cache leaves out only crates the apps never use, and covers what the core compiles in', () => {
  const toml = (name) => (existsSync(`crates/${name}/Cargo.toml`) ? readFileSync(`crates/${name}/Cargo.toml`, 'utf8') : null);
  const apps = appCrates(toml);
  assert.ok(apps.has('socialhub-client-core') && apps.has('socialhub-vad'));
  for (const name of ['apple', 'apple-daily']) {
    const text = readFileSync(`.github/workflows/${name}.yml`, 'utf8');
    const cache = [...text.matchAll(/'!crates\/([\w-]+)\/\*\*'/g)].map((match) => match[1]);
    const compare = [...text.matchAll(/':\(exclude\)crates\/([\w-]+)'/g)].map((match) => match[1]);
    assert.ok(cache.includes('socialhub-server'), name);
    assert.deepEqual(compare, cache, name);
    for (const crate of cache) assert.ok(!apps.has(crate) && existsSync(`crates/${crate}`), `${name}: ${crate}`);
    for (const file of compiledIn) assert.equal(text.split(file).length - 1, 2, `${name}: ${file}`);
  }
  // Every include outside the crates is known: compiled in, or read by tests only.
  const sources = [...apps].flatMap((crate) => readdirSync(`crates/${crate}/src`, { recursive: true })
    .filter((file) => file.endsWith('.rs') && !/(^|\/)tests\.rs$/.test(file)).map((file) => `crates/${crate}/src/${file}`));
  const found = sources.flatMap((file) => [...readFileSync(file, 'utf8').matchAll(/include_(?:str|bytes)!\(\s*"(?:\.\.\/)+((?:frontend|docs|apple|web|tests|privacy)\/[^"]+)"/g)].map((match) => match[1]));
  assert.deepEqual([...new Set(found)].filter((file) => file !== 'docs/specs/generated-avatars.vectors.json').sort(), compiledIn);
});
