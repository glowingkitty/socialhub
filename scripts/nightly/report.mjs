#!/usr/bin/env node
// Nightly test report: parses the E2B suite logs of one scripts/nightly-tests.sh run, updates the
// history (state.json), writes the status file every chat reads at start, and prints a JSON
// result ({summary, notify, push}) for the Discord push. Plain Node, no dependencies.
//
//   node scripts/nightly/report.mjs --run DIR --sha SHA --repo DIR --state FILE --status FILE [--elapsed S]
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync, renameSync } from 'node:fs';
import { basename, dirname, join } from 'node:path';

const args = Object.fromEntries(
  process.argv.slice(2).reduce((pairs, value, index, all) => (index % 2 === 0 ? [...pairs, [value.replace(/^--/, ''), all[index + 1]]] : pairs), []),
);
for (const key of ['run', 'sha', 'repo', 'state', 'status']) if (!args[key]) throw new Error(`missing --${key}`);
const { run, sha, repo } = args;
const short = (s) => (s ? s.slice(0, 8) : '');
const PUSH_MAX = 110;
const SUITE_ORDER = ['frontend', 'playwright', 'motion', 'web-core', 'rust-test', 'cli', 'rust-lint', 'shell-lint'];

const git = (...a) => {
  try { return execFileSync('git', ['-C', repo, ...a], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim(); } catch { return ''; }
};
const clean = (text) => text.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, '').replace(/\r/g, '');
const oneLine = (text, max = 220) => {
  const t = text.replace(/\s+/g, ' ').trim();
  return t.length > max ? `${t.slice(0, max - 1)}…` : t;
};
const suiteOf = (job) => job.replace(/-\d+$/, '');

// ---------------------------------------------------------------- parsers
function parsePlaywright(lines, job) {
  const testDir = job === 'web-core' ? 'frontend/tests/real' : 'frontend/tests';
  const counts = { passed: 0, failed: 0, flaky: 0, skipped: 0 };
  const failing = new Map();
  const flaky = new Map();
  const errors = new Map();
  let incomplete = 0;
  const entry = (project, rest) => {
    const parts = rest.replace(/\s*─+\s*$/, '').trim().split(' › ');
    const file = parts.shift().replace(/:\d+:\d+$/, '');
    const title = parts.join(' › ').replace(/\s+\(\d+(\.\d+)?m?s\)$/, '');
    const path = [`${testDir}/${file}`, `frontend/${file}`, file].find((p) => existsSync(join(repo, p))) ?? `${testDir}/${file}`;
    return { id: `${path} › ${title} [${project}]`, file: path, key: `${project}|${file}|${title}` };
  };
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const count = line.match(/^\s{2}(\d+) (passed|failed|flaky|skipped|did not run|interrupted)\b/);
    if (count) {
      const kind = count[2] === 'did not run' || count[2] === 'interrupted' ? 'skipped' : count[2];
      if (kind !== count[2]) incomplete += Number(count[1]);
      counts[kind] += Number(count[1]);
      if (kind === 'failed' || kind === 'flaky') {
        for (let j = i + 1; j < lines.length; j++) {
          const item = lines[j].match(/^\s{4,}\[([^\]]+)\] › (.+)$/);
          if (!item) break;
          const e = entry(item[1], item[2]);
          (kind === 'failed' ? failing : flaky).set(e.key, e);
        }
      }
      continue;
    }
    const block = line.match(/^\s{2}\d+\) \[([^\]]+)\] › (.+)$/);
    if (block) {
      const e = entry(block[1], block[2]);
      if (errors.has(e.key)) continue;
      for (let j = i + 1; j < Math.min(lines.length, i + 40); j++) {
        const t = lines[j].trim();
        if (!t || /^(Retry #\d+|─+|attachment #\d+)/.test(t) || /^─/.test(t)) continue;
        errors.set(e.key, oneLine(t));
        break;
      }
    }
  }
  const tests = [...failing.values()].map((e) => ({ id: e.id, file: e.file, error: errors.get(e.key) ?? '' }));
  const flakies = [...flaky.values()].map((e) => ({ id: e.id, file: e.file, error: errors.get(e.key) ?? '' }));
  return { counts, tests, flakies, incomplete, seen: Object.values(counts).some((n) => n > 0) };
}

const crateDirs = () => {
  const out = new Map();
  for (const toml of git('ls-files', '*Cargo.toml').split('\n').filter(Boolean)) {
    const name = (readFileSafe(join(repo, toml)).match(/^\s*name\s*=\s*"([^"]+)"/m) || [])[1];
    if (name) out.set(name.replace(/-/g, '_'), dirname(toml));
  }
  return out;
};
const readFileSafe = (p) => { try { return readFileSync(p, 'utf8'); } catch { return ''; } };

function parseCargo(lines) {
  const counts = { passed: 0, failed: 0, flaky: 0, skipped: 0 };
  const crates = crateDirs();
  const tests = [];
  let binary = { label: '', file: null };
  const errorFor = new Map();
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    let m = line.match(/^\s+Running (?:unittests )?(\S+) \(([^)]+)\)/);
    if (m) {
      const dep = basename(m[2]).replace(/-[0-9a-f]{8,}$/, '');
      let dir = crates.get(dep) ?? null;
      if (!dir && m[1].startsWith('tests/')) dir = [...crates.values()].find((d) => existsSync(join(repo, d, m[1]))) ?? null;
      binary = { label: `${dir ? basename(dir) : dep} ${m[1]}`, file: dir ? (existsSync(join(repo, dir, m[1])) ? `${dir}/${m[1]}` : dir) : null };
      continue;
    }
    m = line.match(/^\s+Doc-tests (\S+)/);
    if (m) { const dir = crates.get(m[1]) ?? null; binary = { label: `${m[1].replace(/_/g, '-')} doc-tests`, file: dir }; continue; }
    m = line.match(/^test result: (?:ok|FAILED)\. (\d+) passed; (\d+) failed; (\d+) ignored/);
    if (m) { counts.passed += +m[1]; counts.failed += +m[2]; counts.skipped += +m[3]; continue; }
    m = line.match(/^test (.+?) \.\.\. FAILED$/);
    if (m) { tests.push({ id: `${binary.label} :: ${m[1]}`, file: binary.file, name: m[1] }); continue; }
    m = line.match(/^thread '([^']+)'(?: \(\d+\))? panicked at .+?:\d+:\d+:?(.*)$/);
    if (m && !errorFor.has(m[1])) {
      const next = (lines[i + 1] ?? '').trim();
      const message = m[2].trim() || (next && !/^(thread '|note: |test |----)/.test(next) ? next : '');
      if (message) errorFor.set(m[1], oneLine(message));
      continue;
    }
    m = line.match(/^---- (.+?) stdout ----$/);
    if (m) {
      for (let j = i + 1; j < Math.min(lines.length, i + 80); j++) {
        if (/^---- .+ stdout ----$/.test(lines[j]) || /^failures:$/.test(lines[j])) break;
        if (/panicked at/.test(lines[j])) {
          const next = (lines[j + 1] ?? '').trim();
          const inline = lines[j].split(/panicked at [^:]+:\d+:\d+:?/)[1]?.trim();
          errorFor.set(m[1], oneLine(inline || next || lines[j].trim()));
          break;
        }
      }
    }
  }
  for (const t of tests) t.error = errorFor.get(t.name) ?? '';
  return { counts, tests: tests.map(({ name, ...t }) => t), flakies: [], seen: counts.passed + counts.failed > 0 };
}

const ERROR_RE = /^(error(\[E\d+\])?:|.*\berror TS\d+|.*\bError:|Diff in |FAIL\b|.*: line \d+: |.*command not found|.*No such file)/;
function stepFailure(lines, job) {
  let step = 'setup', from = 0;
  lines.forEach((l, i) => { const m = l.match(/^=== (.+) ===$/); if (m) { step = m[1]; from = i; } });
  const tail = lines.slice(from + 1).filter((l) => l.trim() && !/^E2B \S+ (passed|failed)/.test(l));
  const error = tail.find((l) => ERROR_RE.test(l.trim())) ?? tail.at(-1) ?? '';
  return { id: `${job}: step "${step}"`, file: null, error: oneLine(error) };
}

function parseJob(name) {
  const read = (ext) => readFileSafe(join(run, `${name}.${ext}`)).trim();
  const exitMarker = read('rc');
  const kind = /^\d+$/.test(exitMarker) ? read('kind') || 'infra' : 'infra';
  const rc = Number(exitMarker || 1);
  const lines = clean(readFileSafe(join(run, `${name}.log`))).split('\n');
  const job = { name, suite: suiteOf(name), kind, rc, attempts: Number(read('attempts') || 1) };
  if (kind === 'infra') {
    const reason = lines.find((l) => /timed out|RemoteUnavailable|SandboxException|capacity|Traceback|e2b: |^curl: \(\d+\)|Could not resolve|Failed to fetch|ECONNRESET|ETIMEDOUT|could not download/.test(l)) ?? `exit ${rc}`;
    return { ...job, counts: null, tests: [], flakies: [], infraReason: oneLine(rc === 124 ? 'E2B run timed out' : reason, 160) };
  }
  const usesCargo = ['rust-test', 'cli'].includes(job.suite);
  const parsed = usesCargo ? parseCargo(lines) : parsePlaywright(lines, name);
  const tests = parsed.tests.map((t) => ({ ...t, job: name, suite: job.suite }));
  if (rc !== 0 && tests.length === 0) tests.push({ ...stepFailure(lines, name), job: name, suite: job.suite });
  return { ...job, counts: parsed.seen ? parsed.counts : null, tests, flakies: parsed.flakies, incomplete: parsed.incomplete ?? 0 };
}

// ---------------------------------------------------------------- history
const jobNames = readdirSync(run).filter((f) => f.endsWith('.kind')).map((f) => f.replace(/\.kind$/, '')).sort();
const jobs = jobNames.map(parseJob);
const now = new Date();
const berlinDate = (d) => new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Berlin' }).format(d);
const today = berlinDate(now);
const prev = existsSync(args.state) ? JSON.parse(readFileSync(args.state, 'utf8')) : null;
const baseline = !prev;
const prevFailing = prev?.failing ?? {};
const ranOk = new Set(jobs.filter((j) => j.kind === 'test').map((j) => j.name));
const infraJobs = jobs.filter((j) => j.kind === 'infra');

const range = prev?.lastSha && prev.lastSha !== sha ? `${prev.lastSha}..${sha}` : null;
const commitsInRange = range ? git('rev-list', '--count', range) : '0';
const AREA = { frontend: ['frontend'], playwright: ['frontend'], motion: ['frontend'], 'web-core': ['frontend', 'crates', 'web'], 'rust-test': ['crates'], cli: ['crates'], 'rust-lint': ['crates', 'web'], 'shell-lint': ['scripts', 'apple/scripts', 'infra'] };
function suspects(file, suite) {
  if (!range) return [];
  const fmt = '%h%x1f%s%x1f%(trailers:key=Claude-Session,valueonly,separator=%x2C)%(trailers:key=Codex-Session,valueonly,separator=%x2C)';
  const log = (...paths) => git('log', '--no-merges', `--format=${fmt}`, '-n', '3', range, ...(paths.length ? ['--', ...paths] : []));
  let out = file ? log(file) : '';
  let touched = out ? 'touched the test' : '';
  if (!out && AREA[suite]) { out = log(...AREA[suite]); touched = out ? `touched ${AREA[suite].join('/')}` : ''; }
  if (!out) out = log();
  return out.split('\n').filter(Boolean).map((l) => {
    const [hash, subject, session] = l.split('\x1f');
    return { hash, subject: oneLine(subject, 90), session: session || '', touched };
  });
}

const failing = {};
const newly = [];
for (const job of jobs) {
  if (job.kind !== 'test') continue;
  for (const t of job.tests) {
    const key = `${t.suite}|${t.id}`;
    const before = prevFailing[key];
    if (before) failing[key] = { ...before, id: t.id, job: t.job, suite: t.suite, error: t.error || before.error, file: t.file };
    else {
      failing[key] = { id: t.id, job: t.job, suite: t.suite, file: t.file, error: t.error, since: baseline ? null : today, sinceSha: baseline ? null : sha, firstSeen: today };
      if (!baseline) newly.push({ ...failing[key], suspects: suspects(t.file, t.suite) });
    }
  }
}
for (const [id, entry] of Object.entries(prevFailing)) {
  if (!ranOk.has(entry.job) && !failing[id]) failing[id] = { ...entry, unknownTonight: true };
}
const fixed = Object.entries(prevFailing).filter(([id, e]) => ranOk.has(e.job) && !failing[id]).map(([, e]) => e);

const suiteRows = SUITE_ORDER.map((suite) => {
  const js = jobs.filter((j) => j.suite === suite);
  if (!js.length) return null;
  const c = { passed: 0, failed: 0, flaky: 0, skipped: 0 };
  let counted = false;
  for (const j of js) if (j.counts) { counted = true; for (const k in c) c[k] += j.counts[k]; }
  const infra = js.filter((j) => j.kind === 'infra');
  const failedTests = Object.values(failing).filter((f) => f.suite === suite && !f.unknownTonight).length;
  const result = infra.length === js.length ? 'infra failure' : js.some((j) => j.rc !== 0) || failedTests ? 'failed' : infra.length ? 'passed (part infra)' : 'passed';
  return { suite, result, counted, ...c, failedTests, infra: infra.map((j) => `${j.name}: ${j.infraReason}`) };
}).filter(Boolean);

const history = [...(prev?.history ?? []), {
  date: today, at: now.toISOString(), sha, failing: Object.keys(failing).length, newly: newly.length, fixed: fixed.length,
  infra: infraJobs.map((j) => j.name), suites: Object.fromEntries(suiteRows.map((r) => [r.suite, { result: r.result, passed: r.passed, failed: r.failed, flaky: r.flaky, skipped: r.skipped }])),
}].slice(-60);
const state = { lastSha: ranOk.size ? sha : prev?.lastSha ?? null, lastRun: now.toISOString(), failing, history };
mkdirSync(dirname(args.state), { recursive: true });
writeFileSync(`${args.state}.tmp`, JSON.stringify(state, null, 2));
renameSync(`${args.state}.tmp`, args.state);

// ---------------------------------------------------------------- status file
const md = (s) => String(s ?? '').replace(/\|/g, '\\|').replace(/`/g, "'");
const minutes = Math.round(Number(args.elapsed || 0) / 60);
const failingList = Object.entries(failing).sort(([a, x], [b, y]) => SUITE_ORDER.indexOf(x.suite) - SUITE_ORDER.indexOf(y.suite) || a.localeCompare(b));

const cleanupReport = readdirSync(join(repo, 'docs/reports')).filter((f) => /^test-cleanup-.*\.md$/.test(f)).sort().at(-1);
const allFlaky = jobs.flatMap((j) => j.flakies.map((f) => ({ ...f, job: j.name })));
const sinceText = (f) => (f.since ? `since ${f.since} (${short(f.sinceSha)})` : `since before ${f.firstSeen} (first nightly)`);
const suspectText = (s) => s.map((c) => `${c.hash} ${md(c.subject)}${c.session ? ` (${c.session})` : ''}`).join('; ');

const out = [];
out.push('# SocialHub test status (nightly E2B run)', '');
out.push('> **Information only, not a task.** These tests are currently broken on `main`. Do not start fixing them');
out.push('> unless your task asks for it. If your own work touches one of these areas, say so in your done push.', '');
out.push(`Last run: ${now.toISOString().slice(0, 16).replace('T', ' ')} UTC · main \`${short(sha)}\` · ${minutes} min · next run 03:00 Europe/Berlin`);
out.push(`Runner: \`scripts/nightly-tests.sh\` · logs: \`.local/nightly/latest/<suite>.log\` on the dev server${cleanupReport ? ` · known failures: [docs/reports/${cleanupReport}](../docs/reports/${cleanupReport})` : ''}`, '');
out.push('| Suite | Result | Passed | Failed | Flaky | Skipped |', '|---|---|---:|---:|---:|---:|');
for (const r of suiteRows) {
  const n = (v) => (r.counted ? v : '–');
  out.push(`| ${r.suite} | ${r.result} | ${n(r.passed)} | ${r.counted ? r.failed : r.failedTests || '–'} | ${n(r.flaky)} | ${n(r.skipped)} |`);
}
out.push('', `## Failing tests (${failingList.length})`, '');
if (!failingList.length) out.push('None.');
for (const [, f] of failingList) {
  const { id } = f;
  out.push(`- **${f.suite}** \`${md(id)}\` · ${sinceText(f)}${f.unknownTonight ? ' · not run tonight (infrastructure)' : ''}`);
  if (f.error) out.push(`  - \`${md(f.error)}\``);
}
if (allFlaky.length) {
  out.push('', `## Passed only on retry (${allFlaky.length})`, '');
  for (const f of allFlaky) out.push(`- **${suiteOf(f.job)}** \`${md(f.id)}\`${f.error ? ` · \`${md(f.error)}\`` : ''}`);
}
if (infraJobs.length) {
  out.push('', '## Infrastructure failures (not test failures)', '');
  for (const j of infraJobs) out.push(`- **${j.name}**: ${md(j.infraReason)} (after ${j.attempts} attempts); earlier failures of this suite are kept as they were.`);
}
out.push('', '## Changes since the previous run', '');
if (baseline) out.push('First nightly run: this is the baseline.');
else {
  out.push(`Commits since the previous run: ${commitsInRange}.`);
  if (!newly.length && !fixed.length) out.push('No changes.');
  for (const n of newly) {
    const likely = n.suspects.length ? `${n.suspects[0].touched ? `likely (${n.suspects[0].touched})` : 'no related commit; latest'}: ${suspectText(n.suspects)}` : 'no commits since the previous run (flaky or environment?)';
    out.push(`- newly failing **${n.suite}** \`${md(n.id)}\` · ${likely}`);
  }
  for (const f of fixed) out.push(`- fixed (or renamed/removed) **${f.suite}** \`${md(f.id)}\``);
}
mkdirSync(dirname(args.status), { recursive: true });
writeFileSync(`${args.status}.tmp`, `${out.join('\n')}\n`);
renameSync(`${args.status}.tmp`, args.status);

// ---------------------------------------------------------------- Discord text
const fit = (s) => (s.length <= PUSH_MAX ? s : `${s.slice(0, PUSH_MAX - 1)}…`);
const total = failingList.length;
const isSunday = new Intl.DateTimeFormat('en-US', { timeZone: 'Europe/Berlin', weekday: 'short' }).format(now) === 'Sun';
const week = history.filter((h) => now - new Date(h.at) < 7 * 864e5);
const weekText = week.length ? `week: ${week[0].failing}→${total} failing, ${week.reduce((a, h) => a + h.newly, 0)} new, ${week.reduce((a, h) => a + h.fixed, 0)} fixed, ${week.filter((h) => h.infra.length).length} infra` : '';
let push = '';
let notify = false;
if (baseline) {
  notify = true;
  push = `Baseline on ${short(sha)}: ${total} failing tests${infraJobs.length ? `; infra failure: ${infraJobs.map((j) => j.name).join(', ')}` : ''}.`;
} else {
  const parts = [];
  if (newly.length) parts.push(`${newly.length} newly failing`);
  if (fixed.length) parts.push(`${fixed.length} fixed`);
  if (infraJobs.length) parts.push(`infra failure (${infraJobs.map((j) => j.name).join(', ')})`);
  if (parts.length) {
    notify = true;
    push = `${short(sha)}: ${parts.join(', ')}; ${total} failing.`;
    if (newly.length) {
      const top = newly[0].suspects.find((x) => x.touched);
      const name = newly[0].id.split(' :: ').at(-1).split(' › ').at(-1).replace(/ \[[^\]]+\]$/, '');
      push += ` New: ${newly[0].suite} "${name.slice(0, 32)}"${top ? `, likely ${top.hash}` : ''}`;
    }
  }
  if (isSunday) {
    notify = true;
    push = push ? (push.length + weekText.length + 2 <= PUSH_MAX ? `${push} ${weekText[0].toUpperCase()}${weekText.slice(1)}.` : push) : `Weekly: ${week.length} runs, ${weekText.replace(/^week: /, '')}.`;
  }
}
const summary = `${short(sha)} · ${total} failing · ${newly.length} new · ${fixed.length} fixed · infra: ${infraJobs.map((j) => j.name).join(', ') || 'none'}`;
process.stdout.write(`${JSON.stringify({ summary, notify, push: fit(push), baseline, newly: newly.length, fixed: fixed.length, failing: total, checks: jobs })}\n`);
