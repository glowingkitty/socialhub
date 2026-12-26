// Which tests does a server release to production run? (Marco, 24 Dec 2026, receipt 50fe12acbfa0947b:
// "only the minimal tests that are needed before deploying some changes. And only do regular tests once
// a day overnight.") The areas changed since main, the migration tests if there is a migration, and a
// short core set: tests/release-selection.json. A result already green on this exact revision counts.
import { basename } from 'node:path';

const words = (value) => value.replace(/([a-z])([A-Z])/g, '$1 $2').toLowerCase().split(/[^a-z0-9]+/).filter((word) => word.length > 2);

/** `rust` and `web`: every test file name that exists in the release (no extension). `green`: web specs passed already. */
/** `always`: web specs this kind of release must run, whatever changed. One that does not exist stops the release. */
export function releaseTests({ config, changed, rust, web, green = [], always = [] }) {
  const missing = always.filter((name) => !web.includes(name));
  if (missing.length) throw new Error(`Required real-backend tests are missing in this release: ${missing.join(', ')}`);
  const picked = { rust: new Set(config.core.rust), web: new Set([...config.core.web, ...always]) };
  const uncovered = [];
  const add = (rule) => { rule.rust.forEach((name) => picked.rust.add(name)); rule.web.forEach((name) => picked.web.add(name)); };
  for (const file of changed) {
    if (/^crates\/socialhub-server\/migrations\//.test(file)) { add(config.migration); continue; }
    const rustTest = file.match(/^crates\/socialhub-server\/tests\/(\w+)\.rs$/);
    if (rustTest) { picked.rust.add(rustTest[1]); continue; }
    const webTest = file.match(/^frontend\/tests\/real\/([\w-]+)\.spec\.ts$/);
    if (webTest) { picked.web.add(webTest[1]); continue; }
    const rules = config.areas.filter(({ paths }) => paths.some((path) => new RegExp(path).test(file)));
    rules.forEach(add);
    if (!/^(crates\/[\w-]+\/src|frontend\/src)\//.test(file) || /\.(css|json|md)$|\.preview\.ts$|\.generated\.ts$/.test(file)) continue;
    let named = 0;
    if (file.startsWith('crates/')) {
      const module = file.match(/\/src\/([\w-]+)/)[1]; // billing/apple.rs is billing
      for (const name of rust) if (name === module || name.startsWith(`${module}_`)) { picked.rust.add(name); named++; }
    } else {
      const source = new Set(words(basename(file)));
      for (const name of web) if (words(name).every((word) => source.has(word))) { picked.web.add(name); named++; }
    }
    if (!rules.length && !named) uncovered.push(file);
  }
  const existing = (names, all) => [...names].filter((name) => all.includes(name)).sort();
  return {
    rust: existing(picked.rust, rust),
    web: existing(picked.web, web).filter((name) => !green.includes(name)),
    reused: existing(picked.web, web).filter((name) => green.includes(name)),
    uncovered,
  };
}

/** Splits by measured seconds, the longest first, so the sandboxes finish at about the same time. */
export function split(names, seconds, count) {
  const time = (name) => seconds[name] ?? 40;
  const parts = Array.from({ length: Math.min(count, names.length) }, () => ({ total: 0, names: [] }));
  for (const name of [...names].sort((a, b) => time(b) - time(a) || a.localeCompare(b))) {
    const least = parts.reduce((low, part) => (part.total < low.total ? part : low));
    least.names.push(name);
    least.total += time(name);
  }
  return parts.map((part) => part.names);
}

/** A real-backend spec that the live version does not have runs on the release only, and nobody has measured it yet: it is
 * split test by test over up to four machines, by the tests written in it. (26 Dec 2026: 20 new tests on one machine ran
 * into the 20-minute limit, and the live version was asked three times for a file it does not have.)
 * -> [[label, Playwright arguments]] */
export function newSpecParts(name, source) {
  const written = (source.match(/^\s*test(\.only|\.fixme|\.skip)?\(/gm) ?? []).length;
  const count = Math.min(4, Math.max(1, Math.ceil(written / 2)));
  return Array.from({ length: count }, (_, n) => [`new web-core ${name} ${n + 1}/${count}`,
    [`tests/real/${name}.spec.ts`, ...(count > 1 ? ['--fully-parallel', `--shard=${n + 1}/${count}`] : [])]]);
}

/** Tier 1's real-backend specs (paths) in groups of about equal time: one per eight specs, at most as many
 * machines as a web release uses. Together they are exactly the given specs. */
export function realShards(specs, config) {
  const byName = new Map(specs.map((spec) => [basename(spec, '.spec.ts'), spec]));
  if (byName.size !== specs.length) throw new Error('Two real-backend specs share a file name');
  const count = Math.min(config.web_release.sandboxes, Math.ceil(specs.length / 8));
  return split([...byName.keys()], config.seconds.web, count).map((names) => names.map((name) => byName.get(name)));
}

/** realShards, but a file that takes more than ten minutes goes over several machines, each with a share of its tests:
 * the arguments for each machine. Every test of every given file runs exactly once. */
export function realGroups(specs, config) {
  const seconds = (spec) => config.seconds.web[basename(spec, '.spec.ts')] ?? 0;
  const long = specs.filter((spec) => seconds(spec) > 600);
  return [...realShards(specs.filter((spec) => !long.includes(spec)), config), ...long.flatMap((spec) => {
    const count = Math.ceil(seconds(spec) / 420);
    return Array.from({ length: count }, (_, n) => [spec, '--fully-parallel', `--shard=${n + 1}/${count}`]);
  })];
}
