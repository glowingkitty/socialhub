#!/usr/bin/env node
// Privacy guard (docs/specs/privacy-architecture.md PA-18..PA-23; how-to: scripts/privacy/README.md).
//
//   node scripts/privacy/guard.mjs --staged   commit hook: checks what the commit would contain
//   node scripts/privacy/guard.mjs --ci       required CI check "privacy-guard": also approvals
//   node scripts/privacy/guard.mjs --report   print the extracted inventory as JSON
//
// There is no skip flag, environment override, quarantine or baseline. Anything new about people
// needs an allowlist entry, and any growth of the allowlist needs Marco's recorded approval.
import { createHash, createPublicKey, verify } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { analytics, hosts, logLines, pushFields, schema, source } from './lib.mjs';
import { checkSpec } from './spec-check.mjs';

export const ALLOWLIST = 'privacy/allowlist.json';
export const APPROVALS = 'privacy/approvals.jsonl';
/** Files whose change needs Marco's approval (shrinking the allowlist excepted). */
export const PROTECTED = [
  'privacy/allowlist.json', 'scripts/privacy/guard.mjs', 'scripts/privacy/lib.mjs',
  'scripts/privacy/spec-check.mjs', 'scripts/privacy/approval.mjs', 'scripts/privacy/guard.test.mjs',
  'privacy/approval-key.pub', '.github/workflows/privacy.yml',
  'scripts/privacy/schema-check.sh', 'scripts/privacy/schema-list.mjs', 'scripts/privacy/schema-query.sql',
  'scripts/privacy/schema-verify.sh', '.githooks/pre-commit', '.claude/hooks/privacy-guard.sh',
];
/** Paths whose change makes the commit hook run (everything else commits without a check). */
const WATCHED = /^(crates\/socialhub-server\/(src|migrations)\/|crates\/socialhub-(client-core|web-core|crypto|apple-core)\/src\/|frontend\/(src\/|vercel\.json|index\.html|public\/|package\.json)|apple\/|privacy\/|scripts\/privacy\/|docs\/specs\/privacy-architecture\.md|\.github\/workflows\/privacy\.yml|\.githooks\/|\.claude\/hooks\/privacy-guard\.sh|.*Cargo\.toml$)/;
const HELP = 'add a reviewed entry to privacy/allowlist.json and ask Marco to approve it (scripts/privacy/README.md)';

/** A column that names a person (an account, or a key/hash standing for one). */
const personColumn = (c) => /(^|_)(account|sender|recipient|peer|owner|member|user|caller|callee|attendee|invitee|inviter|blocker|blocked|follower|followee|author|reporter|voter|subject|creator|answered_by|claimed_by|issuer|liker|host|person|email)(_id|_ids|_key|_hash)?$/.test(c);

export function inventory(src, allow) {
  const { tables, problems } = schema(src);
  return {
    tables, problems,
    logs: logLines(src),
    push: pushFields(src, allow.push?.files ?? []),
    hosts: hosts(src),
    analytics: analytics(src),
  };
}

/** Violations of the allowlist: [{ kind, what, fix }]. Pure, for tests. */
export function compare(inv, allow, { partial = false } = {}) {
  const v = [];
  const ex = allow.exceptions ?? {};
  // A stale entry (listed, no longer in the code) reveals nothing: it warns, and removing it
  // needs no approval. Everything else fails.
  const say = (kind, what, fix = HELP) => { if (!(partial && kind === 'stale')) v.push({ kind, what, fix }); };
  for (const p of inv.problems) say('schema', p, 'rewrite the migration so the guard can read it');

  // Tables and columns (PA-19): every one listed; tables linking two people are exceptions only.
  for (const [name, t] of inv.tables) {
    const entry = allow.tables?.[name];
    if (!entry) { say('table', `new table ${name} (${t.file})`); continue; }
    if (!entry.reason) say('table', `table ${name} has no reason in the allowlist`);
    for (const c of t.columns) if (!(entry.columns ?? []).includes(c)) say('column', `new column ${name}.${c} (${t.file})`);
    const people = [...t.columns].filter(personColumn);
    if (people.length >= 2 && !['public', 'moderation'].includes(entry.layer) && !ex.tables?.[name]) {
      say('table', `table ${name} links two people (${people.join(', ')}) and is not a listed exception`,
        'keep relationships on the devices (docs/specs/privacy-architecture.md); the server must not link two accounts');
    }
  }
  for (const name of Object.keys(allow.tables ?? {})) {
    if (!inv.tables.has(name)) say('stale', `allowlist lists table ${name}, which no migration creates`, 'remove the stale entry');
    else for (const c of allow.tables[name].columns ?? []) {
      if (!inv.tables.get(name).columns.has(c)) say('stale', `allowlist lists column ${name}.${c}, which is gone`, 'remove the stale entry');
    }
  }
  for (const name of Object.keys(ex.tables ?? {})) if (!inv.tables.has(name)) say('stale', `exception for table ${name}, which is gone`, 'remove the exception (it can only shrink)');

  // Log lines (PA-18): a person identifier needs an entry; two only as a temporary exception.
  const logKey = (l) => `${l.file}|${l.text}`;
  const listedLogs = new Set((allow.logs ?? []).map(logKey));
  const notPair = new Set((allow.logs ?? []).filter((l) => l.not_a_pair).map(logKey));
  const exLogs = new Set((ex.logs ?? []).map(logKey));
  for (const l of inv.logs) {
    const k = logKey(l);
    if (l.people.length >= 2 && !exLogs.has(k) && !notPair.has(k)) {
      say('log', `${l.file}:${l.line} logs two person identifiers (${l.people.join(', ')}): "${l.text}"`,
        'log at most one person identifier, never a pair (PA-18)');
    } else if (l.people.length < 2 && !listedLogs.has(k) && !exLogs.has(k)) {
      say('log', `${l.file}:${l.line} logs a person identifier (${l.people.join(', ')}): "${l.text}"`);
    }
  }
  const seenLogs = new Set(inv.logs.map(logKey));
  for (const l of [...(allow.logs ?? []), ...(ex.logs ?? [])]) if (!seenLogs.has(logKey(l))) say('stale', `allowlist lists a log line that is gone: ${l.file} "${l.text}"`, 'remove the stale entry');

  // Push fields (PA-10): every key listed; identifiers only as temporary exceptions.
  const fields = allow.push?.fields ?? {};
  const exPush = new Set(ex.push_fields ?? []);
  for (const { file, key } of inv.push.fields) {
    const entry = fields[key];
    if (!entry) { say('push', `new push field "${key}" in ${file}`); continue; }
    if (entry.identifier && !exPush.has(key)) {
      say('push', `push field "${key}" (${file}) carries an identifier in clear`, 'push only a generic wake-up; the app fetches and decrypts (PA-10)');
    }
  }
  const seenPush = new Set(inv.push.fields.map((f) => f.key));
  for (const k of Object.keys(fields)) if (!seenPush.has(k)) say('stale', `allowlist lists push field "${k}", which no push uses`, 'remove the stale entry');
  for (const k of exPush) if (!k.startsWith('header:') && !seenPush.has(k)) say('stale', `exception for push field "${k}", which is gone`, 'remove the exception (it can only shrink)');

  // Third parties (PA-16, PA-19).
  for (const [host, areas] of inv.hosts) {
    const entry = allow.hosts?.[host];
    if (!entry) { say('host', `new third-party host ${host} (${[...areas].join(', ')})`); continue; }
    for (const a of areas) if (!(entry.areas ?? []).includes(a)) say('host', `host ${host} is now also called from ${a}`);
  }
  for (const host of Object.keys(allow.hosts ?? {})) if (!inv.hosts.has(host)) say('stale', `allowlist lists host ${host}, which no code names`, 'remove the stale entry');
  const allowedSdk = new Set((allow.analytics ?? []).map((a) => `${a.file}|${a.name}`));
  for (const a of inv.analytics) if (!allowedSdk.has(`${a.file}|${a.name}`)) say('analytics', `${a.file}:${a.line} adds analytics or telemetry (${a.name})`, 'SocialHub has no analytics; ask Marco before adding any');
  return v;
}

// ---- approvals (PA-20) ----------------------------------------------------------------------

/** sha256 over the protected files' paths and contents, as `read` returns them. */
export function digest(read) {
  const h = createHash('sha256');
  for (const p of PROTECTED) h.update(`${p}\0${read(p) ?? ''}\0`);
  return h.digest('hex');
}

/** Leaves of a JSON value as "path=value" strings, for the shrink-only comparison. */
export function leaves(value, path = '', out = new Set()) {
  if (value && typeof value === 'object') {
    const entries = Array.isArray(value) ? value.map((x) => [JSON.stringify(x), x]) : Object.entries(value);
    for (const [k, x] of entries) leaves(x, `${path}/${k}`, out);
  } else out.add(`${path}=${JSON.stringify(value)}`);
  return out;
}

/** True when `now` only removes entries from `approved` (and changes nothing else). */
export function onlyShrinks(approved, now) {
  const before = leaves(approved);
  return [...leaves(now)].every((l) => before.has(l));
}

/** Check the approval chain: the protected files equal an approved state, or differ from the
 *  latest approved state only by a shrunk allowlist. `blob(path, commit)` reads git history. */
export function checkApprovals({ read, approvals, blob, verify }) {
  const now = digest(read);
  if (!approvals.length) return { ok: false, why: 'privacy/approvals.jsonl has no approval record' };
  for (const [i, a] of approvals.entries()) {
    if (!/^[0-9a-f]{64}$/.test(a.digest ?? '') || !a.receipt || !a.text || !a.commit_files) {
      return { ok: false, why: `approval record ${i + 1} is incomplete` };
    }
    if (i > 0 && !a.text.includes(`PRIVACY-${a.digest.slice(0, 12)}`)) {
      return { ok: false, why: `approval record ${i + 1}: Marco's text must contain PRIVACY-${a.digest.slice(0, 12)}` };
    }
    if (verify && !verify(a)) return { ok: false, why: `approval record ${i + 1} has no valid signature` };
  }
  if (approvals.some((a) => a.digest === now)) return { ok: true, why: 'matches an approved state' };
  const last = approvals.at(-1);
  const approvedFile = (p) => blob(last.commit_files[p]);
  for (const p of PROTECTED) {
    if (p === ALLOWLIST) continue;
    if ((read(p) ?? '') !== (approvedFile(p) ?? '')) {
      return { ok: false, why: `${p} changed since Marco's last approval; only Marco can approve guard changes (scripts/privacy/README.md)` };
    }
  }
  const approved = JSON.parse(approvedFile(ALLOWLIST) ?? '{}');
  if (!onlyShrinks(approved, JSON.parse(read(ALLOWLIST) ?? '{}'))) {
    return { ok: false, why: 'privacy/allowlist.json grew since Marco\'s last approval; ask Marco (scripts/privacy/README.md)' };
  }
  return { ok: true, why: 'allowlist only shrank since the last approval' };
}

// ---- Learn more sheet (Marco, 23 Dec) ---------------------------------------------------------
export const SHEET_REASONS = 'privacy/sheet-reasons.jsonl';
/** Files of the public privacy sheet ("Learn more"), German and English. */
export const SHEET = /(^|\/)(learn-more|privacy-sheet)([./_-]|\/|$)/i;
/** The recorded review of the sheets: {topic: {langs, deps}} (frontend/scripts/learn-more-review.mjs). */
export const SHEET_REVIEWED = 'frontend/src/lib/learn-more-reviewed.json';
const lang = (f, l) => f.split(/[/._-]/).includes(l);
export const allowlistHash = (text) => createHash('sha256').update(text ?? '').digest('hex');

/** A new review counts when a topic's reviewed dependencies changed and every topic was reviewed in
 *  both languages. An unreadable or removed record never counts. */
function newReview({ before, now } = {}) {
  try {
    const was = JSON.parse(before || '{}');
    const is = JSON.parse(now || '{}');
    const topics = Object.entries(is);
    return topics.every(([, r]) => r.langs?.includes('en') && r.langs.includes('de'))
      && topics.some(([k, r]) => JSON.stringify(r.deps ?? {}) !== JSON.stringify(was[k]?.deps ?? {}));
  } catch { return false; }
}

/** A change to what the server stores, sends or logs (the allowlist) comes with an update of the
 *  privacy sheet in German and English, or a recorded reason why the text still holds. */
export function checkSheet({ before, now, changed, reasons, reviewed }) {
  if ((before ?? '') === (now ?? '')) return null;
  const sheet = changed.filter((f) => SHEET.test(f));
  if (sheet.some((f) => lang(f, 'en')) && sheet.some((f) => lang(f, 'de'))) return null;
  if (newReview(reviewed)) return null;
  const h = allowlistHash(now);
  if (reasons.some((r) => r.allowlist === h && typeof r.reason === 'string' && r.reason.trim().length >= 20)) return null;
  return {
    kind: 'sheet',
    what: 'privacy/allowlist.json changed without an update of the Learn more privacy sheet (en and de)',
    fix: `update the sheet, or append {"allowlist":"${h}","reason":"why the text still holds"} to ${SHEET_REASONS}`,
  };
}

// ---- main -----------------------------------------------------------------------------------

function main() {
  const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
  const mode = process.argv.includes('--staged') ? 'index' : 'tree';
  const ci = process.argv.includes('--ci');
  const full = source(root, mode);
  // The commit hook looks only at what the commit changes (well under a second); CI checks all.
  let src = full;
  let partial = false;
  if (mode === 'index') {
    const changed = execFileSync('git', ['diff', '--cached', '--name-only', '--diff-filter=ACMR', '-z'], { cwd: root, encoding: 'utf8' })
      .split('\0').filter(Boolean);
    if (!changed.some((f) => WATCHED.test(f))) return;
    const migrations = changed.some((f) => f.startsWith('crates/socialhub-server/migrations/'));
    const keep = new Set(changed);
    src = { ...full, files: full.files.filter((f) => keep.has(f) || (migrations && f.startsWith('crates/socialhub-server/migrations/'))) };
    partial = true;
  }
  const allowText = full.read(ALLOWLIST);
  if (!allowText) { console.error(`privacy guard: ${ALLOWLIST} is missing`); process.exit(1); }
  const allow = JSON.parse(allowText);
  const inv = inventory(src, allow);
  if (process.argv.includes('--report')) {
    console.log(JSON.stringify({
      tables: Object.fromEntries([...inv.tables].map(([n, t]) => [n, { columns: [...t.columns], file: t.file }])),
      problems: inv.problems, logs: inv.logs, push: inv.push,
      hosts: Object.fromEntries([...inv.hosts].map(([h, a]) => [h, [...a]])), analytics: inv.analytics,
    }, null, 1));
    return;
  }
  const all = compare(inv, allow, { partial });
  const stale = all.filter((x) => x.kind === 'stale');
  const violations = all.filter((x) => x.kind !== 'stale');
  if (ci) for (const x of stale) console.log(`  ! [stale] ${x.what} → ${x.fix}`);
  for (const s of checkSpec(full.read('docs/specs/privacy-architecture.md') ?? '', (p) => full.read(p))) {
    violations.push({ kind: 'spec', what: s, fix: 'a requirement is done only with an existing, non-skipped test (PA list)' });
  }
  const approvals = (full.read(APPROVALS) ?? '').split('\n').filter(Boolean).map((l) => JSON.parse(l));
  const gitBlob = (id) => {
    if (!id) return null;
    try { return execFileSync('git', ['cat-file', 'blob', id], { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }); } catch { return null; }
  };
  const approval = checkApprovals({ read: (p) => full.read(p), approvals, blob: gitBlob, verify: loadVerifier(full) });
  if (!approval.ok) violations.push({ kind: 'approval', what: approval.why, fix: 'no chat may approve its own exception' });
  if (ci) checkHistory(root, full, violations);
  const sheet = checkSheet(sheetInput(root, mode, full));
  if (sheet) violations.push(sheet);
  // The Claude/Codex hook that refuses --no-verify must stay registered.
  if (!(full.read('.claude/settings.json') ?? '').includes('.claude/hooks/privacy-guard.sh')) {
    violations.push({ kind: 'hook', what: '.claude/settings.json no longer runs .claude/hooks/privacy-guard.sh', fix: 'restore the PreToolUse hook entry' });
  }
  if (!violations.length) {
    if (ci) console.log(`privacy guard: ok (${inv.tables.size} tables, ${inv.logs.length} person log lines, ${inv.push.fields.length} push fields, ${inv.hosts.size} hosts; ${approval.why})`);
    return;
  }
  console.error(`privacy guard: ${violations.length} problem(s). The server must never learn who knows whom (AGENTS.md).`);
  for (const x of violations.slice(0, 40)) console.error(`  ✗ [${x.kind}] ${x.what}\n      → ${x.fix}`);
  if (violations.length > 40) console.error(`  … and ${violations.length - 40} more`);
  process.exit(1);
}

/** What the sheet rule compares: the allowlist before this change (index: HEAD; tree: the
 *  merge-base with origin/dev) and the files the change touches. */
function sheetInput(root, mode, full) {
  const git = (args) => { try { return execFileSync('git', args, { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }); } catch { return null; } };
  let base = 'HEAD';
  let changed;
  if (mode === 'index') changed = (git(['diff', '--cached', '--name-only', '-z']) ?? '').split('\0');
  else {
    base = (git(['merge-base', 'HEAD', 'origin/dev']) ?? '').trim() || 'HEAD';
    changed = (git(['diff', '--name-only', '-z', base]) ?? '').split('\0');
  }
  const reasons = (full.read(SHEET_REASONS) ?? '').split('\n').filter(Boolean).map((l) => { try { return JSON.parse(l); } catch { return {}; } });
  return { before: git(['show', `${base}:${ALLOWLIST}`]), now: full.read(ALLOWLIST), changed: changed.filter(Boolean), reasons,
    reviewed: { before: git(['show', `${base}:${SHEET_REVIEWED}`]), now: full.read(SHEET_REVIEWED) } };
}

/** Ed25519 verification once Marco's approval key exists (privacy/approval-key.pub). */
function loadVerifier(src) {
  const pem = src.read('privacy/approval-key.pub');
  if (!pem) return null;
  return (a) => {
    try {
      const msg = Buffer.from(JSON.stringify({ project: 'socialhub', digest: a.digest, receipt: a.receipt, text: a.text }));
      return verify(null, msg, createPublicKey(pem), Buffer.from(a.signature ?? '', 'base64'));
    } catch { return false; }
  };
}

/** CI only: the approval log is append-only; earlier records may never change or vanish. */
function checkHistory(root, src, violations) {
  let base;
  try { base = execFileSync('git', ['merge-base', 'HEAD', 'origin/main'], { cwd: root, encoding: 'utf8' }).trim(); } catch { return; }
  let before = '';
  try { before = execFileSync('git', ['show', `${base}:${APPROVALS}`], { cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }); } catch { return; }
  if (!(src.read(APPROVALS) ?? '').startsWith(before)) {
    violations.push({ kind: 'approval', what: `${APPROVALS} rewrote earlier records`, fix: 'the approval log is append-only' });
  }
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) main();
