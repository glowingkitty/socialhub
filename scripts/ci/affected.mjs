import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { basename } from 'node:path';
import { fixesRedFrom, platformsFor, selectTests } from './apple-select.mjs';

const git = (...args) => execFileSync('git', args, { encoding: 'utf8' });
const [base, head, platform] = process.argv.slice(2).filter((arg) => !arg.startsWith('--'));
if (![base, head].every((sha) => /^[0-9a-f]{40}$/.test(sha))) throw new Error('Expected base and candidate SHAs');
if (git('rev-parse', 'HEAD').trim() !== head) throw new Error('Checkout differs from candidate');
const paths = (text) => text.split('\0').filter(Boolean);
const changed = paths(git('diff', '--name-only', '-z', '--no-renames', base, head));
const files = paths(git('ls-files', '-z'));
const words = (value) => value.replace(/([a-z])([A-Z])/g, '$1 $2').toLowerCase().split(/[^a-z0-9]+/)
  .filter((word) => word.length > 2 && !['tests', 'test', 'spec', 'view', 'views', 'model', 'screen', 'social', 'hub', 'swift'].includes(word))
  .map((word) => word.replace(/s$/, ''));
const relates = (file, sources) => {
  const name = basename(file).replace(/(UI)?Tests\.swift$|\.spec\.ts$/g, '');
  const features = words(name);
  return sources.some((source) => {
    const tokens = new Set(words(source));
    return features.length && features.every((token) => tokens.has(token));
  });
};

/** Test methods whose body a change touched (and tests calling a touched helper); null: whole file. */
function changedTestMethods(file) {
  const code = readFileSync(file, 'utf8');
  if (!git('ls-tree', base, '--', file).trim()) return null;
  const diff = git('diff', '--unified=0', base, head, '--', file);
  const hunks = Array.from(diff.matchAll(/^@@ .* \+(\d+)(?:,(\d+))? @@/gm));
  const methods = Array.from(code.matchAll(/^[ \t]*(?:(?:override|private)\s+)*func\s+(\w+)\s*\(/gm), (method) => ({
    name: method[1], line: code.slice(0, method.index).split('\n').length,
  }));
  const lines = code.split('\n');
  const touched = new Set();
  const separator = /^\s*(?:$|\/\/.*|#(?:if|elseif|else|endif)\b.*)$/;
  for (const [, start, length] of hunks) {
    let first = Number(start);
    let last = first + Math.max(1, Number(length ?? 1)) - 1;
    while (first < last && separator.test(lines[first - 1] ?? '')) first++;
    while (last > first && separator.test(lines[last - 1] ?? '')) last--;
    const index = methods.findLastIndex((method) => method.line <= first);
    const method = methods[index];
    if (!method || last >= (methods[index + 1]?.line ?? Infinity)) return null;
    touched.add(method.name);
  }
  const selected = new Set();
  const visited = new Set();
  while (touched.size) {
    const [name] = touched;
    touched.delete(name);
    if (visited.has(name)) continue;
    visited.add(name);
    if (name.startsWith('test')) { selected.add(name); continue; }
    const calls = new RegExp(`\\b${name}\\s*\\(`);
    for (const [position, method] of methods.entries()) {
      const end = (methods[position + 1]?.line ?? lines.length + 1) - 1;
      if (lines.slice(method.line, end).some((line) => calls.test(line))) touched.add(method.name);
    }
  }
  return selected.size ? [...selected] : null;
}

if (platform === 'web' || platform === 'real') {
  const directory = platform === 'real' ? 'real' : '(components|flows)';
  const browser = files.filter((p) => new RegExp(`^frontend/tests/${directory}/.*[.]spec[.]ts$`).test(p));
  const sources = changed.filter((p) => /^frontend\/src\//.test(p));
  const shared = changed.some((p) => /^frontend\/(?:[^/]+\.(?:json|yaml|ts)|src\/(?:main\.|lib\/(?:router\.|types\.|backend\/))|tests\/(?!components\/|flows\/|unit\/|real\/))/.test(p));
  // A shared file (app shell, router, types, config) maps to the specs named after the changed
  // paths' areas, not to every spec (owner, 23 Dec 2026); the rest is left to the nightly run.
  const areaSources = shared ? changed.filter((p) => /^frontend\//.test(p)) : sources;
  const direct = browser.filter((p) => changed.includes(p));
  const related = browser.filter((p) => !direct.includes(p) && relates(p, areaSources));
  const smoke = browser.filter((p) => /\/hash-navigation\.spec\.ts$/.test(p) && !direct.includes(p) && !related.includes(p));
  const limit = Number(process.env.SOCIALHUB_WEB_SPEC_LIMIT ?? 60);
  const wanted = [...direct, ...related];
  const specs = [...wanted.slice(0, Math.max(0, limit - 1)), ...((sources.length || shared) && (shared || wanted.length === 0) ? smoke : [])];
  if (wanted.length > limit - 1) console.error(`${wanted.length - (limit - 1)} more ${platform} spec(s) left to the nightly run`);
  for (const spec of specs) console.log(spec.replace(/^frontend\//, ''));
} else if (platform === 'platforms' || platform !== 'kit') {
  // iPhone, Mac and Watch: the shared selection (scripts/ci/apple-select.mjs, config in
  // tests/apple-selection.json). Prints test ids; --report prints the whole decision as JSON.
  const config = JSON.parse(readFileSync('tests/apple-selection.json', 'utf8'));
  if (platform === 'platforms') {
    console.log(JSON.stringify(platformsFor(config, changed)));
  } else {
    if (!config.platforms[platform]) throw new Error('Unknown platform');
    const plan = platformsFor(config, changed)[platform];
    const knownRed = new Map((process.env.SOCIALHUB_KNOWN_RED ?? '').split('\n').filter(Boolean)
      .map((line) => { const [id, owner = ''] = line.split('='); return [id, owner]; }));
    const decision = plan?.test ? selectTests({
      config, platform, changed, files, read: (file) => readFileSync(file, 'utf8'),
      changedMethods: (file) => changedTestMethods(file),
      fixesRed: fixesRedFrom(git('log', '--format=%B', `${base}..${head}`)), knownRed,
    }) : { tests: [], deferred: [], red: [], reasons: {} };
    if (process.argv.includes('--report')) console.log(JSON.stringify({ platform, build: Boolean(plan), ...decision }));
    else for (const test of decision.tests) console.log(test);
  }
} else {
  const unit = platform === 'kit';
  const directory = { ios: 'SocialHubUITests', mac: 'SocialHubMacUITests', watch: 'SocialHubWatchUITests', kit: 'SocialHubKit/Tests/SocialHubKitTests' }[platform];
  if (!directory) throw new Error('Unknown platform');
  const sources = changed.filter((p) => p.startsWith('apple/') && p.includes('/Sources/')
    && (platform !== 'watch' || /^apple\/(?:SocialHubWatch|SocialHubKit)\//.test(p)));
  const macShared = platform === 'mac'
    ? (readFileSync('apple/project.yml', 'utf8').split('  SocialHubMacUITests:')[1]?.split('    dependencies:')[0] ?? '')
      .matchAll(/- path: (SocialHubUITests\/\w+\.swift)/g)
    : [];
  const sharedPaths = new Set(Array.from(macShared, (match) => `apple/${match[1]}`));
  const candidates = files.filter((p) => (p.startsWith(`apple/${directory}/`) || sharedPaths.has(p)) && p.endsWith('.swift'));
  const coreOrProject = changed.some((p) => /^apple\/(?:project\.yml|CoreHeaders\/)|^crates\/socialhub-(?:apple|client)-core\//.test(p));
  const shared = coreOrProject || (platform !== 'watch' && sources.some((p) => /^apple\/SocialHub\/Sources\/(?:Shell|App)\//.test(p)));
  const composer = sources.some((file) => /\/(?:MessageComposer|ComposerActionRow)\.swift$/.test(file));
  const iosAttachmentCase = 'testChatAndPostOpenTheSystemAttachmentMenu';
  const matchingComposer = new Map([
    ['ComposerSurfaceUITests.swift', ['testChatAndPostFieldSurfacesInLightAndDark',
      ...(platform === 'ios' ? [iosAttachmentCase] : [])]],
    ['ChatsUITests.swift', ['testComposerDocksToTheSoftwareKeyboard']],
  ]);
  const named = candidates.filter((p) => composer && matchingComposer.has(basename(p)));
  const sourceNames = sources.map((file) => basename(file)).filter((name) => !composer || name !== 'ChatScreen.swift');
  const direct = candidates.filter((p) => changed.includes(p) || named.includes(p) || relates(p, sourceNames));
  const launch = new Map([
    ['ShellUITests.swift', 'testColdLaunchReachesTheAppShell'],
    ['WideShellControlsUITests.swift', 'testWideShellLayoutHoverAndKeyboard'],
  ]);
  let smoke;
  const fallback = unit ? /\/(?:Chats|Models|PeopleProfile)Tests\.swift$/ : /\/(?:Shell|WideShellControls|WatchShell|WatchNavigation)(?:UI)?Tests\.swift$/;
  if (shared || (sources.length && direct.length === 0)) {
    smoke = candidates.find((p) => launch.has(basename(p))) ?? candidates.find((p) => fallback.test(p)) ?? candidates.find((p) => /Tests\.swift$/.test(p));
    if (smoke && !direct.includes(smoke)) direct.push(smoke);
  }
  for (const file of direct) {
    const code = readFileSync(file, 'utf8');
    const classes = Array.from(code.matchAll(/^\s*(?:(?:final|private)\s+)*(?:class|struct)\s+(\w*Tests)\b/gm));
    if (unit || !changed.includes(file) || classes.length !== 1) {
      const explicit = changed.includes(file) ? undefined
        : named.includes(file) ? matchingComposer.get(basename(file))
          : file === smoke && launch.has(basename(file)) ? [launch.get(basename(file))] : undefined;
      for (const [, name] of classes) {
        if (explicit) for (const method of explicit) console.log(`${name}/${method}`);
        else console.log(name);
      }
      continue;
    }
    const diff = git('diff', '--unified=0', base, head, '--', file);
    const hunks = Array.from(diff.matchAll(/^@@ .* \+(\d+)(?:,(\d+))? @@/gm));
    const methods = Array.from(code.matchAll(/^[ \t]*(?:(?:override|private)\s+)*func\s+(\w+)\s*\(/gm), (method) => ({
      name: method[1], line: code.slice(0, method.index).split('\n').length,
    }));
    const selected = new Set();
    const lines = code.split('\n');
    const changedMethods = new Set();
    const separator = /^\s*(?:$|\/\/.*|#(?:if|elseif|else|endif)\b.*)$/;
    for (const [, start, length] of hunks) {
      let first = Number(start);
      let last = first + Math.max(1, Number(length ?? 1)) - 1;
      while (first < last && separator.test(lines[first - 1] ?? '')) first++;
      while (last > first && separator.test(lines[last - 1] ?? '')) last--;
      const index = methods.findLastIndex((method) => method.line <= first);
      const method = methods[index];
      if (!method || last >= (methods[index + 1]?.line ?? Infinity)) {
        changedMethods.clear();
        break;
      }
      changedMethods.add(method.name);
    }
    const visited = new Set();
    while (changedMethods.size) {
      const [name] = changedMethods;
      changedMethods.delete(name);
      if (visited.has(name)) continue;
      visited.add(name);
      if (name.startsWith('test')) {
        selected.add(name);
        continue;
      }
      const calls = new RegExp(`\\b${name}\\s*\\(`);
      for (const [position, method] of methods.entries()) {
        const end = (methods[position + 1]?.line ?? lines.length + 1) - 1;
        if (lines.slice(method.line, end).some((line) => calls.test(line))) changedMethods.add(method.name);
      }
    }
    if (selected.size) {
      for (const method of selected) {
        if (platform !== 'ios' && method === iosAttachmentCase && basename(file) === 'ComposerSurfaceUITests.swift') continue;
        console.log(`${classes[0][1]}/${method}`);
      }
    } else console.log(classes[0][1]);
  }
}
