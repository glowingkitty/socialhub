// Before/after numbers for the shipping pipeline, from the host's own receipts:
//   node scripts/ci/metrics.mjs [--since ISO] [--until ISO] [--json]
// Tier 1: wall time (queueing included) and pass rate of chat submissions (.local/ci/candidates).
// Full run: wall time and result of the six-hourly batches (.local/ci/runs).
// Merge to TestFlight: from a candidate's integration on dev to the first uploaded build that
// contains it (.local/testflight build logs); not yet shipped candidates count with their age.
import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { state, mainCheckout } from './github.mjs';

const option = (name) => { const i = process.argv.indexOf(name); return i > 0 ? process.argv[i + 1] : undefined; };
const since = Date.parse(option('--since') ?? '1970-01-01T00:00:00Z');
const until = Date.parse(option('--until') ?? '2100-01-01T00:00:00Z');
const inWindow = (time) => time >= since && time < until;
const read = (file) => JSON.parse(readFileSync(file, 'utf8'));
const contains = (commit, tip) => {
  try { execFileSync('git', ['-C', mainCheckout, 'merge-base', '--is-ancestor', commit, tip], { stdio: 'ignore' }); return true; } catch { return false; }
};
const quantile = (values, q) => {
  if (!values.length) return null;
  const sorted = [...values].sort((a, b) => a - b);
  return sorted[Math.min(sorted.length - 1, Math.floor(q * sorted.length))];
};
const minutes = (seconds) => (seconds == null ? '–' : `${Math.round(seconds / 60)} min`);
const hours = (seconds) => (seconds == null ? '–' : `${(seconds / 3600).toFixed(1)} h`);

// Tier 1
const dir = join(state, 'candidates');
const candidates = existsSync(dir) ? readdirSync(dir).filter((name) => /^[0-9a-f]{40}\.json$/.test(name)).map((name) => read(join(dir, name))) : [];
const window = candidates.filter((record) => inWindow(record.started));
const finished = window.filter((record) => ['success', 'failure', 'error'].includes(record.state));
const green = finished.filter((record) => record.state === 'success');
const tier1 = {
  submissions: window.length, finished: finished.length, green: green.length,
  pass_rate: finished.length ? green.length / finished.length : null,
  green_median_s: quantile(green.map((r) => r.seconds).filter(Number.isFinite), 0.5),
  green_p90_s: quantile(green.map((r) => r.seconds).filter(Number.isFinite), 0.9),
  red_median_s: quantile(finished.filter((r) => r.state !== 'success').map((r) => r.seconds).filter(Number.isFinite), 0.5),
  integrated: window.filter((r) => r.integrated).length,
  chats: new Set(window.map((r) => r.chat)).size,
};

// Full runs
const runsDir = join(state, 'runs');
const batches = (existsSync(runsDir) ? readdirSync(runsDir) : []).map((name) => join(runsDir, name, 'result.json'))
  .filter(existsSync).map(read).filter((run) => run.purpose === 'batch' && inWindow(Date.parse(run.started)));
const full = {
  runs: batches.length,
  finished: batches.filter((run) => run.finalization === 'final').length,
  passed: batches.filter((run) => run.status === 'passed').length,
  median_s: quantile(batches.filter((run) => run.finalization === 'final').map((run) => run.seconds).filter(Number.isFinite), 0.5),
  apple_median_s: quantile(batches.map((run) => run.apple?.seconds).filter(Number.isFinite), 0.5),
  blocking_last: batches.at(-1)?.blocking ?? null,
};

// Merge to TestFlight
const tfDir = join(mainCheckout, '.local/testflight');
const builds = (existsSync(tfDir) ? readdirSync(tfDir) : []).filter((name) => /^build-[0-9a-f]{12}-\d{12}\.log$/.test(name))
  .map((name) => ({ name, file: join(tfDir, name) }))
  .filter(({ file }) => /\[apple-release\] (?:done|uploaded):/.test(readFileSync(file, 'utf8')))
  .map(({ name, file }) => ({ sha: name.slice(6, 18), uploaded: statSync(file).mtimeMs }))
  .sort((a, b) => a.uploaded - b.uploaded);
const now = Date.now();
const latencies = [];
const open = [];
for (const record of window.filter((r) => r.integrated && r.testflight)) {
  const integrated = record.started + (record.seconds ?? 0) * 1000;
  const build = builds.find((entry) => entry.uploaded >= integrated && contains(record.revision, entry.sha));
  if (build) latencies.push((build.uploaded - integrated) / 1000);
  else open.push((now - integrated) / 1000);
}
const testflight = {
  shipped: latencies.length, waiting: open.length,
  median_s: quantile(latencies, 0.5), p90_s: quantile(latencies, 0.9), oldest_waiting_s: open.length ? Math.max(...open) : null,
  builds_in_window: builds.filter((entry) => inWindow(entry.uploaded)).length,
};

const report = { since: new Date(since).toISOString(), until: new Date(Math.min(until, now)).toISOString(), tier1, full, testflight };
if (process.argv.includes('--json')) console.log(JSON.stringify(report, null, 2));
else {
  console.log(`Window ${report.since} .. ${report.until}`);
  console.log(`Tier 1: ${tier1.submissions} submissions from ${tier1.chats} chats; pass rate ${tier1.pass_rate == null ? '–' : `${Math.round(tier1.pass_rate * 100)} %`} (${tier1.green}/${tier1.finished}); green median ${minutes(tier1.green_median_s)}, p90 ${minutes(tier1.green_p90_s)}; red median ${minutes(tier1.red_median_s)}; ${tier1.integrated} integrated`);
  console.log(`Full run: ${full.runs} started, ${full.finished} finished, ${full.passed} passed; median ${minutes(full.median_s)} (Apple ${minutes(full.apple_median_s)}); blocking failures in the last run: ${full.blocking_last ?? '–'}`);
  console.log(`Merge to TestFlight: ${testflight.shipped} shipped, median ${hours(testflight.median_s)}, p90 ${hours(testflight.p90_s)}; ${testflight.waiting} still waiting (oldest ${hours(testflight.oldest_waiting_s)}); ${testflight.builds_in_window} builds`);
}
