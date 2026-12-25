// Whether a change needs an Apple run before dev (owner, 23 Dec 2026). Server, infra, docs, web and
// CI-script changes skip it; server, web and E2B tests stay fully required. Safe default: a path this
// cannot classify, or Rust code the apps build (the app crates, their path dependencies, or a
// Cargo.lock package they use), keeps the Apple run.
//
//   appleRelevant({ changed, crateToml(name) -> text|null, lock: { before, after } }) -> { needed, reason }

// Paths that never reach an app build.
// Tier 1 runs apple.yml only: apple-daily.yml is the nightly's and the comparison's, so a Tier 1 Mac run
// would prove nothing about it.
const outside = [
  /^docs\//, /^infra\//, /^frontend\//, /^web\//, /^scripts\/(?!apple)/, /^\.agents\//, /^\.claude\//, /^\.githooks\//,
  /^compose[\w.-]*\.ya?ml$/, /^(LICENSE|THIRD_PARTY_NOTICES|README|SECURITY|HANDOVER|AGENTS|AGENTS\.override|CLAUDE)(\.md)?$/,
  /^\.github\/workflows\/(?!apple\.)[\w-]+\.ya?ml$/, /^\.gitignore$/, /^\.disk-policy\.json$/,
  // privacy/: proposals and allowlists the server and web read; apple/*.md: docs beside the project
  // (bundled legal texts live under apple/SocialHub/Resources and still count).
  /^privacy\//, /^apple\/[^/]+\.md$/,
  // Only server releases read this list (scripts/ci/release-red.mjs).
  /^tests\/release-(excused|exceptions|selection)\.json$/,
];
// Files outside the app crates that the shared core compiles in (include_str!); the core's cache keys in
// apple.yml and apple-daily.yml name them too.
export const compiledIn = ['frontend/src/lib/story-prompts.json'];
// The crates the Apple apps link: everything they depend on is found from these.
export const appRoots = ['socialhub-apple-core', 'socialhub-apple-spike-bridge', 'socialhub-signal-import-bridge'];

/** Path dependencies ([dependencies] and [build-dependencies]) of one crate's Cargo.toml. */
export function pathDependencies(toml) {
  const names = [];
  let section = '';
  for (const line of toml.split('\n')) {
    const header = line.match(/^\s*\[([^\]]+)\]/);
    if (header) { section = header[1].trim(); continue; }
    if (!/^(dependencies|build-dependencies|target\..*\.dependencies)$/.test(section)) continue;
    const match = line.match(/path\s*=\s*"\.\.\/([\w-]+)"/);
    if (match) names.push(match[1]);
  }
  return names;
}

/** The app crates and every crate they reach through path dependencies. */
export function appCrates(crateToml) {
  const seen = new Set();
  const queue = [...appRoots];
  while (queue.length) {
    const name = queue.shift();
    if (seen.has(name)) continue;
    const toml = crateToml(name);
    if (toml === null) continue;
    seen.add(name);
    queue.push(...pathDependencies(toml));
  }
  return seen;
}

/** Packages of a Cargo.lock: name -> { version, source, dependencies }. */
export function lockPackages(text) {
  const packages = new Map();
  for (const block of text.split(/\n(?=\[\[package\]\])/)) {
    const name = block.match(/^name = "([^"]+)"/m)?.[1];
    if (!name) continue;
    const deps = (block.match(/^dependencies = \[([\s\S]*?)\]/m)?.[1] ?? '').match(/"([^"]+)"/g) ?? [];
    const key = packages.has(name) ? `${name} ${block.match(/^version = "([^"]+)"/m)?.[1]}` : name;
    packages.set(key, { block, deps: deps.map((dep) => dep.slice(1, -1).split(' ')[0]) });
  }
  return packages;
}

/** Lock packages the app crates use, transitively. */
function lockClosure(packages, roots) {
  const byName = new Map();
  for (const [key, entry] of packages) {
    const name = key.split(' ')[0];
    byName.set(name, [...(byName.get(name) ?? []), entry]);
  }
  const seen = new Set();
  const queue = [...roots];
  while (queue.length) {
    const name = queue.shift();
    if (seen.has(name)) continue;
    seen.add(name);
    for (const entry of byName.get(name) ?? []) queue.push(...entry.deps);
  }
  return seen;
}

// Generated string catalogs follow every web text change (frontend/scripts/i18n.mjs). New keys
// only add entries the app does not use yet, so they need no Apple run before landing (owner,
// 23 Dec 2026: payments must not wait for a Mac); the nightly full run still builds them.
const stringCatalogs = [
  'apple/SocialHub/Resources/Localization/Localizable.xcstrings',
  'apple/SocialHubKit/Sources/SocialHubKit/L10n/Strings.generated.swift',
];

/** True when a unified diff only adds lines (a removed line may only come back, e.g. with a comma). */
export function onlyAdds(diff) {
  const norm = (line) => line.slice(1).trim().replace(/,$/, '');
  const rows = diff.split('\n');
  const added = new Set(rows.filter((l) => l.startsWith('+') && !l.startsWith('+++')).map(norm));
  return rows.filter((l) => l.startsWith('-') && !l.startsWith('---')).every((l) => added.has(norm(l)));
}

export function appleRelevant({ changed, crateToml, lock, patch }) {
  const apps = appCrates(crateToml);
  for (const file of changed.filter(Boolean)) {
    if (compiledIn.includes(file)) return { needed: true, reason: `${file} is compiled into the shared core` };
    if (outside.some((pattern) => pattern.test(file))) continue;
    if (patch && stringCatalogs.includes(file) && onlyAdds(patch(file))) continue;
    const crate = file.match(/^crates\/([\w-]+)\//)?.[1];
    if (crate) {
      if (apps.has(crate)) return { needed: true, reason: `${file} is built into the apps` };
      continue;
    }
    if (file === 'Cargo.lock' && lock) {
      const before = lockPackages(lock.before);
      const after = lockPackages(lock.after);
      const used = new Set([...lockClosure(before, apps), ...lockClosure(after, apps)]);
      const differing = [...new Set([...before.keys(), ...after.keys()])]
        .filter((key) => before.get(key)?.block !== after.get(key)?.block).map((key) => key.split(' ')[0]);
      const hit = differing.find((name) => used.has(name));
      if (hit) return { needed: true, reason: `Cargo.lock changes ${hit}, which the apps use` };
      continue;
    }
    return { needed: true, reason: `${file} may reach an app build` };
  }
  return { needed: false, reason: 'nothing that reaches an app build changed' };
}
