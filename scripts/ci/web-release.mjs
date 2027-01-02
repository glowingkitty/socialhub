// A web-only release (25 Dec 2026): dev's web app on main, while dev holds server and app changes that are
// not released yet. The release is one commit on origin/main. Its server and database are main's.
//
//   node scripts/ci/web-release.mjs prepare [DEV_SHA]   makes that commit and prints it
//   Merge it into dev with `git merge -s ours` (dev already has these files) and land that merge. Then:
//   node scripts/ci/web-release.mjs check RELEASE_SHA   types, unit tests, build and the affected specs; Tier 1 status
//   (--rehearsal: the same tests before landing, without a status, so it cannot be released)
//   (--screens-report RECEIPT: failing screen tests are listed and do not block. Only with Marco's own message, which
//   is checked in the chat that runs this. Types, unit tests, build and the start of the page in both looks still block.)
//   promote-server.mjs RELEASE_SHA --check / --release: dev's web app against main's server.
//
// ONE FIX PER RELEASE is the normal case (Marco, 26 Dec 2026, receipt 343c2c2cb5b42e99). It never needs dev, an Apple
// run or the TestFlight version:
//   node scripts/ci/web-release.mjs fix COMMIT          puts one web commit on the live version (origin/main)
//     several commits only with --together "REASON"     (changes that need each other)
//   node scripts/ci/web-release.mjs check RELEASE_SHA   screen tests and real server, side by side
//   node scripts/ci/web-release.mjs refresh RELEASE_SHA another fix went live first: same fix on the new main. What
//                                                       touches other files keeps its results; build and start run again
//   promote-server.mjs RELEASE_SHA --release            main moves; then publish, and afterwards merge main into dev
//   node scripts/ci/web-release.mjs times               finished, check started, live, for each fix
// `prepare` takes everything on dev, so it refuses more than one change without --together "REASON".
//
// A red test: flaky.mjs. A machine that breaks: only its part runs again.
// The server embeds some files of frontend/ (its texts and emails, the story prompts, the interests). Those stay
// main's, or the next server build from main would send dev's emails with main's code.
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, posix, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { ancestor, checkStatus, fetchBranches, git, isSha, log, mainCheckout, processOutput, sha, state, status, tier1 } from './github.mjs';
import { changeList, finished, groups, isOverdue, judge, noted, readList, report as unstableReport, runPart, selection } from './flaky.mjs';
import { ownerOfTest } from './revert.mjs';

/** Written by `frontend/scripts/i18n.mjs build` from the message files, so they fit neither main nor dev. */
export const generated = [
  'frontend/src/lib/i18n/keys.generated.ts',
  'frontend/src/lib/i18n/manifest.generated.ts',
  'apple/SocialHub/Resources/Localization/Localizable.xcstrings',
  'apple/SocialHubKit/Sources/SocialHubKit/L10n/Strings.generated.swift',
];
const messages = 'frontend/src/lib/i18n';
const ownerMessage = '/home/superdev/projects/OpenMates/scripts/owner_message.py';
/** The web app: its code, the approved boards its tests compare it with, and the licences of what it ships. */
export const webFiles = ['frontend', 'docs/ui', 'THIRD_PARTY_NOTICES.md'];
/**
 * Home's picking logic (docs/specs/home.md), the one crate a web release may bring: it runs in the page as WASM, and no
 * other crate of main uses it. Every other crate, the server and its migrations still need a server release. Its build
 * step sits in files the server is built from too; they may only gain Home's own lines: without those they must be
 * main's, byte for byte (`sharedOnlyAddsHome`).
 */
const isHome = (path) => /^crates\/socialhub-home\//.test(path) || path === 'scripts/build-home.sh';
const buildStep = ' \\\n    && SOCIALHUB_WASM_BINDGEN="$(command -v wasm-bindgen)" scripts/build-home.sh\n';
/** Home's own lines per shared file: what to take out, and what stands there without Home. */
const homeLines = {
  '.gitignore': [['frontend/src/lib/home/generated/\n', '']],
  'Cargo.toml': [['    "crates/socialhub-home",\n', ''],
    ['\n# What Home shows (scripts/build-home.sh): part of the first view, so size first.\n[profile.home-wasm]\ninherits = "release"\nopt-level = "z"\nlto = "fat"\ncodegen-units = 1\npanic = "abort"\n', '']],
  'Cargo.lock': [[/\[\[package\]\]\nname = "socialhub-home"\nversion = "[\d.]+"\ndependencies = \[\n(?: "(?:anyhow|serde|serde_json|wasm-bindgen)",\n)*\]\n\n/, '']],
  'infra/staging/Dockerfile': [[' scripts/build-home.sh scripts/pack-face-model.sh', ' scripts/pack-face-model.sh'], [buildStep, '\n'],
    ['COPY --from=rust-build /src/frontend/src/lib/home/generated/ ./src/lib/home/generated/\n', '']],
};
const withoutHome = (file, text) => homeLines[file].reduce((rest, [line, instead]) => rest.replace(line, () => instead), text);
export const sharedOnlyAddsHome = (file, before, after) => file in homeLines && withoutHome(file, before) === withoutHome(file, after);
/** Home's crate, its build script and the shared files that gain only its lines. */
export const homeModule = (file) => isHome(file) || file in homeLines;
const isWeb = (path) => webFiles.some((root) => path === root || path.startsWith(`${root}/`));

/** The files of the web app the crates embed. `sources`: path -> text of every Rust file; `files`: every path of the
 * same commit. A way of embedding it does not know stops it. */
export function embedded(sources, files) {
  const found = new Set();
  for (const [file, text] of Object.entries(sources)) {
    if (/(^|\/)tests(\/|\.rs$)/.test(file)) continue;
    if (/(^|\/)build\.rs$/.test(file)) {
      if (!text.includes('frontend')) continue;
      const names = text.match(/const NAMESPACES: \[&str; \d+\] = \[([^\]]+)\]/)?.[1].match(/\w+/g);
      const folders = [...text.matchAll(/\.join\("([^"]*frontend[^"]*)"\)/g)].map((match) => match[1]);
      if (!names || folders.length !== 1 || !folders[0].endsWith(`${messages}/messages`)) throw new Error(`${file} embeds web files in a way this check does not know`);
      const wanted = new RegExp(`^${messages}/(?:messages/[\\w-]+|context)/(?:${names.join('|')})\\.json$`);
      files.filter((path) => wanted.test(path)).forEach((path) => found.add(path));
      continue;
    }
    for (const { index } of text.matchAll(/include(?:_str|_bytes|_dir)?!\s*\(/g)) {
      const inside = text.slice(index).split(';', 1)[0];
      const literal = inside.match(/^\w+!\s*\(\s*"([^"]+)"\s*,?\s*\)/)?.[1];
      if (!literal) { if (/frontend|docs\/ui|THIRD_PARTY/.test(inside)) throw new Error(`${file} embeds a web file in a way this check does not know`); continue; }
      const path = posix.normalize(posix.join(posix.dirname(file), literal));
      if (isWeb(path)) found.add(path);
    }
  }
  return [...found].sort();
}

/** What is wrong with a release. Each tree: path -> blob id, for the web app and the generated files; `changed`: every
 * path that differs between main and the release; `kept`: the embedded files. */
export function problems({ changed, main, dev, release, kept }) {
  const wrong = [];
  for (const file of changed) if (!isWeb(file) && !generated.includes(file)) wrong.push(`${file} is not part of the web app`);
  for (const file of new Set([...Object.keys(main), ...Object.keys(dev), ...Object.keys(release)])) {
    if (generated.includes(file)) continue;
    if (kept.includes(file)) { if (release[file] !== main[file]) wrong.push(`${file} is built into the server and must stay main's`); }
    else if (release[file] !== dev[file]) wrong.push(`${file} is not dev's version`);
  }
  return wrong;
}

const trailer = /^Web-From: ([0-9a-f]{40})$/m;
/** The commits of a release that puts single web fixes on main, or null. */
export const fixesIn = (message) => message.match(/^Web-Fix: ([0-9a-f]{40}(?: [0-9a-f]{40})*)$/m)?.[1].split(' ') ?? null;
const messageOf = (commit) => git('log', '-1', '--format=%B', commit);

/** One change per release; several only with a reason. */
export function oneChange(commits, reason) {
  if (commits.length > 1 && !(reason ?? '').trim()) {
    throw new Error(`${commits.length} changes in one release. Release each on its own (web-release.mjs fix COMMIT), or say why they need each other: --together "REASON"`);
  }
}
/** Which files of a commit go out, which stay for dev, and which stop it. */
export function fixFiles(changed, kept) {
  const web = changed.filter((file) => (isWeb(file) || homeModule(file)) && !generated.includes(file));
  const left = changed.filter((file) => !web.includes(file) && /^(apple|docs|scripts|tests|\.agents)\//.test(file) && !isWeb(file) && !generated.includes(file));
  const wrong = changed.filter((file) => !web.includes(file) && !left.includes(file) && !generated.includes(file));
  if (wrong.length) throw new Error(`Not a web fix, it needs a server release: ${wrong.slice(0, 8).join(', ')}`);
  const inServer = web.filter((file) => kept.includes(file));
  if (inServer.length) throw new Error(`Built into the server, it needs a server release: ${inServer.join(', ')}`);
  if (!web.some((file) => file.startsWith('frontend/'))) throw new Error('This commit changes nothing in the web app');
  return { web, left };
}
/** Whether results of a release still count after `other` files went live: neither touches a file of the other. */
export const untouched = (own, other) => { const mine = new Set(own.filter((file) => !generated.includes(file))); return !other.some((file) => mine.has(file)); };
const treeOf = (commit) => Object.fromEntries(git('ls-tree', '-r', '-z', commit, '--', ...webFiles, ...generated).split('\0').filter(Boolean)
  .map((line) => line.match(/^\d+ \w+ ([0-9a-f]+)\t(.+)$/s)).map(([, blob, path]) => [path, blob]));
const languages = (tree) => [...new Set(Object.keys(tree).map((path) => path.match(/\/i18n\/messages\/([\w-]+)\//)?.[1]).filter(Boolean))].sort().join(' ');
function embeddedAt(commit) {
  const rust = git('ls-tree', '-r', '-z', '--name-only', commit, '--', 'crates').split('\0').filter((path) => path.endsWith('.rs'));
  const sources = Object.fromEntries(rust.map((path) => [path, git('show', `${commit}:${path}`)]));
  return embedded(sources, Object.keys(treeOf(commit)));
}

/** The dev revision a web-only release was made from, or null for any other release. Throws when it is not exactly that. */
export function webRelease(revision, main, rehearsal = false) {
  const from = messageOf(revision).match(trailer)?.[1];
  if (!from) return null;
  if (git('rev-parse', `${revision}^@`).trim() !== main) throw new Error('A web-only release is one commit directly on origin/main');
  const fixes = fixesIn(messageOf(revision));
  if (fixes) {
    // Made again from its commits: the release holds exactly these fixes on exactly this main, nothing else.
    const { tree } = assemble(fixes, main);
    const other = git('diff', '--name-only', '--no-renames', tree, revision).split('\n').filter((file) => file && !generated.includes(file));
    if (other.length) throw new Error(`The release differs from its fixes: ${other.slice(0, 8).join(', ')}`);
    if (languages(treeOf(main)) !== languages(treeOf(revision))) throw new Error('The languages differ, and the server embeds the list of languages');
    const shared = git('diff', '--name-only', '--no-renames', main, revision).split('\n')
      .filter((file) => file in homeLines && !sharedOnlyAddsHome(file, git('show', `${main}:${file}`), git('show', `${revision}:${file}`)));
    if (shared.length) throw new Error(`Not a web fix, it needs a server release: ${shared.join(', ')} changes more than Home's own lines`);
    return from;
  }
  if (!rehearsal && (!ancestor(from, sha('origin/dev')) || checkStatus(from, tier1) !== 'success')) throw new Error(`${from} is not a dev revision with a green Tier 1`);
  const [before, dev, release] = [main, from, revision].map(treeOf);
  const wrong = problems({ changed: git('diff', '--name-only', '--no-renames', main, revision).split('\n').filter(Boolean), main: before, dev, release, kept: embeddedAt(main) });
  if (languages(before) !== languages(release)) wrong.push('the languages differ, and the server embeds the list of languages');
  if (wrong.length) throw new Error(`Not a web-only release: ${wrong.slice(0, 12).join('; ')}${wrong.length > 12 ? `; ${wrong.length - 12} more` : ''}`);
  return from;
}

/** Documentation and the scripts that draw its pictures, none of it built into the server (`kept`: what the server embeds). */
export const documentationOnly = (files, kept) => files.length > 0
  && files.every((file) => /^(README\.md$|docs\/|frontend\/scripts\/(readme-[\w-]+|landing-screens)\.mjs$)/.test(file) && !kept.has(file));
function isDocumentation(commit) {
  if (git('rev-parse', `${commit}^@`).trim().split('\n').length !== 1) return false;
  const files = git('diff', '--name-only', '--no-renames', `${commit}^`, commit).split('\n').filter(Boolean);
  return documentationOnly(files, new Set([...embeddedAt(`${commit}^`), ...embeddedAt(commit)]));
}

/** The revision production's server must run: main's newest that is neither a web-only release nor documentation alone. */
export function serverRevision(main, messageOf = (commit) => git('log', '-1', '--format=%B', commit), parentOf = (commit) => sha(`${commit}^`), documentation = isDocumentation) {
  let commit = main;
  while (trailer.test(messageOf(commit)) || documentation(commit)) commit = parentOf(commit);
  return commit;
}

/** Stops unless the newest finished production deploy is main's server. The deploy writes `<revision>.verified` with
 * its time only after that server runs and passed its checks; the server itself does not say which revision it is. */
export function requireServer(expected, records) {
  const newest = Object.entries(records).sort(([, a], [, b]) => a.localeCompare(b)).at(-1);
  if (newest?.[0] !== expected) throw new Error(`Production's server is ${newest?.[0] ?? 'unknown'} by its last deploy record, not main's ${expected}`);
  return `Production's server runs main's code ${expected.slice(0, 12)} (deployed and checked ${newest[1]})`;
}
/** Every use of `earlierLook(test, reason)`: such a test passes in a look users no longer get. */
export const earlierLooks = (files, read) => files.flatMap((file) => [...read(file).matchAll(/^\s*earlierLook\(\s*\w+,\s*([\s\S]*?)\);?$/gm)]
  .map((match) => `${file}: ${match[1].replace(/\s+/g, ' ').trim().replace(/,$/, '')}`));

/** The look a build of this web app shows by default (frontend/src/lib/refined.ts). */
export function shownDesign(source) {
  const found = [...new Set([...source.matchAll(/\?\? "(current|refined)";$/gm)].map((match) => match[1]))];
  const [design] = found;
  if (found.length !== 1) throw new Error('Cannot tell which design this web app shows by default');
  return design;
}

/** Opens the page in both looks and fails on any error. Always blocks. */
export const startSpec = 'tests/flows/start-both-looks.spec.ts';
/** Screen tests known to expect the earlier look, each with its cause. It excuses nothing by itself: live must be red too. */
export const knownList = 'tests/web-release-known.json';

/** Commits of the privacy redesign: the web app would describe rules main's server does not have. */
export const privacyStageA = (commits) => commits.filter((line) => /^\w+ privacy stage a\b/i.test(line));

export function serverIsMain(main) {
  const folder = join(mainCheckout, '.local/production-deploy');
  const records = Object.fromEntries(readdirSync(folder).filter((name) => name.endsWith('.verified'))
    .map((name) => [name.slice(0, -'.verified'.length), readFileSync(join(folder, name), 'utf8').trim()]));
  log(requireServer(serverRevision(main), records));
  log('This rests on the deploy records: a return to an older server made by hand, without a record, is not noticed.');
}

const GENERATE = `set -euo pipefail
(cd frontend && corepack pnpm install --frozen-lockfile >/dev/null && node scripts/i18n.mjs build)
n=0; for file in ${generated.join(' ')}; do cp "$file" "$SOCIALHUB_OUT/$n"; n=$((n + 1)); done`;

/** `main` with the web files of these commits on top, in order. */
function assemble(commits, main) {
  const kept = embeddedAt(main);
  const folder = mkdtempSync(join(tmpdir(), 'web-fix-'));
  try {
    const env = { ...process.env, GIT_INDEX_FILE: join(folder, 'index') };
    const plumb = (...args) => execFileSync('git', args, { encoding: 'utf8', env, maxBuffer: 1 << 28 }).trim();
    let head = main;
    const left = [];
    const files = [];
    for (const commit of commits) {
      const parents = git('rev-parse', `${commit}^@`).split('\n').filter(Boolean);
      if (parents.length !== 1) throw new Error(`${commit} is a merge; give the single commit of the fix`);
      const rows = git('diff-tree', '-r', '-z', '--no-renames', parents[0], commit).split('\0').filter(Boolean);
      const changed = rows.filter((_, n) => n % 2);
      const parts = fixFiles(changed, kept);
      left.push(...parts.left);
      files.push(...parts.web);
      // The commit reduced to its web files, so a conflict in an app file of the same commit cannot stop it.
      plumb('read-tree', parents[0]);
      for (const file of parts.web) {
        const [, mode, , blob] = rows[rows.indexOf(file) - 1].slice(1).split(' ');
        if (mode === '000000') plumb('update-index', '--force-remove', '--', file);
        else plumb('update-index', '--add', '--cacheinfo', `${mode},${blob},${file}`);
      }
      const only = plumb('commit-tree', plumb('write-tree'), '-p', parents[0], '-m', 'web files of the fix');
      let tree;
      try { tree = git('merge-tree', '--write-tree', '--no-messages', `--merge-base=${parents[0]}`, head, only); } catch (error) {
        throw new Error(`${commit.slice(0, 12)} does not fit the live version: ${String(error.stdout ?? error.message).split('\n').slice(1, 9).join(' ')}. Make the fix on origin/main.`);
      }
      head = plumb('commit-tree', tree, '-p', main, '-m', 'fixes so far');
    }
    const tree = git('rev-parse', `${head}^{tree}`);
    if (tree === git('rev-parse', `${main}^{tree}`)) throw new Error('This fix is already live');
    return { tree, left: [...new Set(left)], files: [...new Set(files)] };
  } finally { rmSync(folder, { recursive: true, force: true }); }
}

/** The release commit of these fixes on main. */
function fix(commits, reason, checkedAs = '') {
  oneChange(commits, reason);
  const main = sha('origin/main');
  const { left, files, tree: plain } = assemble(commits, main);
  let tree = plain;
  if (files.some((file) => file.startsWith(`${messages}/`))) {
    const folder = mkdtempSync(join(tmpdir(), 'web-fix-'));
    try {
      const draft = git('commit-tree', tree, '-p', main, '-m', 'Web fix before its generated files');
      execFileSync('scripts/e2b.sh', ['--revision', draft, '--timeout', '900', '--proof-dir', folder, 'shell', '--', 'bash', '-c', GENERATE], { stdio: ['ignore', 2, 2] });
      const env = { ...process.env, GIT_INDEX_FILE: join(folder, 'index') };
      const plumb = (...args) => execFileSync('git', args, { encoding: 'utf8', env }).trim();
      plumb('read-tree', tree);
      generated.forEach((file, n) => plumb('update-index', '--add', '--cacheinfo', `100644,${plumb('hash-object', '-w', '--no-filters', '--', join(folder, String(n)))},${file}`));
      tree = plumb('write-tree');
    } finally { rmSync(folder, { recursive: true, force: true }); }
  }
  const subject = git('log', '-1', '--format=%s', commits.at(-1));
  const revision = git('commit-tree', tree, '-p', main, '-m',
    `Web fix: ${subject}\n\n${reason ? `Released together: ${reason}\n\n` : ''}Web-Fix: ${commits.join(' ')}\nWeb-From: ${commits.at(-1)}${checkedAs ? `\nChecked-As: ${checkedAs}` : ''}`);
  webRelease(revision, main);
  git('tag', '-f', `web-release-${revision.slice(0, 12)}`, revision);
  log(`Web fix on the live version ${main.slice(0, 12)}: ${files.join(', ')}`);
  if (reason) log(`Several changes together, reason: ${reason}`);
  if (left.length) log(`Not part of this release, they stay for dev: ${left.join(', ')}`);
  const legal = files.filter((file) => /legal|privacy|terms|imprint/i.test(file));
  if (legal.length) log(`Files about privacy or legal texts, to be read before the release: ${legal.join(', ')}`);
  return revision;
}

function prepare(from, rehearsal, reason) {
  const main = sha('origin/main');
  if (!isSha(from) || !ancestor(main, from) || (!rehearsal && !ancestor(from, sha('origin/dev')))) throw new Error('Give a revision of dev that contains main');
  if (!rehearsal && checkStatus(from, tier1) !== 'success') throw new Error(`Missing Tier 1 success for ${from}`);
  if (!rehearsal) oneChange(git('rev-list', '--no-merges', `${main}..${from}`, '--', 'frontend/src').split('\n').filter(Boolean), reason);
  const kept = embeddedAt(main);
  const old = treeOf(main);
  const folder = mkdtempSync(join(tmpdir(), 'web-release-'));
  try {
    const env = { ...process.env, GIT_INDEX_FILE: join(folder, 'index') };
    const plumb = (...args) => execFileSync('git', args, { encoding: 'utf8', env, maxBuffer: 1 << 28 }).trim();
    plumb('read-tree', main);
    // Only in this temporary index: main's web app out, dev's in.
    plumb('rm', '-r', '-q', '-f', '--cached', '--ignore-unmatch', '--', ...webFiles);
    execFileSync('git', ['update-index', '-z', '--index-info'], { env, input: git('ls-tree', '-r', '-z', from, '--', ...webFiles) });
    for (const file of kept) {
      if (old[file]) plumb('update-index', '--add', '--cacheinfo', `100644,${old[file]},${file}`);
      else plumb('update-index', '--force-remove', '--', file);
    }
    const draft = plumb('commit-tree', plumb('write-tree'), '-p', main, '-m', 'Web release before its generated files');
    execFileSync('scripts/e2b.sh', ['--revision', draft, '--timeout', '900', '--proof-dir', folder, 'shell', '--', 'bash', '-c', GENERATE], { stdio: ['ignore', 2, 2] });
    generated.forEach((file, n) => plumb('update-index', '--add', '--cacheinfo', `100644,${plumb('hash-object', '-w', '--no-filters', '--', join(folder, String(n)))},${file}`));
    const commits = git('rev-list', '--count', `${main}..${from}`, '--', 'frontend/src').trim();
    const revision = plumb('commit-tree', plumb('write-tree'), '-p', main, '-m',
      `Web release: dev's web app (${commits} commits since main), server unchanged\n\n${reason ? `Released together: ${reason}\n\n` : ''}The files the server embeds stay main's: ${kept.length} files.\n\nWeb-From: ${from}`);
    webRelease(revision, main, rehearsal);
    git('tag', '-f', `web-release-${revision.slice(0, 12)}`, revision); // keeps the commit until it is merged
    log(`Web app of dev ${from}, over main ${main}. It brings these commits:\n${git('log', '--no-merges', '--format=  %h %s', `${main}..${from}`, '--', 'frontend/src')}`);
    const stageA = privacyStageA(git('log', '--no-merges', '--format=%h %s', `${main}..${from}`).split('\n'));
    log(stageA.length ? `ATTENTION: contains the privacy redesign (stage a); compare the Learn more page with main's server again: ${stageA.join('; ')}` : 'Privacy redesign (stage a): not in this dev revision');
    const legal = git('diff', '--name-only', main, revision, '--', 'frontend').split('\n').filter((file) => /legal|privacy|terms|imprint/i.test(file));
    log(`Changed files about privacy or legal texts, to be read before the release: ${legal.join(', ') || 'none'}`);
    log(`Kept from main, because the server embeds them: ${kept.filter((file) => old[file] !== treeOf(from)[file]).join(', ') || 'nothing differs'}`);
    return revision;
  } finally { rmSync(folder, { recursive: true, force: true }); }
}

/** A commit with the test tooling of this checkout: an older version then runs its own tests in the same way. */
function withTooling(commit) {
  const folder = mkdtempSync(join(tmpdir(), 'web-check-'));
  try {
    const env = { ...process.env, GIT_INDEX_FILE: join(folder, 'index') };
    const plumb = (...args) => execFileSync('git', args, { encoding: 'utf8', env }).trim();
    plumb('read-tree', commit);
    for (const file of ['scripts/e2b/suite.sh', 'scripts/e2b/web-stack.sh']) {
      const [mode, , blob] = plumb('ls-tree', 'HEAD', '--', file).split(/\s+/);
      plumb('update-index', '--add', '--cacheinfo', `${mode},${blob},${file}`);
    }
    return plumb('commit-tree', plumb('write-tree'), '-p', commit, '-m', `Web check of ${commit}`);
  } finally { rmSync(folder, { recursive: true, force: true }); }
}

/** Splits into at most 12 machines. */
const spread = (items, size) => { const count = Math.min(12, Math.ceil(items.length / size)); return Array.from({ length: count }, (_, n) => items.filter((_, i) => i % count === n)); };

/**
 * The screen tests of a release and what their red results mean. Everything it needs is given, so the rules are tested
 * with made-up machines (web-release.test.mjs). `machine(side, args)` runs one test machine.
 */
export async function screenCheck({ parts, machine, guarded, causes, list = { tests: [] }, note = log }) {
  const runs = await Promise.all(parts.map(({ name, args, done }) => runPart(() => machine('release', args), { name, note, ...(done && { done }) }).then((one) => ({ name, ...one }))));
  const problems = runs.filter(({ complete }) => !complete).map(({ name, code, attempts }) => `${name} gave no complete result after ${attempts} machines (exit ${code})`);
  // A unit test that a green machine passed on its second try is no red result; in a red one it always blocks.
  const isUnit = (id) => id.startsWith('tests/unit/');
  const red = new Map(runs.flatMap((one) => [...one.red].filter(([id]) => one.code !== 0 || !isUnit(id))));
  const unit = [...red.keys()].filter(isUnit);
  problems.push(...unit.map((id) => `unit test: ${id}`));
  const screens = [...red.keys()].filter((id) => !unit.includes(id));
  for (const { name, complete, code, red: own } of runs) if (complete && code !== 0 && !own.size) problems.push(`${name} failed without naming a test`);
  // Something already blocks for certain: say so now instead of after the repeats.
  if (problems.length) return { ok: false, problems, tests: screens.map((id) => ({ id, blocks: true, kind: 'not repeated', why: 'red, not repeated because the check stops anyway' })) };
  if (screens.length) note(`${screens.length} red tests; repeating only these, on the release and on the live version`);
  const tests = await judge({
    red: screens, guarded, known: (id) => causes(red.get(id)), overdue: (id) => isOverdue(list, id),
    repeat: (side, ids, times) => Promise.all(groups(ids).map((some, n) => runPart(() => machine(side, ['repeat-web', ...selection(some, times)]), { name: `repeat ${side} ${n + 1}`, note }))),
  });
  return { ok: !tests.some(({ blocks }) => blocks), problems, tests };
}

const recordOf = (revision) => join(state, 'web-checks', `${revision}.json`);
const save = (record) => { mkdirSync(join(state, 'web-checks'), { recursive: true, mode: 0o700 }); writeFileSync(recordOf(record.sha), JSON.stringify(record, null, 2), { mode: 0o600 }); };
export const guardedBy = (words) => { const pattern = new RegExp(words, 'i'); return (id) => pattern.test(id.replace(/ \[[\w-]+\]$/, '')); };

async function check(revision, rehearsal, receipt) {
  // Fails when the message is not Marco's or was not sent to this chat.
  if (receipt) log(`Screen tests only report, by Marco's message: ${execFileSync('python3', [ownerMessage, 'verify', receipt], { encoding: 'utf8' }).trim()}`);
  const main = sha('origin/main');
  const from = webRelease(revision, main, rehearsal);
  if (!from) throw new Error('Make the release with: web-release.mjs fix COMMIT');
  const single = fixesIn(messageOf(revision));
  const checkedAs = messageOf(revision).match(/^Checked-As: ([0-9a-f]{40})$/m)?.[1];
  serverIsMain(main);
  if (!ancestor(sha('origin/dev'), 'HEAD') || git('status', '--porcelain', '--untracked-files=no')) throw new Error('Run this from a clean checkout of origin/dev');
  if (!single && !rehearsal && !ancestor(revision, sha('origin/dev'))) throw new Error('Land its merge on dev first (git merge -s ours, scripts/ci-submit.sh), or add --rehearsal');
  const settings = JSON.parse(readFileSync('tests/release-selection.json', 'utf8')).web_fix;
  // GitHub only takes a status for a commit it has; the tag brings it there without touching a branch.
  if (single && !rehearsal) git('push', '--quiet', 'origin', `${revision}:refs/tags/ci-candidate/${revision}`);
  const report = (...args) => { if (!rehearsal) status(revision, tier1, ...args); };
  const started = new Date();
  const folder = mkdtempSync(join(tmpdir(), 'web-release-'));
  let specs;
  try {
    git('worktree', 'add', '--quiet', '--detach', join(folder, 'release'), revision);
    specs = execFileSync('node', [resolve('scripts/ci/affected.mjs'), main, revision, 'web', ...(single ? ['--release'] : [])], { cwd: join(folder, 'release'), encoding: 'utf8' }).split('\n').filter(Boolean);
  } finally {
    try { git('worktree', 'remove', '--force', join(folder, 'release')); } catch { /* never added */ }
    rmSync(folder, { recursive: true, force: true });
  }
  const has = (spec) => Boolean(git('ls-tree', '--name-only', revision, `frontend/${spec}`).trim());
  if (single) {
    const missing = settings.screens.filter((spec) => !has(spec));
    if (missing.length) throw new Error(`Core screen tests are missing in this release: ${missing.join(', ')}`);
    specs = checkedAs ? [] : [...new Set([...specs, ...settings.screens])];
  } else if (!specs.length) throw new Error('No spec was selected for a web release');
  if (!has(startSpec)) throw new Error(`frontend/${startSpec} is missing in this release`);
  specs = specs.filter((spec) => !spec.endsWith(startSpec));
  const shards = spread(specs, 30);
  log(`${single ? 'Web fix' : 'Web release'} ${revision.slice(0, 12)} over main ${main.slice(0, 12)}: ${specs.length} specs on ${shards.length} machines`);
  report('pending', 'Web release: checks in progress');
  // The specs set the earlier look by themselves; a release is tested in the one its build shows.
  const design = shownDesign(git('show', `${revision}:frontend/src/lib/refined.ts`));
  log(`Screen tests run in the look users get: ${design}`);
  if (design === 'refined') {
    const kept = earlierLooks(git('ls-tree', '-r', '--name-only', revision, '--', 'frontend/tests').split('\n').filter((file) => file.endsWith('.spec.ts')), (file) => git('show', `${revision}:${file}`));
    log(`Tests that keep the earlier look, to be read before the release (${kept.length}):${kept.map((line) => `\n  ${line}`).join('') || ' none'}`);
    const wrong = kept.filter((line) => line.startsWith('frontend/tests/real/'));
    if (wrong.length) throw new Error(`Real-backend tests must run in the look users get: ${wrong.join('; ')}`);
  }
  const versions = { release: withTooling(revision), live: withTooling(main) };
  const machine = (side, args) => processOutput('scripts/e2b.sh', ['--revision', versions[side], '--timeout', '1200', '--design', design, ...args]);
  const known = (() => { try { return JSON.parse(git('show', `${revision}:frontend/${knownList}`)); } catch { return []; } })();
  const sensitive = guardedBy(settings.guarded);
  // The start test, types, unit tests and build always block, so a red start test counts as sensitive.
  const parts = [
    { name: 'build', args: ['frontend'], done: ({ code }) => code === 0 },
    { name: 'start', args: ['tier1-web', startSpec, '--skip-quarantined'] },
    ...shards.map((part, n) => ({ name: `screens ${n + 1}/${shards.length}`, args: ['tier1-web', ...part, '--skip-quarantined'] })),
  ];
  // One fix: the real server is tested at the same time, not afterwards.
  const real = single && !checkedAs && !rehearsal ? processOutput('node', ['scripts/ci/promote-server.mjs', revision, '--check']) : Promise.resolve({ code: 0 });
  const [screens, server] = await Promise.all([screenCheck({
    parts, machine, list: readList(), guarded: (id) => id.startsWith(startSpec) || sensitive(id),
    causes: (at) => known.find((entry) => at.includes(entry.test))?.reason,
  }), real]);
  for (const problem of screens.problems) log(`  BLOCKS: ${problem}`);
  for (const { id, blocks, why } of screens.tests) log(`  ${blocks ? receipt ? 'RED, reported only' : 'BLOCKS' : 'does not block'}: ${id} (${why})`);
  for (const test of rehearsal ? [] : screens.tests.filter(({ kind }) => kind === 'unstable')) {
    const entry = await changeList((list) => noted(list, { id: test.id, why: test.why, release: revision, owner: ownerOfTest({ id: test.id }) }));
    log(`  on the repair list: ${test.id}, owner ${entry.owner}, repair by ${entry.due}`);
  }
  unstableReport(readList()).forEach((line) => log(line));
  const start = screens.tests.some(({ id, blocks }) => blocks && id.startsWith(startSpec));
  const green = !screens.problems.length && !start && (Boolean(receipt) || screens.ok) && server.code === 0;
  const record = { sha: revision, main, fixes: single, checked_as: checkedAs, finished: git('log', '-1', '--format=%cI', from), started: started.toISOString(), ended: new Date().toISOString(),
    green, rehearsal, specs: specs.length, real: server.code, problems: screens.problems, tests: screens.tests, files: git('diff', '--name-only', '--no-renames', main, revision).split('\n') };
  const blocking = screens.tests.filter(({ blocks }) => blocks).length;
  if (checkedAs && green) carryOver(checkedAs, revision, main);
  save(record);
  report(green ? 'success' : 'failure', `Web release: ${blocking} blocking screen tests${receipt ? ' (reported only)' : ''}, ${screens.problems.length} problems, real server ${single ? server.code : 'checked separately'}`);
  log(`Web release ${rehearsal ? 'rehearsal' : 'check'} ${green ? 'success' : 'failure'} ${revision} (${Math.round((Date.now() - started) / 60_000)} min; screens ${screens.ok ? 0 : 1}, real server ${server.code})`);
  if (green && single && !rehearsal) log(`Next: node scripts/ci/promote-server.mjs ${revision} --release, publish, then merge main into dev`);
  process.exitCode = green ? 0 : 1;
}

/** The earlier green check of the same fix on the main before: may it count for the new main? */
export function reusable(before, { fixes, main, live }) {
  if (!before?.green || before.rehearsal || !before.fixes || before.checked_as) throw new Error('Only a fix with its own complete green check can be refreshed');
  if (before.fixes.join() !== fixes.join()) throw new Error('Not the same fix');
  if (before.main === main) throw new Error('Main has not moved; release it as it is');
  if (!untouched(before.files, live)) throw new Error(`What went live meanwhile touches the same files (${before.files.filter((file) => live.includes(file)).join(', ')}); make it new with: web-release.mjs fix`);
}
const readRecord = (revision) => { try { return JSON.parse(readFileSync(recordOf(revision), 'utf8')); } catch { return null; } };
const liveSince = (before, main) => {
  if (!ancestor(before.main, main)) throw new Error('Main does not contain the version that was checked');
  const commits = git('rev-list', `${before.main}..${main}`).split('\n');
  if (!commits.every((commit) => fixesIn(messageOf(commit)))) throw new Error('More than single web fixes went live meanwhile; make and check it new');
  return git('diff', '--name-only', '--no-renames', before.main, main).split('\n').filter(Boolean);
};
function refresh(old) {
  const before = readRecord(old);
  const main = sha('origin/main');
  const fixes = fixesIn(messageOf(old)) ?? [];
  reusable(before, { fixes, main, live: liveSince(before, main) });
  return fix(fixes, messageOf(old).match(/^Released together: (.+)$/m)?.[1], old);
}
/** The real-server result of the same fix, checked over the main before, becomes the record of the new release. */
function carryOver(old, revision, main) {
  reusable(readRecord(old), { fixes: fixesIn(messageOf(revision)), main, live: liveSince(readRecord(old), main) });
  const file = (commit) => join(state, 'promotions', `${commit}.json`);
  const passed = JSON.parse(readFileSync(file(old), 'utf8'));
  if (passed.status !== 'passed') throw new Error(`The real-server check of ${old} did not pass`);
  writeFileSync(file(revision), JSON.stringify({ ...passed, sha: revision, previous_sha: main, checked_as: old }, null, 2), { mode: 0o600 });
}

/** finished -> check started -> live, for each fix. */
export function timeLine({ sha: revision, finished: done, started, green }, live) {
  const minutes = (from, to) => Math.round((new Date(to) - new Date(from)) / 60_000);
  return `${revision.slice(0, 12)} finished ${done}, check started ${started}, ${live ? `live ${live}: ${minutes(done, live)} min${minutes(done, live) > 60 ? ', OVER THE 60-MINUTE TARGET' : ''}` : green ? 'green, not live yet' : 'not green'}`;
}
function times() {
  const folder = join(state, 'web-checks');
  const records = (() => { try { return readdirSync(folder); } catch { return []; } })().map((file) => JSON.parse(readFileSync(join(folder, file), 'utf8'))).filter(({ fixes, rehearsal }) => fixes && !rehearsal);
  for (const record of records.sort((a, b) => a.started.localeCompare(b.started))) {
    // deploy-web.sh writes this file right before it switches the live page to the release.
    const live = (() => { try { return statSync(join(state, 'web-release-kit', record.sha, 'before')).mtime.toISOString(); } catch { return null; } })();
    log(timeLine(record, live));
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const rehearsal = process.argv.includes('--rehearsal');
  const args = process.argv.slice(2).filter((arg) => arg !== '--rehearsal');
  const option = (name) => { const at = args.indexOf(name); return at < 0 ? undefined : args.splice(at, 2)[1] ?? ''; };
  const receipt = option('--screens-report');
  if (receipt !== undefined && !/^[0-9a-f]{16}$/.test(receipt)) throw new Error('--screens-report needs the receipt of Marco\'s message');
  const reason = option('--together');
  const [command, ...rest] = args;
  const [revision] = rest;
  const full = rest.length > 0 && rest.every(isSha);
  fetchBranches();
  if (command === 'fix' && full) console.log(fix(rest, reason));
  else if (command === 'refresh' && full && rest.length === 1) console.log(refresh(revision));
  else if (command === 'prepare' && rest.length <= 1) console.log(prepare(revision ?? sha('origin/dev'), rehearsal, reason));
  else if (command === 'check' && full && rest.length === 1) await check(revision, rehearsal, receipt);
  else if (command === 'times' && !rest.length) times();
  else throw new Error('usage: web-release.mjs fix COMMIT... [--together "REASON"] | check RELEASE_SHA [--rehearsal] [--screens-report RECEIPT] | refresh RELEASE_SHA | prepare [DEV_SHA] [--together "REASON"] | times');
}
