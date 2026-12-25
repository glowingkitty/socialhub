import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';
import { earlierLooks, embedded, explained, generated, neverTested, problems, privacyStageA, releaseGreen, requireServer, serverRevision, shownDesign } from './web-release.mjs';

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
  assert.equal(serverRevision(web, (commit) => messages[commit], () => server), server);
  assert.equal(serverRevision(server, (commit) => messages[commit]), server);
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

test('only a machine that never tested anything starts again', () => {
  assert.equal(neverTested({ code: 1, text: "OS can't spawn worker thread" }), true);
  assert.equal(neverTested({ code: 1, text: '=== web lint and type checks === (1m)\nerror' }), false);
  assert.equal(neverTested({ code: 1, text: '=== CI test selection and release gate === (0m)\n✖ x' }), false);
  assert.equal(neverTested({ code: 0, text: '' }), false);
});

test('every test that keeps the earlier look is listed with its reason', () => {
  const read = (file) => ({ 'a.spec.ts': 'import { earlierLook } from "../refined";\nearlierLook(test, "tile sizes; refined: b.spec.ts");\n  earlierLook(\n    test,\n    "colours",\n  );', 'b.spec.ts': 'test("x")' })[file];
  assert.deepEqual(earlierLooks(['a.spec.ts', 'b.spec.ts'], read), ['a.spec.ts: "tile sizes; refined: b.spec.ts"', 'a.spec.ts: "colours"']);
});

test('failing screen tests block unless they only report; build and start always block', () => {
  const ok = { build: 0, start: 0, screens: 0, reportOnly: false };
  assert.equal(releaseGreen(ok), true);
  assert.equal(releaseGreen({ ...ok, screens: 1 }), false);
  assert.equal(releaseGreen({ ...ok, screens: 1, reportOnly: true }), true);
  assert.equal(releaseGreen({ ...ok, build: 1, reportOnly: true }), false);
  assert.equal(releaseGreen({ ...ok, start: 1, reportOnly: true }), false);
});

test('a failing screen test is listed with its reason, or as not looked at', () => {
  assert.deepEqual(explained(['flows/a.spec.ts:3:1@phone', 'flows/b.spec.ts:3:1@phone'], [{ test: 'flows/a.spec.ts:3', reason: 'old label' }]),
    ['flows/a.spec.ts:3:1@phone: old label', 'flows/b.spec.ts:3:1@phone: NOT ON THE KNOWN LIST, nobody has looked at it']);
});
