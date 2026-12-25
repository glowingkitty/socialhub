// Privacy guard: source extraction (docs/specs/privacy-architecture.md PA-18..PA-23).
// Reads the tree (CI) or the git index (commit hook) and extracts every server table and column,
// every server log line that names a person, every push payload field, every third-party host and
// every analytics SDK. guard.mjs compares the result with privacy/allowlist.json.
import { execFileSync } from 'node:child_process';
import { readFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';

export const MIGRATIONS = 'crates/socialhub-server/migrations/';
export const SERVER_SRC = 'crates/socialhub-server/src/';

/** A file source: the working tree, or the git index (what a commit would contain). */
export function source(root, mode) {
  const files = execFileSync('git', ['ls-files', '-z'], { cwd: root, encoding: 'utf8', maxBuffer: 64 << 20 })
    .split('\0').filter(Boolean);
  if (mode !== 'index') {
    return { files, read: (p) => (existsSync(join(root, p)) ? readFileSync(join(root, p), 'utf8') : null) };
  }
  // One `git cat-file --batch` for every file we may need, so the hook stays far under a second.
  const cache = new Map();
  const load = (paths) => {
    const want = paths.filter((p) => !cache.has(p));
    if (!want.length) return;
    const out = execFileSync('git', ['cat-file', '--batch'], {
      cwd: root, input: want.map((p) => `:${p}`).join('\n') + '\n', maxBuffer: 256 << 20,
    });
    let at = 0;
    for (const p of want) {
      const nl = out.indexOf(10, at);
      const header = out.subarray(at, nl).toString();
      at = nl + 1;
      if (header.endsWith(' missing')) { cache.set(p, null); continue; }
      const size = Number(header.split(' ')[2]);
      cache.set(p, out.subarray(at, at + size).toString('utf8'));
      at += size + 1;
    }
  };
  return { files, load, read: (p) => { load([p]); return cache.get(p); } };
}

// ---- SQL ------------------------------------------------------------------------------------

function stripSqlComments(sql) {
  let out = '';
  for (let i = 0; i < sql.length; i++) {
    const c = sql[i];
    if (c === '-' && sql[i + 1] === '-') { while (i < sql.length && sql[i] !== '\n') i++; out += '\n'; continue; }
    if (c === '/' && sql[i + 1] === '*') { i = sql.indexOf('*/', i + 2); if (i < 0) break; i++; continue; }
    if (c === "'") { const j = sql.indexOf("'", i + 1); out += sql.slice(i, j + 1); i = j; continue; }
    if (c === '$') {
      const m = /^\$[A-Za-z_]*\$/.exec(sql.slice(i));
      if (m) { const j = sql.indexOf(m[0], i + m[0].length); out += sql.slice(i, j + m[0].length); i = j + m[0].length - 1; continue; }
    }
    out += c;
  }
  return out;
}

function splitTop(text, sep) {
  const parts = []; let depth = 0; let cur = ''; let quote = null;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (quote) { cur += c; if (c === quote) quote = null; continue; }
    if (c === "'" || c === '"') { quote = c; cur += c; continue; }
    if (c === '$') {
      const m = /^\$[A-Za-z_]*\$/.exec(text.slice(i));
      if (m) { const j = text.indexOf(m[0], i + m[0].length); cur += text.slice(i, j + m[0].length); i = j + m[0].length - 1; continue; }
    }
    if (c === '(') depth++;
    if (c === ')') depth--;
    if (c === sep && depth === 0) { parts.push(cur); cur = ''; continue; }
    cur += c;
  }
  if (cur.trim()) parts.push(cur);
  return parts;
}

const ident = (s) => s.replace(/"/g, '').toLowerCase().replace(/^public\./, '');
const CONSTRAINT = /^(constraint|primary|unique|foreign|check|exclude|like)\b/i;

/** The schema after every migration, in order: Map table -> { columns: Set, file, comment }. */
export function schema(src) {
  const files = src.files.filter((f) => f.startsWith(MIGRATIONS) && f.endsWith('.sql')).sort();
  src.load?.(files);
  const tables = new Map();
  const problems = [];
  for (const file of files) {
    const raw = src.read(file) ?? '';
    const sql = stripSqlComments(raw);
    for (const statement of splitTop(sql, ';')) {
      const s = statement.trim().replace(/\s+/g, ' ');
      let m;
      if ((m = /^create (?:unlogged |temp |temporary )?table (?:if not exists )?([\w."]+) ?\((.*)\)[^)]*$/i.exec(s))) {
        const name = ident(m[1]);
        const columns = new Set(tables.get(name)?.columns ?? []);
        for (const item of splitTop(m[2], ',')) {
          const t = item.trim();
          if (!t || CONSTRAINT.test(t)) continue;
          columns.add(ident(t.split(' ')[0]));
        }
        tables.set(name, { columns, file });
      } else if ((m = /^create (?:materialized )?view (?:if not exists )?([\w."]+)/i.exec(s))) {
        tables.set(ident(m[1]), { columns: new Set(['(view)']), file });
      } else if (/^create (?:unlogged |temp |temporary )?table/i.test(s)) {
        problems.push(`${file}: could not read a CREATE TABLE statement; write it as CREATE TABLE name (columns)`);
      } else if ((m = /^alter table (?:if exists )?(?:only )?([\w."]+) (.*)$/i.exec(s))) {
        const name = ident(m[1]);
        const rest = m[2];
        let r;
        if ((r = /^rename to ([\w."]+)$/i.exec(rest))) {
          const t = tables.get(name); tables.delete(name); if (t) tables.set(ident(r[1]), t); continue;
        }
        const t = tables.get(name);
        if (!t) { problems.push(`${file}: ALTER TABLE ${name} before it exists`); continue; }
        for (const action of splitTop(rest, ',')) {
          const a = action.trim();
          if ((r = /^add (?:column )?(?:if not exists )?([\w"]+)/i.exec(a)) && !CONSTRAINT.test(r[1])) t.columns.add(ident(r[1]));
          else if ((r = /^drop (?:column )?(?:if exists )?([\w"]+)/i.exec(a)) && !/^constraint$/i.test(r[1])) t.columns.delete(ident(r[1]));
          else if ((r = /^rename (?:column )?([\w"]+) to ([\w"]+)$/i.exec(a)) && !/^constraint$/i.test(r[1])) {
            t.columns.delete(ident(r[1])); t.columns.add(ident(r[2]));
          }
        }
      } else if ((m = /^drop (?:table|view|materialized view) (?:if exists )?(.*?)(?: cascade| restrict)?$/i.exec(s))) {
        for (const n of m[1].split(',')) tables.delete(ident(n.trim()));
      }
    }
  }
  return { tables, problems };
}

// ---- Rust macros ----------------------------------------------------------------------------

/** Balanced text of a macro/struct starting at `open` (the index of its opening bracket). */
export function balanced(text, open) {
  const close = { '(': ')', '{': '}', '[': ']' }[text[open]];
  let depth = 0;
  for (let i = open; i < text.length; i++) {
    const c = text[i];
    if (c === '"') { i++; while (i < text.length && text[i] !== '"') { if (text[i] === '\\') i++; i++; } continue; }
    if (c === 'r' && text[i + 1] === '#' && text[i + 2] === '"') { const j = text.indexOf('"#', i + 3); i = j + 1; continue; }
    if (c === '/' && text[i + 1] === '/') { while (i < text.length && text[i] !== '\n') i++; continue; }
    if (c === text[open]) depth++;
    else if (c === close && --depth === 0) return text.slice(open, i + 1);
  }
  return text.slice(open);
}

/** Words that name a person in a log line or a push field (PA-18, PA-10). */
export const PERSON = /\b(account|accounts|acct|sender|recipient|recipients|peer|peers|owner|member|members|user|users|caller|callee|attendee|attendees|invitee|inviter|blocker|blocked|follower|followee|author|reporter|voter|creator|subject|person|people|email|liker|client_ip|ip)(_?ids?|_keys?|_hash)?\b/gi;

const LOG_MACRO = /\b(eprintln|println|eprint|print|(?:(?:log|tracing)::)?(?:info|warn|error|debug|trace))!\s*\(/g;
const TEST_START = /#\[cfg\(test\)\]\s*mod\s+\w+\s*\{/;

/** Every log statement in server code that names a person: { file, line, text, people }. */
export function logLines(src) {
  const files = src.files.filter((f) => f.startsWith(SERVER_SRC) && f.endsWith('.rs'));
  src.load?.(files);
  const found = [];
  for (const file of files) {
    let text = src.read(file) ?? '';
    const t = TEST_START.exec(text);
    if (t) text = text.slice(0, t.index); // unit tests never log in production
    for (const m of text.matchAll(LOG_MACRO)) {
      const body = balanced(text, m.index + m[0].length - 1);
      const people = new Set([...body.matchAll(PERSON)].map((p) => p[1].toLowerCase().replace(/s$/, '')));
      if (!people.size) continue;
      const literal = /"((?:[^"\\]|\\.)*)"/.exec(body)?.[1] ?? body;
      found.push({
        file, line: text.slice(0, m.index).split('\n').length,
        text: literal.replace(/\s+/g, ' ').trim(), people: [...people].sort(),
      });
    }
  }
  return found;
}

/** Every key a push payload can carry: { file, key }. Push builder files (allowlist push.files)
 *  are read whole; elsewhere `Alert { … }` literals and `apns::push_each/push_all/alert_pushes(…)` / `webpush::send(…)`
 *  calls. The dump test (PA-21) captures real payloads as the second line of defence. */
export function pushFields(src, pushFiles) {
  const files = src.files.filter((f) => f.startsWith(SERVER_SRC) && f.endsWith('.rs'));
  src.load?.(files);
  const found = new Map();
  const add = (file, key) => found.set(`${file}#${key}`, { file, key });
  for (const file of files) {
    let text = src.read(file) ?? '';
    const t = TEST_START.exec(text);
    if (t) text = text.slice(0, t.index);
    const chunks = [];
    if (pushFiles.includes(file)) {
      for (const m of text.matchAll(/json!\s*\(/g)) chunks.push(balanced(text, m.index + m[0].length - 1));
      for (const m of text.matchAll(/\[\s*"([A-Za-z0-9_-]+)"\s*\]\s*=[^=]/g)) add(file, m[1]);
    } else {
      for (const m of text.matchAll(/\b(?:apns::push_each|apns::push_all|apns::alert_pushes|apns::push|webpush::send\w*)\s*\(/g)) chunks.push(balanced(text, m.index + m[0].length - 1));
    }
    for (const m of text.matchAll(/\bAlert\s*\{/g)) {
      if (/struct\s+Alert/.test(text.slice(Math.max(0, m.index - 20), m.index + 6))) continue;
      chunks.push(balanced(text, m.index + m[0].length - 1));
    }
    for (const chunk of chunks) for (const k of chunk.matchAll(/"([A-Za-z0-9_-]+)"\s*:/g)) add(file, k[1]);
  }
  return { fields: [...found.values()] };
}

// ---- hosts and analytics --------------------------------------------------------------------

const HOST_AREAS = [
  ['server', /^crates\/socialhub-server\/src\/.*\.rs$/],
  ['core', /^crates\/socialhub-(client-core|web-core|crypto|apple-core)\/src\/.*\.rs$/],
  ['web', /^frontend\/(src\/.*\.(ts|tsx|js|mjs)|vercel\.json|index\.html|public\/.*\.(js|json))$/],
  ['apple', /^apple\/.*\.swift$/],
];
const TEST_PATH = /(\/tests?\/|\.test\.|\.spec\.|Tests\/|UITests|\/fixtures?\/|\/preview|Preview|\/dev\/|test_|_test\.rs)/;
const EXAMPLE_HOST = /(^|\.)(example\.(org|com|net)|example|localhost|test|invalid|local)$|^(127\.|0\.0\.0\.0|\[::1\]|10\.|192\.168\.)/;

/** Every third-party host named in code that runs for users: Map host -> Set areas. */
export function hosts(src) {
  const out = new Map();
  const files = src.files.filter((f) => HOST_AREAS.some(([, r]) => r.test(f)) && !TEST_PATH.test(f));
  src.load?.(files);
  for (const file of files) {
    const area = HOST_AREAS.find(([, r]) => r.test(file))[0];
    let text = src.read(file) ?? '';
    const t = TEST_START.exec(text);
    if (t) text = text.slice(0, t.index);
    for (const m of text.matchAll(/\b(?:https?|wss?):\/\/([a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+)/g)) {
      const host = m[1].toLowerCase();
      if (EXAMPLE_HOST.test(host)) continue;
      if (!out.has(host)) out.set(host, new Set());
      out.get(host).add(area);
    }
  }
  return out;
}

/** Analytics and telemetry SDKs (PA-19): none is allowed without an allowlist entry. */
export const ANALYTICS = /(^|[/@"' -])(sentry|posthog|mixpanel|amplitude|segment|analytics|firebase|crashlytics|google-analytics|gtag|plausible|datadog|newrelic|new-relic|bugsnag|appcenter|app-center|heap|hotjar|fullstory|logrocket|matomo|umami|rudderstack|opentelemetry|honeycomb|telemetrydeck|countly|appsflyer|adjust|branch-sdk)([/@"' -]|$)/i;

export function analytics(src) {
  const manifests = src.files.filter((f) => /(^|\/)(package\.json|Cargo\.toml|project\.yml|Package\.swift|Podfile)$/.test(f)
    && !f.includes('node_modules'));
  src.load?.(manifests);
  const found = [];
  for (const file of manifests) {
    for (const [i, line] of (src.read(file) ?? '').split('\n').entries()) {
      if (/^\s*(#|\/\/)/.test(line)) continue;
      const m = ANALYTICS.exec(line);
      if (m) found.push({ file, line: i + 1, name: m[2].toLowerCase() });
    }
  }
  return found;
}
