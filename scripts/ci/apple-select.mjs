// Apple pre-merge test selection (owner, 23 Dec 2026): one mechanism for every Apple app.
// A change runs only: a compile check of the platforms it touches, the tests of its changed area,
// at most a handful of core smoke tests, and the tests it says it fixes (Fixes-Red). Everything else
// runs nightly. A test already red on dev does not count against a change that did not touch it.
// The selection is capped; what does not fit is listed as left to the nightly run.
// This file is repository-agnostic: the repository gives a small config (platform paths, areas,
// smoke tests, limit). It is meant to live next to the shared Mac queue; until then SocialHub
// keeps the only copy here, with its config in tests/apple-selection.json.
import { basename } from 'node:path';

const any = (patterns, file) => (patterns ?? []).some((pattern) => new RegExp(pattern).test(file));
const ignored = new Set(['tests', 'test', 'spec', 'view', 'views', 'model', 'screen', 'social', 'hub', 'swift', 'ui']);
const words = (value) => value.replace(/([a-z])([A-Z])/g, '$1 $2').toLowerCase().split(/[^a-z0-9]+/)
  .filter((word) => word.length > 2 && !ignored.has(word)).map((word) => word.replace(/s$/, ''));

/** Which platforms a change compiles (`build`) and which of them run UI tests (`test`). */
export function platformsFor(config, changed) {
  const everything = changed.some((file) => any(config.everything, file));
  const result = {};
  for (const [name, platform] of Object.entries(config.platforms)) {
    const build = everything || changed.some((file) => any(platform.compiles, file));
    const test = everything || changed.some((file) => any(platform.tests_for, file));
    if (build || test) result[name] = { build: true, test, everything };
  }
  return result;
}

/** Test classes and their test methods in one Swift test file. */
export function testsIn(code) {
  const classes = Array.from(code.matchAll(/^\s*(?:(?:final|private|public)\s+)*(?:class|struct)\s+(\w*Tests)\b/gm), (m) => ({ name: m[1], at: m.index }));
  const methods = Array.from(code.matchAll(/^[ \t]*(?:(?:override|private|public|@MainActor)\s+)*func\s+(test\w+)\s*\(/gm), (m) => ({ name: m[1], at: m.index }));
  return classes.map((cls, i) => ({
    name: cls.name,
    methods: methods.filter((m) => m.at > cls.at && m.at < (classes[i + 1]?.at ?? Infinity)).map((m) => m.name),
  }));
}

/**
 * Select the UI tests of one platform. Pure: the caller reads files and git.
 * input: { config, platform, changed, files, read(path), changedMethods(path) -> [names]|null,
 *          fixesRed: [ids], knownRed: Map(id -> owner) }
 * returns { tests, deferred, red } where red lists tests red on dev that were left out.
 */
export function selectTests({ config, platform, changed, files, read, changedMethods, fixesRed = [], knownRed = new Map() }) {
  const settings = config.platforms[platform];
  const testFiles = files.filter((file) => any(settings.test_files, file) && file.endsWith('.swift'));
  const catalogue = new Map();
  for (const file of testFiles) for (const cls of testsIn(read(file))) catalogue.set(cls.name, { file, methods: cls.methods });
  const exists = (id) => {
    const [cls, method] = id.split('/');
    return catalogue.has(cls) && (!method || catalogue.get(cls).methods.includes(method));
  };
  const expand = (id) => (id.includes('/') ? [id] : (catalogue.get(id)?.methods ?? []).map((m) => `${id}/${m}`));
  const ordered = [];
  const reason = new Map();
  const add = (ids, why) => {
    for (const id of ids) for (const test of expand(id)) if (exists(test) && !reason.has(test)) { ordered.push(test); reason.set(test, why); }
  };
  // 1. What the change says it fixes, 2. changed test methods, 3. the changed area, 4. tests named
  // after a changed source file, 5. the core smoke tests.
  add(fixesRed.filter((id) => exists(id)), 'fixes');
  for (const file of changed.filter((path) => testFiles.includes(path))) {
    const names = testsIn(read(file)).map((cls) => cls.name);
    const methods = changedMethods(file);
    add(methods?.length && names.length === 1 ? methods.map((m) => `${names[0]}/${m}`) : names, 'changed test');
  }
  const sources = changed.filter((file) => any(settings.sources, file));
  for (const area of config.areas ?? []) {
    if (sources.some((file) => any(area.sources, file))) add(area.tests?.[platform] ?? [], `area ${area.name}`);
  }
  const sourceWords = sources.map((file) => new Set(words(basename(file))));
  for (const [name, entry] of catalogue) {
    const features = words(basename(entry.file).replace(/(UI)?Tests\.swift$/, ''));
    if (features.length && sourceWords.some((set) => features.every((word) => set.has(word)))) add([name], 'related');
  }
  const smokeIds = new Set();
  if (sources.length || changed.some((file) => any(config.everything, file))) {
    add(config.smoke?.[platform] ?? [], 'smoke');
    for (const id of config.smoke?.[platform] ?? []) for (const test of expand(id)) if (exists(test)) smokeIds.add(test);
  }
  // Red on dev and not touched by this change: reported with its owner, not run, not counted.
  const touched = (test) => reason.get(test) === 'fixes' || reason.get(test) === 'changed test';
  const red = ordered.filter((test) => knownRed.has(`${platform}:${test}`) && !touched(test))
    .map((test) => ({ test, owner: knownRed.get(`${platform}:${test}`) }));
  const runnable = ordered.filter((test) => !red.some((entry) => entry.test === test));
  const limit = config.limit ?? 12;
  // The limit only cuts tests found by name. The change's own tests, the ones it fixes, its area's
  // listed tests and the smoke tests always run.
  const always = (test) => smokeIds.has(test) || reason.get(test) !== 'related';
  let room = Math.max(0, limit - runnable.filter(always).length);
  const tests = [];
  const deferred = [];
  for (const test of runnable) (always(test) || room-- > 0 ? tests : deferred).push(test);
  return {
    tests,
    deferred,
    red,
    reasons: Object.fromEntries(runnable.map((test) => [test, reason.get(test)])),
  };
}

/** Test ids a commit range says it fixes: "Fixes-Red: Class/testMethod" (several per line allowed). */
export function fixesRedFrom(messages) {
  return Array.from(messages.matchAll(/^Fixes-Red:(.*)$/gm), (m) => m[1])
    .flatMap((line) => Array.from(line.matchAll(/\b(\w+Tests(?:\/test\w+)?)\b/g), (m) => m[1]));
}

/**
 * Time budget: waiting, building and testing from the run's job steps. Over the budget it names the
 * step that took longest. jobs: GitHub jobs JSON; queueSeconds: time before GitHub had the run.
 */
export function budget(jobs, { queueSeconds = 0, budgetMinutes = 15, runCreated } = {}) {
  const seconds = (a, b) => (a && b ? Math.max(0, (Date.parse(b) - Date.parse(a)) / 1000) : 0);
  let waiting = 0; let building = 0; let testing = 0; let end = 0; let longest = { name: '', seconds: 0 };
  const created = Date.parse(runCreated ?? jobs[0]?.created_at ?? 0);
  for (const job of jobs.filter((entry) => entry.started_at && entry.conclusion !== 'skipped')) {
    waiting = Math.max(waiting, seconds(job.created_at, job.started_at));
    end = Math.max(end, Date.parse(job.completed_at ?? job.started_at));
    let jobBuilding = 0; let jobTesting = 0;
    for (const step of job.steps ?? []) {
      const s = seconds(step.started_at, step.completed_at);
      if (/test/i.test(step.name)) jobTesting += s;
      else if (/compile|dependencies|generate|prepare|restore|save/i.test(step.name)) jobBuilding += s;
      if (s > longest.seconds) longest = { name: `${job.name}: ${step.name}`, seconds: s };
    }
    building = Math.max(building, jobBuilding);
    testing = Math.max(testing, jobTesting);
  }
  const total = queueSeconds + (end && created ? (end - created) / 1000 : 0);
  const minutes = (value) => Math.round(value / 60);
  const over = total > budgetMinutes * 60;
  return {
    total: minutes(total), waiting: minutes(queueSeconds + waiting), building: minutes(building), testing: minutes(testing),
    over, longest: over ? `${longest.name} (${minutes(longest.seconds)} min)` : null,
    line: `Apple ${minutes(total)} of ${budgetMinutes} min (waiting ${minutes(queueSeconds + waiting)}, building ${minutes(building)}, testing ${minutes(testing)})`
      + (over ? `; over budget, longest: ${longest.name} (${minutes(longest.seconds)} min)` : ''),
  };
}
