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
// The server embeds some files of frontend/ (its texts and emails, the story prompts, the interests). Those stay
// main's, or the next server build from main would send dev's emails with main's code.
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, posix, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { ancestor, checkStatus, fetchBranches, git, isSha, log, mainCheckout, processOutput, sha, status, tier1 } from './github.mjs';
import { failingTests, verdict } from './web-red.mjs';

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
  const from = git('log', '-1', '--format=%B', revision).match(trailer)?.[1];
  if (!from) return null;
  if (git('rev-parse', `${revision}^@`).trim() !== main) throw new Error('A web-only release is one commit directly on origin/main');
  if (!rehearsal && (!ancestor(from, sha('origin/dev')) || checkStatus(from, tier1) !== 'success')) throw new Error(`${from} is not a dev revision with a green Tier 1`);
  const [before, dev, release] = [main, from, revision].map(treeOf);
  const wrong = problems({ changed: git('diff', '--name-only', '--no-renames', main, revision).split('\n').filter(Boolean), main: before, dev, release, kept: embeddedAt(main) });
  if (languages(before) !== languages(release)) wrong.push('the languages differ, and the server embeds the list of languages');
  if (wrong.length) throw new Error(`Not a web-only release: ${wrong.slice(0, 12).join('; ')}${wrong.length > 12 ? `; ${wrong.length - 12} more` : ''}`);
  return from;
}

/** The revision production's server must run: main's newest that is not itself a web-only release. */
export function serverRevision(main, messageOf = (commit) => git('log', '-1', '--format=%B', commit), parentOf = (commit) => sha(`${commit}^`)) {
  let commit = main;
  while (trailer.test(messageOf(commit))) commit = parentOf(commit);
  return commit;
}

/** Stops unless the newest finished production deploy is main's server. The deploy writes `<revision>.verified` with
 * its time only after that server runs and passed its checks; the server itself does not say which revision it is. */
export function requireServer(expected, records) {
  const newest = Object.entries(records).sort(([, a], [, b]) => a.localeCompare(b)).at(-1);
  if (newest?.[0] !== expected) throw new Error(`Production's server is ${newest?.[0] ?? 'unknown'} by its last deploy record, not main's ${expected}`);
  return `Production's server runs main's code ${expected.slice(0, 12)} (deployed and checked ${newest[1]})`;
}
/** A machine that failed before its first check says nothing about the release. A run that got further is never repeated. */
export const neverTested = ({ code, text }) => code !== 0 && !/=== (CI test selection|web lint|web unit)/.test(text);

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
/** Screen tests known to expect the earlier look: a plain list to read, it excuses nothing by itself. */
export const knownList = 'tests/web-release-known.json';

/** Whether the check is green. `start`: exit code of the start test; `screens`: of the other screen tests. */
export const releaseGreen = ({ build, start, screens, reportOnly }) => build === 0 && start === 0 && (reportOnly || screens === 0);

/** The failing screen tests, each with its reason from the known list or marked as not looked at yet. */
export const explained = (failing, known) => failing.map((test) => `${test}: ${known.find((entry) => test.includes(entry.test))?.reason ?? 'NOT ON THE KNOWN LIST, nobody has looked at it'}`);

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

function prepare(from, rehearsal) {
  const main = sha('origin/main');
  if (!isSha(from) || !ancestor(main, from) || (!rehearsal && !ancestor(from, sha('origin/dev')))) throw new Error('Give a revision of dev that contains main');
  if (!rehearsal && checkStatus(from, tier1) !== 'success') throw new Error(`Missing Tier 1 success for ${from}`);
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
      `Web release: dev's web app (${commits} commits since main), server unchanged\n\nThe files the server embeds stay main's: ${kept.length} files.\n\nWeb-From: ${from}`);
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

async function check(revision, rehearsal, receipt) {
  // Fails when the message is not Marco's or was not sent to this chat.
  if (receipt) log(`Screen tests only report, by Marco's message: ${execFileSync('python3', [ownerMessage, 'verify', receipt], { encoding: 'utf8' }).trim()}`);
  const main = sha('origin/main');
  const from = webRelease(revision, main, rehearsal);
  if (!from) throw new Error('Make the release with: web-release.mjs prepare');
  serverIsMain(main);
  if (!ancestor(sha('origin/dev'), 'HEAD') || git('status', '--porcelain', '--untracked-files=no')) throw new Error('Run this from a clean checkout of origin/dev');
  if (!rehearsal && !ancestor(revision, sha('origin/dev'))) throw new Error('Land its merge on dev first (git merge -s ours, scripts/ci-submit.sh), or add --rehearsal');
  const report = (...args) => { if (!rehearsal) status(revision, tier1, ...args); };
  const folder = mkdtempSync(join(tmpdir(), 'web-release-'));
  let specs;
  try {
    git('worktree', 'add', '--quiet', '--detach', join(folder, 'release'), revision);
    specs = execFileSync('node', [resolve('scripts/ci/affected.mjs'), main, revision, 'web'], { cwd: join(folder, 'release'), encoding: 'utf8' }).split('\n').filter(Boolean);
  } finally {
    try { git('worktree', 'remove', '--force', join(folder, 'release')); } catch { /* never added */ }
    rmSync(folder, { recursive: true, force: true });
  }
  if (!specs.length) throw new Error('No spec was selected for a web release');
  if (!git('ls-tree', '--name-only', revision, `frontend/${startSpec}`).trim()) throw new Error(`frontend/${startSpec} is missing in this release`);
  specs = specs.filter((spec) => !spec.endsWith(startSpec));
  const count = Math.min(12, Math.ceil(specs.length / 30));
  const shards = Array.from({ length: count }, (_, n) => specs.filter((_, i) => i % count === n));
  log(`Web release ${revision.slice(0, 12)} (dev's web app ${from.slice(0, 12)}) over main ${main.slice(0, 12)}: ${specs.length} specs in ${count} sandboxes`);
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
  const run = async (commit, part) => {
    for (let n = 1; ; n++) {
      const result = await processOutput('scripts/e2b.sh', ['--revision', commit, '--timeout', '1200', '--design', design, 'tier1-web', ...part, '--skip-quarantined']);
      if (n === 3 || !neverTested(result)) return result;
      log('A test machine stopped before its first check; starting it again');
    }
  };
  const [build, start, ...runs] = await Promise.all([processOutput('scripts/e2b.sh', ['--revision', revision, '--timeout', '1200', 'frontend']), run(revision, [startSpec]), ...shards.map((part) => run(revision, part))]);
  const { code, red } = await verdict(runs, specs, (failed) => run(main, failed), (tests) => log(`${tests.length} failing tests; checking them on main`));
  if (red.length) log(`Already red on main, not blocking: ${red.join(', ')}`);
  if (code !== 0) {
    const known = (() => { try { return JSON.parse(git('show', `${revision}:frontend/${knownList}`)); } catch { return []; } })();
    const failing = [...new Set(runs.flatMap(({ text }) => failingTests(text)))];
    log(`Failing screen tests (${failing.length}), ${receipt ? 'reported only' : 'blocking'}:${explained(failing, known).map((line) => `\n  ${line}`).join('')}`);
    const unfinished = runs.filter((one) => ![0, 1].includes(one.code)).length;
    if (unfinished) log(`${unfinished} screen test machines gave no complete result`);
  }
  const green = releaseGreen({ build: build.code, start: start.code, screens: code, reportOnly: Boolean(receipt) });
  report(green ? 'success' : 'failure', `Web release: build ${build.code}, start ${start.code}, specs ${code}${receipt ? ' (reported only)' : ''}${red.length ? `, ${red.length} red on main too` : ''}`);
  log(`Web release ${rehearsal ? 'rehearsal' : 'check'} ${green ? 'success' : 'failure'} ${revision} (build ${build.code}, start in both looks ${start.code}, specs ${code}${receipt ? ', reported only' : ''})`);
  process.exitCode = green ? 0 : 1;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const rehearsal = process.argv.includes('--rehearsal');
  const args = process.argv.slice(2).filter((arg) => arg !== '--rehearsal');
  const at = args.indexOf('--screens-report');
  const [, receipt] = at < 0 ? [] : args.splice(at, 2);
  if (at >= 0 && !/^[0-9a-f]{16}$/.test(receipt ?? '')) throw new Error('--screens-report needs the receipt of Marco\'s message');
  const [command, revision, ...extra] = args;
  if (!['prepare', 'check'].includes(command) || extra.length || (command === 'check' && !isSha(revision ?? ''))) throw new Error('usage: web-release.mjs prepare [DEV_SHA] | check RELEASE_SHA [--rehearsal] [--screens-report RECEIPT]');
  fetchBranches();
  if (command === 'prepare') console.log(prepare(revision ?? sha('origin/dev'), rehearsal));
  else await check(revision, rehearsal, receipt);
}
