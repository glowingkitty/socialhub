// Shrink-only quarantine of known failing tests (owner decision, 22 Dec 2026).
//
// tests/quarantine.json lists tests that already failed when the list was created. They still run
// and are reported, but their failure alone does not block Tier 1, promotion or TestFlight. Every
// other failure blocks. The list can only shrink: a commit may remove entries but never add one.
// Core flows (tests/core-flows.json) can never be listed.
//
//   node scripts/ci/quarantine.mjs check [BASE]        validate, and refuse growth against BASE (git ref)
//   node scripts/ci/quarantine.mjs skip apple|web|real  quarantined ids for the Tier 1 selection
//   node scripts/ci/quarantine.mjs grep web|real        a Playwright --grep-invert pattern of their titles
//   node scripts/ci/quarantine.mjs report               counts per area, class and owner
import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

export const quarantinePath = 'tests/quarantine.json';
export const corePath = 'tests/core-flows.json';
export const areasPath = 'docs/areas.json';
const classes = new Set(['outdated', 'bug', 'flaky', 'infra', 'triage']);
const suites = new Set(['apple', 'web', 'rust']);

const readJson = (text) => JSON.parse(text);
export const load = (path = quarantinePath) => existsSync(path) ? readJson(readFileSync(path, 'utf8')) : { tests: [] };
export const loadCore = (path = corePath) => readJson(readFileSync(path, 'utf8'));
export const loadAreas = (path = areasPath) => readJson(readFileSync(path, 'utf8'));
const atRevision = (revision, path) => {
  try {
    return readJson(execFileSync('git', ['show', `${revision}:${path}`], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }));
  } catch {
    return null;
  }
};

/** The suite a CI result area belongs to: apple-iphone → apple, e2b-web-core → web, e2b-rust-test → rust. */
export function suiteOf(area) {
  if (/^apple-/.test(area)) return 'apple';
  if (/^e2b-(?:playwright|motion|web-core|frontend)$/.test(area)) return 'web';
  if (/^e2b-(?:rust|cli)/.test(area)) return 'rust';
  return null;
}

/** Apple ids are Class/test on every device; the kit and bridge smoke tests are never UI tests. */
const appleUi = (area) => /^apple-(?:iphone(?:-mini|-promax)?|ipad|macos|watch)$/.test(area);

export function isCore(core, suite, id) {
  const list = suite === 'apple' ? core.apple : suite === 'web' ? core.web : [];
  return list.some((entry) => id === entry.id || id.startsWith(`${entry.id} `) || id.startsWith(`${entry.id}.`)
    || (suite === 'web' && id.startsWith(entry.id)));
}

export function matcher(quarantine, core = loadCore()) {
  const keys = new Map(quarantine.tests.map((entry) => [`${entry.suite}\n${entry.id}`, entry]));
  return (failure) => {
    const suite = suiteOf(failure.area);
    if (!suite || (suite === 'apple' && !appleUi(failure.area))) return null;
    if (isCore(core, suite, failure.id)) return null;
    return keys.get(`${suite}\n${failure.id}`) ?? null;
  };
}

/** Split failures into quarantined (still reported) and blocking ones. */
export function partition(failures, quarantine, core) {
  const known = matcher(quarantine, core);
  const accepted = [];
  const blocked = [];
  for (const failure of failures) {
    const entry = known(failure);
    if (entry) accepted.push({ ...failure, quarantine: { class: entry.class, area: entry.area, deadline: entry.deadline } });
    else blocked.push(failure);
  }
  return { accepted, blocked };
}

export function validate(quarantine, core, areas, base = null) {
  const problems = [];
  const seen = new Set();
  const owners = new Map(areas.areas.map((area) => [area.name, area.owner ?? areas.default_owner]));
  for (const entry of quarantine.tests ?? []) {
    const key = `${entry.suite}\n${entry.id}`;
    if (!suites.has(entry.suite) || typeof entry.id !== 'string' || !entry.id) problems.push(`Bad entry: ${JSON.stringify(entry).slice(0, 160)}`);
    if (seen.has(key)) problems.push(`Listed twice: ${entry.id}`);
    seen.add(key);
    if (!classes.has(entry.class)) problems.push(`Unknown class "${entry.class}" for ${entry.id}`);
    if (!owners.has(entry.area) || !owners.get(entry.area)) problems.push(`No owner: area "${entry.area}" of ${entry.id} is not in ${areasPath}`);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(entry.deadline ?? '')) problems.push(`Missing deadline for ${entry.id}`);
    if (isCore(core, entry.suite, entry.id)) problems.push(`Core flow can never be quarantined: ${entry.id}`);
  }
  if (base) {
    const before = new Set((base.tests ?? []).map((entry) => `${entry.suite}\n${entry.id}`));
    for (const key of seen) if (!before.has(key)) problems.push(`The quarantine only shrinks; new entry: ${key.split('\n')[1]}`);
    const previous = new Map((base.tests ?? []).map((entry) => [`${entry.suite}\n${entry.id}`, entry]));
    for (const entry of quarantine.tests ?? []) {
      const old = previous.get(`${entry.suite}\n${entry.id}`);
      if (old && entry.deadline > old.deadline) problems.push(`Deadlines only move earlier: ${entry.id}`);
    }
  }
  return problems;
}

const escapeRegex = (text) => text.replace(/[.*+?^${}()|[\]\\/]/g, '\\$&');
/** Playwright matches "project file describe title"; the pattern names each quarantined title once. */
export function grepInvert(quarantine, kind = 'web') {
  const prefix = kind === 'real' ? 'frontend/tests/real/' : 'frontend/tests/';
  const titles = new Set();
  for (const entry of quarantine.tests) {
    if (entry.suite !== 'web' || !entry.id.startsWith(prefix) || !entry.id.includes(' › ')) continue;
    if (kind === 'web' && entry.id.startsWith('frontend/tests/real/')) continue;
    titles.add(entry.id.split(' › ').slice(1).join(' ').replace(/ \[[\w-]+\]$/, ''));
  }
  return [...titles].map(escapeRegex).join('|');
}

function main() {
  const [command, argument] = process.argv.slice(2);
  const quarantine = load();
  if (command === 'check') {
    const base = argument ? atRevision(argument, quarantinePath) : null;
    if (argument && !base) {
      // The first commit that introduces the list has no base to compare with.
      console.log(`quarantine: no list at ${argument}; checking the new list only`);
    }
    const problems = validate(quarantine, loadCore(), loadAreas(), base);
    for (const problem of problems) console.error(`quarantine: ${problem}`);
    if (problems.length) process.exit(1);
    console.log(`quarantine: ${quarantine.tests.length} entries${base ? ` (was ${base.tests.length})` : ''}`);
  } else if (command === 'skip') {
    const suite = argument === 'real' ? 'web' : argument;
    const prefix = argument === 'real' ? 'frontend/tests/real/' : argument === 'web' ? 'frontend/tests/' : '';
    for (const entry of quarantine.tests) {
      if (entry.suite === suite && entry.id.startsWith(prefix)) console.log(entry.id);
    }
  } else if (command === 'grep') {
    process.stdout.write(grepInvert(quarantine, argument));
  } else if (command === 'report') {
    const count = (key) => Object.entries(quarantine.tests.reduce((totals, entry) => {
      totals[entry[key]] = (totals[entry[key]] ?? 0) + 1;
      return totals;
    }, {})).sort((a, b) => b[1] - a[1]).map(([name, n]) => `${name} ${n}`).join(', ');
    console.log(`quarantine: ${quarantine.tests.length} entries\nby class: ${count('class')}\nby area: ${count('area')}\nby suite: ${count('suite')}`);
  } else {
    console.error('usage: quarantine.mjs check [BASE] | skip apple|web|real | grep web|real | report');
    process.exit(2);
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) main();
