import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';
import { documentationOnly, earlierLooks, embedded, fixFiles, fixesIn, generated, guardedBy, oneChange, problems, privacyStageA, requireServer, reusable, screenCheck, serverRevision, sharedOnlyAddsHome, shownDesign, timeLine, untouched } from './web-release.mjs';

const i18n = 'frontend/src/lib/i18n';
const buildRs = `const NAMESPACES: [&str; 2] = ["server", "email"];
let messages = Path::new(&manifest).join("../../${i18n}/messages");`;

test('files built into the server are found from the code that embeds them', () => {
  const files = [`${i18n}/messages/de/email.json`, `${i18n}/messages/en/server.json`, `${i18n}/messages/en/shell.json`, `${i18n}/context/email.json`];
  assert.deepEqual(embedded({
    'crates/a/build.rs': buildRs,
    'crates/a/src/x.rs': 'include_str!(\n    "../../../frontend/src/lib/x.json",\n); include_str!("../y.txt")',
    'crates/a/tests/t.rs': 'include_str!("../../../frontend/tests/t.json")',
  }, files), [`${i18n}/context/email.json`, `${i18n}/messages/de/email.json`, `${i18n}/messages/en/server.json`, 'frontend/src/lib/x.json'].sort());
});

test('an unknown way of embedding stops it', () => {
  assert.throws(() => embedded({ 'crates/a/build.rs': 'read("../../frontend/x.json")' }, []), /does not know/);
  assert.throws(() => embedded({ 'crates/a/src/x.rs': 'include_str!(concat!(env!("ROOT"), "/frontend/x.json"))' }, []), /does not know/);
});

test('this repository: the emails and texts of the server are on the list', () => {
  const list = (folder) => readdirSync(folder, { recursive: true, withFileTypes: true })
    .filter((entry) => entry.isFile() && !/(^|\/)(node_modules|target)(\/|$)/.test(entry.parentPath)).map((entry) => join(entry.parentPath, entry.name));
  const sources = Object.fromEntries(list('crates').filter((file) => file.endsWith('.rs')).map((file) => [file, readFileSync(file, 'utf8')]));
  const found = embedded(sources, list('frontend/src'));
  for (const file of [`${i18n}/messages/en/email.json`, `${i18n}/messages/de/server.json`, 'frontend/src/lib/story-prompts.json', 'frontend/src/lib/interests/catalog.json']) assert.ok(found.includes(file), file);
  assert.ok(!found.includes(`${i18n}/messages/en/shell.json`));
});

test('a web release is dev’s whole web app with main’s embedded files, and nothing else', () => {
  const kept = ['frontend/email.json'];
  const main = { 'frontend/a.ts': 'a1', 'frontend/gone.ts': 'g1', 'frontend/email.json': 'e1', [generated[0]]: 'k1' };
  const dev = { 'frontend/a.ts': 'a2', 'frontend/new.ts': 'n2', 'frontend/email.json': 'e2', [generated[0]]: 'k2' };
  const release = { 'frontend/a.ts': 'a2', 'frontend/new.ts': 'n2', 'frontend/email.json': 'e1', [generated[0]]: 'k3' };
  const changed = ['frontend/a.ts', 'frontend/new.ts', 'frontend/gone.ts', generated[0], generated[2]];
  const check = (more = {}) => problems({ changed, main, dev, release, kept, ...more });
  assert.deepEqual(check(), []);
  assert.match(check({ release: { ...release, 'frontend/email.json': 'e2' } }).join(), /must stay main's/);
  assert.match(check({ release: { ...release, 'frontend/a.ts': 'mine' } }).join(), /a\.ts is not dev's version/);
  assert.match(check({ release: { ...release, 'frontend/gone.ts': 'g1' } }).join(), /gone\.ts is not dev's version/);
  const { 'frontend/new.ts': _, ...part } = release;
  assert.match(check({ release: part }).join(), /new\.ts is not dev's version/);
  assert.deepEqual(check({ changed: [...changed, 'docs/ui/refined/gen.py'], dev: { ...dev, 'docs/ui/refined/gen.py': 'b' }, release: { ...release, 'docs/ui/refined/gen.py': 'b' } }), []);
  assert.match(check({ dev: { ...dev, 'docs/ui/refined/gen.py': 'b' } }).join(), /gen\.py is not dev's version/);
  for (const file of ['docs/uix', 'docs/legal/imprint.md', 'crates/socialhub-server/src/api.rs', 'infra/x', 'apple/SocialHub/Sources/App/AppModel.swift', 'scripts/ci/submit.mjs']) {
    assert.match(check({ changed: [...changed, file] }).join(), /not part of the web app/, file);
  }
});

test('production must run main’s server, seen through earlier web-only releases', () => {
  const [server, web, old] = ['a', 'b', 'c'].map((letter) => letter.repeat(40));
  const messages = { [server]: 'Server', [web]: `Web release\n\nWeb-From: ${old}` };
  const docs = 'd'.repeat(40);
  messages[docs] = 'README: new start page';
  const parents = { [docs]: web, [web]: server };
  const isDocs = (commit) => commit === docs;
  assert.equal(serverRevision(web, (commit) => messages[commit], () => server, isDocs), server);
  assert.equal(serverRevision(docs, (commit) => messages[commit], (commit) => parents[commit], isDocs), server);
  assert.equal(serverRevision(server, (commit) => messages[commit], undefined, isDocs), server);
  assert.ok(documentationOnly(['README.md', 'docs/pictures/header.webp', 'frontend/scripts/readme-pictures.mjs'], new Set()));
  assert.ok(!documentationOnly(['README.md', 'docs/legal/terms.md'], new Set(['docs/legal/terms.md'])));
  for (const file of ['crates/socialhub-server/src/api.rs', 'compose.yaml', 'frontend/scripts/i18n.mjs', 'frontend/src/App.tsx', 'infra/README.md'])
    assert.ok(!documentationOnly(['README.md', file], new Set()), file);
  assert.ok(!documentationOnly([], new Set()));
  assert.match(requireServer(server, { [old]: '2026-12-24T16:49:22Z', [server]: '2026-12-25T13:13:01Z' }), /runs main's code/);
  assert.throws(() => requireServer(server, { [server]: '2026-12-24T16:49:22Z', [old]: '2026-12-25T13:13:01Z' }), /not main's/);
  assert.throws(() => requireServer(server, {}), /unknown/);
});

test('the privacy redesign is named by its subject, so a rebase does not hide it', () => {
  assert.deepEqual(privacyStageA(['1 Privacy stage a, server: x', '2 Learn more: privacy sheets', '3 Privacy stage A, web: y', '4 Privacy stage about', '5 A note lands later, after privacy stage a']), ['1 Privacy stage a, server: x', '3 Privacy stage A, web: y']);
});

test('a release is tested in the look its build shows', () => {
  assert.equal(shownDesign('const DEFAULT: Design = known(import.meta.env?.VITE_SOCIALHUB_DESIGN) ?? "refined";'), 'refined');
  assert.equal(shownDesign('    return asked ?? known(storage?.getItem(KEY)) ?? "current";\n  } catch {\n    return asked ?? fallback;'), 'current');
  assert.throws(() => shownDesign('export const design = "refined";'), /Cannot tell/);
});

test('every test that keeps the earlier look is listed with its reason', () => {
  const read = (file) => ({ 'a.spec.ts': 'import { earlierLook } from "../refined";\nearlierLook(test, "tile sizes; refined: b.spec.ts");\n  earlierLook(\n    test,\n    "colours",\n  );', 'b.spec.ts': 'test("x")' })[file];
  assert.deepEqual(earlierLooks(['a.spec.ts', 'b.spec.ts'], read), ['a.spec.ts: "tile sizes; refined: b.spec.ts"', 'a.spec.ts: "colours"']);
});

// The five cases Marco asked for (26 Dec 2026, receipt 343c2c2cb5b42e99), with made-up machines.
const row = (mark, id) => { const [, file, title, project] = id.match(/^(.*?) › (.*) \[(.*)\]$/); return `  ${mark}  1 [${project}] › ${file}:9:1 › ${title} (1.2s)`; };
const wish = 'tests/flows/posts-place.spec.ts › the wish stays [phone]';
const login = 'tests/flows/security-settings.spec.ts › the password is asked again [phone]';
const settings = JSON.parse(readFileSync('tests/release-selection.json', 'utf8')).web_fix;
/** `reds(side, id, n)`: whether the n-th run of a test is red; `breaks(part, attempt)`: the machine dies. */
function machines(tests, reds, breaks = () => false) {
  const log = [];
  const count = {};
  const machine = async (side, args) => {
    log.push([side, ...args]);
    const repeat = args[0] === 'repeat-web';
    const part = args.join();
    count[part] = (count[part] ?? 0) + 1;
    if (breaks(part, count[part])) return { code: 1, text: 'Downloading Chrome for Testing 40%' };
    const times = Number(args.find((arg) => arg.startsWith('--repeat-each='))?.split('=')[1] ?? 1);
    const rows = [];
    let red = 0;
    for (const id of tests.filter((one) => args.includes(one.split(' › ')[0]))) {
      for (let n = 0; n < times; n++) {
        const key = `${side} ${id} ${repeat}`;
        count[key] = (count[key] ?? 0) + 1;
        const bad = repeat ? reds(side, id, count[key]) : reds('check', id, 1);
        red += bad;
        rows.push(row(bad ? '✘' : '✓', id));
      }
    }
    return { code: red ? 1 : 0, text: `${rows.join('\n')}\n=== screen tests finished ===\n` };
  };
  return { machine, log };
}
const parts = [{ name: 'one', args: ['tier1-web', 'tests/flows/posts-place.spec.ts'] }, { name: 'two', args: ['tier1-web', 'tests/flows/security-settings.spec.ts'] }];
const run = ({ machine }, more = {}) => screenCheck({ parts, machine, guarded: guardedBy(settings.guarded), causes: () => undefined, note: () => {}, ...more });

test('an unreliable test: repeated alone 20 times on both versions, does not block, and is on the repair list', async () => {
  const made = machines([wish, login], (side, id) => side === 'check' && id === wish);
  const result = await run(made);
  assert.equal(result.ok, true);
  assert.deepEqual(result.tests.map(({ id, kind }) => [id, kind]), [[wish, 'unstable']]);
  assert.match(result.tests[0].why, /release 0 of 20 red, live 0 of 20 red/);
  assert.equal(made.log.filter(([, suite]) => suite === 'tier1-web').length, 2, 'the complete check ran once');
  assert.ok(made.log.filter(([, suite]) => suite === 'repeat-web').every((args) => !args.join().includes('security-settings')), 'only the red test is repeated');
  assert.equal((await run(machines([wish, login], (side, id) => side === 'check' && id === wish), { list: { tests: [{ id: wish, status: 'open', due: '2026-01-01' }] } })).ok, false, 'overdue repairs block');
});

test('a real fault blocks, also when it shows only now and then', async () => {
  const always = await run(machines([wish, login], (side) => side !== 'live'));
  assert.deepEqual([always.ok, always.tests[0].kind], [false, 'worse']);
  const sometimes = await run(machines([wish, login], (side, id, n) => side === 'check' || (side === 'release' && n % 5 === 0)));
  assert.deepEqual([sometimes.ok, sometimes.tests[0].kind], [false, 'worse']);
  const moreOften = await run(machines([wish, login], (side, id, n) => side === 'check' || (side === 'release' ? n % 4 !== 0 : n % 4 === 0)));
  assert.deepEqual([moreOften.ok, moreOften.tests[0].kind], [false, 'worse'], 'red on live too, but far more often on the release');
  const both = await run(machines([wish, login], () => true), { guarded: () => false });
  assert.deepEqual([both.ok, both.tests[0].kind], [true, 'live too']);
  const unit = await run({ machine: async () => ({ code: 1, text: row('✘', 'tests/unit/core.spec.ts › adds [phone]') }) });
  assert.equal(unit.ok, false, 'a red unit test is never repeated away');
});

test('a sensitive test blocks until its cause is written down, however often it is green afterwards', async () => {
  const result = await run(machines([wish, login], (side, id) => side === 'check' && id === login));
  assert.deepEqual([result.ok, result.tests[0].kind], [false, 'sensitive']);
  const red = machines([wish, login], (side, id) => id === login);
  assert.equal((await run(red)).ok, false, 'red on live too is not a cause');
  assert.equal((await run(machines([wish, login], (side, id) => id === login), { causes: () => 'expects the earlier look' })).ok, true);
  assert.equal((await run(machines([wish, login], (side, id) => side !== 'live' && id === login), { causes: () => 'expects the earlier look' })).ok, false, 'a written cause does not cover a new fault');
  const sensitive = guardedBy(settings.guarded);
  for (const name of ['flows/privacy.spec.ts › x', 'real/login.spec.ts › x', 'real/chat-sending.spec.ts › x', 'real/billing.spec.ts › x', 'flows/post-drafts.spec.ts › x', 'flows/chat-scroll.spec.ts › sends a message', 'components/encryption-state.spec.ts › x', 'flows/guest-name-signup.spec.ts › x']) assert.equal(sensitive(`tests/${name} [phone]`), true, name);
  assert.equal(sensitive(wish), false);
});

test('a broken machine: only its part runs again, and one that stays broken blocks', async () => {
  const once = machines([wish, login], () => false, (part, attempt) => part.includes('posts-place') && attempt === 1);
  assert.equal((await run(once)).ok, true);
  assert.deepEqual(once.log.map((args) => args.at(-1)), ['tests/flows/posts-place.spec.ts', 'tests/flows/security-settings.spec.ts', 'tests/flows/posts-place.spec.ts']);
  const gone = await run(machines([wish, login], () => false, (part) => part.includes('posts-place')));
  assert.equal(gone.ok, false);
  assert.match(gone.problems.join(), /one gave no complete result after 3 machines/);
  const repeats = await run(machines([wish, login], (side) => side === 'check', (part) => part.startsWith('repeat-web')));
  assert.deepEqual([repeats.ok, repeats.tests[0].kind], [false, 'no result'], 'no repeats, no excuse');
});

test('two machines that stop in the same check found a fault: no third one', async () => {
  let ran = 0;
  const result = await screenCheck({ parts: parts.slice(0, 1), machine: async () => { ran++; return { code: 1, text: '=== web lint and type checks ===\nerror TS2322' }; }, guarded: () => false, causes: () => undefined, note: () => {} });
  assert.deepEqual([result.ok, ran], [false, 2]);
});

test('a bundle is refused unless its changes need each other', () => {
  assert.throws(() => oneChange(['a', 'b']), /2 changes in one release/);
  assert.throws(() => oneChange(['a', 'b'], ' '), /2 changes/);
  oneChange(['a', 'b'], 'the button needs the new list');
  oneChange(['a']);
});

test('a web fix never waits for Apple: app files stay behind, no queue is asked, server files stop it', () => {
  assert.deepEqual(fixFiles(['frontend/src/a.tsx', 'apple/SocialHub/A.swift', 'docs/x.md'], []), { web: ['frontend/src/a.tsx'], left: ['apple/SocialHub/A.swift', 'docs/x.md'] });
  assert.throws(() => fixFiles(['frontend/src/a.tsx', 'crates/socialhub-server/src/api.rs'], []), /server release/);
  assert.throws(() => fixFiles(['frontend/email.json'], ['frontend/email.json']), /Built into the server/);
  assert.throws(() => fixFiles(['apple/SocialHub/A.swift'], []), /nothing in the web app/);
  // Occupied Apple queue: nothing on this path can even ask it.
  for (const file of ['web-release.mjs', 'flaky.mjs', 'promote-server.mjs', 'github.mjs', 'revert.mjs']) {
    assert.doesNotMatch(readFileSync(join('scripts/ci', file), 'utf8'), /'push'[^\n]*'(-f|--force)'/, `${file}: no forced push`);
    assert.doesNotMatch(readFileSync(join('scripts/ci', file), 'utf8'), /apple_ci_queue|apple-capacity|mac_testflight_queue|testflight-batch|dispatch-exact/, file);
  }
});

test('fixes checked side by side: one that went live first costs the others only a short check', () => {
  const fixes = ['a'.repeat(40)];
  assert.deepEqual(fixesIn(`Web fix: x\n\nWeb-Fix: ${fixes[0]} ${'b'.repeat(40)}\nWeb-From: ${'b'.repeat(40)}`), [fixes[0], 'b'.repeat(40)]);
  assert.equal(fixesIn(`Web release\n\nWeb-From: ${fixes[0]}`), null);
  const before = { green: true, fixes, main: 'old', files: ['frontend/a.ts', generated[0]] };
  reusable(before, { fixes, main: 'new', live: ['frontend/b.ts', generated[0]] });
  assert.throws(() => reusable(before, { fixes, main: 'new', live: ['frontend/a.ts'] }), /same files \(frontend\/a\.ts\)/);
  assert.throws(() => reusable({ ...before, green: false }, { fixes, main: 'new', live: [] }), /complete green check/);
  assert.throws(() => reusable({ ...before, checked_as: 'x' }, { fixes, main: 'new', live: [] }), /complete green check/);
  assert.equal(untouched(['frontend/a.ts'], ['frontend/b.ts']), true);
  assert.match(timeLine({ sha: 'c'.repeat(40), finished: '2026-12-26T12:00:00Z', started: '2026-12-26T12:05:00Z', green: true }, '2026-12-26T13:10:00Z'), /70 min, OVER THE 60-MINUTE TARGET/);
});

test('a web release may bring exactly one crate, Home, and the shared build files only gain its lines', () => {
  const home = ['frontend/src/a.tsx', 'crates/socialhub-home/src/plan.rs', 'scripts/build-home.sh', 'Cargo.toml', 'Cargo.lock', 'infra/staging/Dockerfile', '.gitignore'];
  assert.deepEqual(fixFiles([...home, 'scripts/ci/submit.mjs'], []), { web: home, left: ['scripts/ci/submit.mjs'] });
  for (const file of ['crates/socialhub-homes/src/lib.rs', 'crates/socialhub-web-core/src/lib.rs', 'crates/socialhub-client-core/src/items.rs', 'crates/socialhub-server/src/event_guard.rs',
    'crates/socialhub-server/migrations/0150_event_rush_guard.sql', 'infra/hetzner/compose.yaml', 'rust-toolchain.toml', 'compose.yaml']) {
    assert.throws(() => fixFiles([...home, file], []), /server release/, file);
  }
  const docker = 'COPY scripts/build-vad.sh scripts/pack-face-model.sh scripts/\nRUN a \\\n    && b\n';
  const built = docker.replace(' scripts/pack', ' scripts/build-home.sh scripts/pack').replace('&& b\n', '&& b \\\n    && SOCIALHUB_WASM_BINDGEN="$(command -v wasm-bindgen)" scripts/build-home.sh\n')
    + 'COPY --from=rust-build /src/frontend/src/lib/home/generated/ ./src/lib/home/generated/\n';
  assert.ok(sharedOnlyAddsHome('infra/staging/Dockerfile', docker, built));
  assert.ok(!sharedOnlyAddsHome('infra/staging/Dockerfile', docker, built.replace('&& b', '&& c')));
  const lock = '[[package]]\nname = "serde"\nversion = "1.0.1"\n\n';
  const added = '[[package]]\nname = "socialhub-home"\nversion = "0.1.0"\ndependencies = [\n "serde",\n "serde_json",\n "wasm-bindgen",\n]\n\n';
  assert.ok(sharedOnlyAddsHome('Cargo.lock', lock, lock + added));
  assert.ok(!sharedOnlyAddsHome('Cargo.lock', lock, lock.replace('1.0.1', '1.0.2') + added));
  assert.ok(!sharedOnlyAddsHome('Cargo.lock', lock, lock + added.replace('"serde_json"', '"reqwest"')));
  assert.ok(!sharedOnlyAddsHome('Cargo.toml', 'members = [\n]\n', 'members = [\n    "crates/socialhub-home",\n    "crates/other",\n]\n'));
  assert.ok(!sharedOnlyAddsHome('compose.yaml', 'a', 'a'));
});
