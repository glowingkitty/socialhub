// What a batch of finished pieces runs before it lands on dev (Marco, 2 Jan 2027, receipt e63654349a8a544a).
// The lists and the rule in words: tests/batch-selection.json. Pure helpers; submit.mjs runs them with --batch.

/** `changed`: paths between dev and the batch. `files`: every path of the batch. -> { web, real, rust } */
export function batchTests({ config, changed, files }) {
  const exists = new Set(files);
  const real = config.privacy.real.map((name) => `frontend/tests/real/${name}.spec.ts`);
  const rust = config.privacy.rust.map((name) => `crates/socialhub-server/tests/${name}.rs`);
  const missing = [...real, ...rust].filter((path) => !exists.has(path));
  if (missing.length) throw new Error(`Privacy-sensitive tests are missing in this batch: ${missing.join(', ')}`);
  const own = (pattern) => changed.filter((path) => exists.has(path) && pattern.test(path));
  const strip = (paths) => [...new Set(paths)].sort().map((path) => path.replace(/^frontend\//, ''));
  return {
    web: strip(own(/^frontend\/tests\/(components|flows)\/.*\.spec\.ts$/)),
    real: strip([...own(/^frontend\/tests\/real\/.*\.spec\.ts$/), ...real]),
    rust: [...new Set([...own(/^crates\/socialhub-server\/tests\/\w+\.rs$/), ...rust])].sort().map((path) => path.match(/(\w+)\.rs$/)[1]),
  };
}

const covers = (list, id) => list.some((name) => id === name || id.startsWith(`${name}/`));

/** One Apple platform (apple-select --report): the pieces' own tests, the start of the app, and the privacy tests.
 * `all`: every test of the platform as Class/test. */
export function batchApple({ config, platform, report, all }) {
  const own = report.tests.filter((test) => ['changed test', 'fixes', 'smoke'].includes(report.reasons?.[test]));
  const tests = [...new Set([...own, ...all.filter((test) => covers(config.privacy[platform] ?? [], test))])];
  return { tests, deferred: [...report.tests, ...report.deferred].filter((test) => !tests.includes(test)) };
}

/** Red tests that block although dev has them red too: the privacy-sensitive ones. `ids`: web ("real/x.spec.ts:1:2@phone") or Apple. */
export function sensitiveRed(ids, config) {
  const apple = [...config.privacy.ios, ...config.privacy.mac, ...config.privacy.watch];
  return ids.filter((id) => covers(apple, id) || config.privacy.real.some((name) => new RegExp(`(^|/)real/${name}\\.spec\\.ts\\b`).test(id)));
}
