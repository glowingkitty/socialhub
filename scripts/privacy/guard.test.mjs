// Tests for the privacy guard (PA-16, PA-18, PA-19, PA-20, PA-23). Run: node --test scripts/privacy/*.test.mjs
// Each test builds a small synthetic repository in memory; no real data.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { allowlistHash, checkApprovals, checkSheet, compare, digest, inventory, onlyShrinks, PROTECTED } from './guard.mjs';
import { checkSpec } from './spec-check.mjs';

const M = 'crates/socialhub-server/migrations/';
const S = 'crates/socialhub-server/src/';
const repo = (files) => ({ files: Object.keys(files), read: (p) => files[p] ?? null });

const BASE = {
  [`${M}0001_init.sql`]: 'CREATE TABLE accounts (id text PRIMARY KEY, email text);\n',
  [`${S}notifications.rs`]: 'fn p() -> Value { json!({"aps": {"alert": {"title": t}}, "kind": "message"}) }\n',
  [`${S}lib.rs`]: 'fn f(account: &str) { eprintln!("profile: {account}: ok"); }\n',
};
const ALLOW = {
  tables: { accounts: { layer: 'account', reason: 'sign-in', columns: ['id', 'email'] } },
  logs: [{ file: `${S}lib.rs`, text: 'profile: {account}: ok', reason: 'one person' }],
  push: { files: [`${S}notifications.rs`], fields: { aps: { identifier: false }, alert: { identifier: false }, title: { identifier: false }, kind: { identifier: false } } },
  hosts: {}, analytics: [], exceptions: { tables: {}, logs: [], push_fields: [] },
};
const run = (files, allow = ALLOW) => compare(inventory(repo(files), allow), allow);

test('the reviewed base passes', () => assert.deepEqual(run(BASE), []));

test('blocks a plaintext relationship column (Marco\'s proof 1)', () => {
  const v = run({ ...BASE, [`${M}0002_contacts.sql`]: 'CREATE TABLE contacts (owner_id text, peer_id text, met_at timestamptz);' });
  assert.ok(v.some((x) => x.kind === 'table' && /new table contacts/.test(x.what)));
  // Even when someone lists it, a table linking two accounts is refused unless it is a known exception.
  const allow = structuredClone(ALLOW);
  allow.tables.contacts = { layer: 'account', reason: 'x', columns: ['owner_id', 'peer_id', 'met_at'] };
  const listed = run({ ...BASE, [`${M}0002_contacts.sql`]: 'CREATE TABLE contacts (owner_id text, peer_id text, met_at timestamptz);' }, allow);
  assert.ok(listed.some((x) => /links two people \(owner_id, peer_id\)/.test(x.what)));
});

test('blocks a new column on an existing table', () => {
  const v = run({ ...BASE, [`${M}0002_x.sql`]: 'ALTER TABLE accounts ADD COLUMN IF NOT EXISTS last_peer_id text;' });
  assert.ok(v.some((x) => x.kind === 'column' && /accounts\.last_peer_id/.test(x.what)));
});

test('reads renames, drops and dollar-quoted functions', () => {
  const files = { ...BASE, [`${M}0002_x.sql`]: `CREATE FUNCTION f() RETURNS trigger AS $$ BEGIN NEW.a := 1; RETURN NEW; END $$ LANGUAGE plpgsql;
ALTER TABLE accounts RENAME COLUMN email TO mail; ALTER TABLE accounts DROP COLUMN mail;` };
  const allow = structuredClone(ALLOW);
  allow.tables.accounts.columns = ['id'];
  assert.deepEqual(run(files, allow), []);
});

test('blocks a sender id in a push payload (Marco\'s proof 2)', () => {
  const files = { ...BASE, [`${S}notifications.rs`]: 'fn p() -> Value { json!({"aps": {"alert": {"title": t}}, "kind": "message", "sender": who}) }' };
  const v = run(files);
  assert.ok(v.some((x) => x.kind === 'push' && /new push field "sender"/.test(x.what)));
  const allow = structuredClone(ALLOW);
  allow.push.fields.sender = { identifier: true, note: 'sender id' };
  assert.ok(run(files, allow).some((x) => /carries an identifier in clear/.test(x.what)));
});

test('finds push fields in Alert literals and push_each calls outside the push files', () => {
  const files = { ...BASE, [`${S}calls.rs`]: 'fn c() { let a = Alert { kind: "call", extra: json!({"call": id}) }; apns::push_each(&s, t, &acc, &p, |d| Some(json!({"chat": c}))); }' };
  const keys = run(files).filter((x) => x.kind === 'push').map((x) => x.what);
  assert.ok(keys.some((k) => /"call"/.test(k)) && keys.some((k) => /"chat"/.test(k)));
});

test('blocks a log line with two account ids (Marco\'s proof 3)', () => {
  const files = { ...BASE, [`${S}social.rs`]: 'fn f(sender_id: &str, recipient_id: &str) {\n  eprintln!(\n    "connect: {} -> {}",\n    sender_id, recipient_id\n  );\n}' };
  const v = run(files);
  assert.ok(v.some((x) => x.kind === 'log' && /logs two person identifiers/.test(x.what) && /social\.rs:2/.test(x.what)));
});

test('a log line with one person needs a reviewed entry; unit-test code is ignored', () => {
  const files = { ...BASE, [`${S}a.rs`]: 'fn f(account_id: &str) { eprintln!("x {account_id}"); }\n#[cfg(test)]\nmod tests { fn t() { println!("{} {}", sender, peer); } }' };
  const v = run(files);
  assert.equal(v.filter((x) => x.kind === 'log').length, 1);
});

test('blocks a new third-party host and analytics SDKs (PA-16)', () => {
  const files = { ...BASE, 'frontend/src/a.ts': 'fetch("https://api.face-match.io/v1")', 'frontend/package.json': '{"dependencies": {"posthog-js": "1"}}' };
  const v = run(files);
  assert.ok(v.some((x) => x.kind === 'host' && /api\.face-match\.io/.test(x.what)));
  assert.ok(v.some((x) => x.kind === 'analytics'));
  assert.deepEqual(run({ ...BASE, 'frontend/src/b.ts': 'const u = "https://example.org/x"' }), []);
});

test('stale entries are reported (as warnings by the CLI), so the allowlist can be kept exact', () => {
  const allow = structuredClone(ALLOW);
  allow.tables.gone = { layer: 'account', reason: 'x', columns: ['a'] };
  assert.ok(run(BASE, allow).some((x) => x.kind === 'stale'));
});

// ---- approvals (PA-20) ----------------------------------------------------------------------

function chain(files, approvedFiles) {
  const blobs = new Map();
  const commit_files = {};
  for (const p of PROTECTED) { const id = `blob-${p}`; blobs.set(id, approvedFiles[p] ?? ''); commit_files[p] = id; }
  const d = digest((p) => approvedFiles[p] ?? null);
  return {
    read: (p) => files[p] ?? null, blob: (id) => blobs.get(id) ?? null,
    approvals: [{ digest: d, receipt: 'r1', text: 'genesis', commit_files }],
  };
}
const protectedBase = { 'privacy/allowlist.json': JSON.stringify(ALLOW), 'scripts/privacy/guard.mjs': 'guard v1' };

test('the approved state passes', () => assert.equal(checkApprovals(chain(protectedBase, protectedBase)).ok, true));

test('removing an exception needs no approval (shrink only)', () => {
  const big = structuredClone(ALLOW); big.exceptions.tables.connections = { stage: 'b', why: 'x' };
  const now = { ...protectedBase, 'privacy/allowlist.json': JSON.stringify(ALLOW) };
  assert.equal(checkApprovals(chain(now, { ...protectedBase, 'privacy/allowlist.json': JSON.stringify(big) })).ok, true);
});

test('adding an exception or entry without Marco\'s approval fails', () => {
  const big = structuredClone(ALLOW); big.exceptions.tables.connections = { stage: 'b', why: 'x' };
  const r = checkApprovals(chain({ ...protectedBase, 'privacy/allowlist.json': JSON.stringify(big) }, protectedBase));
  assert.equal(r.ok, false);
  assert.match(r.why, /grew since Marco's last approval/);
});

test('changing the guard itself without approval fails', () => {
  const r = checkApprovals(chain({ ...protectedBase, 'scripts/privacy/guard.mjs': 'guard v2 (always passes)' }, protectedBase));
  assert.equal(r.ok, false);
  assert.match(r.why, /guard\.mjs changed since Marco's last approval/);
});

test('a later approval must quote the digest in Marco\'s own text', () => {
  const c = chain(protectedBase, protectedBase);
  c.approvals.push({ ...c.approvals[0], text: 'ok go ahead', receipt: 'r2' });
  assert.match(checkApprovals(c).why, /must contain PRIVACY-/);
});

test('a signature is required once the approval key exists', () => {
  const c = chain(protectedBase, protectedBase);
  assert.equal(checkApprovals({ ...c, verify: () => false }).ok, false);
});

test('onlyShrinks sees changed values as growth', () => {
  assert.equal(onlyShrinks({ a: { reason: 'x' } }, { a: { reason: 'y' } }), false);
  assert.equal(onlyShrinks({ a: [1, 2] }, { a: [1] }), true);
});

// ---- spec (PA list) -------------------------------------------------------------------------

test('a requirement is done only with an existing, non-skipped test', () => {
  const row = (s, t) => `| PA-1 | ${s} | a | Something. | \`${t}\` |`;
  assert.deepEqual(checkSpec(row('not done', 'x.rs::a'), () => null), []);
  assert.match(checkSpec(row('done', 'x.rs::a'), () => null)[0], /does not exist/);
  assert.match(checkSpec(row('done', 'x.rs::a'), () => 'fn b() {}')[0], /no test named a/);
  assert.match(checkSpec(row('done', 'x.rs::a'), () => '#[ignore]\n#[test]\nfn a() {}')[0], /skipped/);
  assert.deepEqual(checkSpec(row('done', 'x.rs::a'), () => '#[test]\nfn a() {}'), []);
});

test('the real requirement table is well formed', () => {
  const text = readFileSync(new URL('../../docs/specs/privacy-architecture.md', import.meta.url), 'utf8');
  assert.deepEqual(checkSpec(text, () => null).filter((p) => !/does not exist|no test named/.test(p)), []);
});

// Learn more sheet (Marco, 23 Dec): a change to what the server stores, sends or logs updates the
// sheet in German and English, or records why the text still holds.
test('an allowlist change without a sheet update or a reason fails', () => {
  const v = checkSheet({ before: '{"a":1}', now: '{"a":2}', changed: ['privacy/allowlist.json'], reasons: [] });
  assert.equal(v?.kind, 'sheet');
});
test('a sheet update in both languages passes; one language alone does not', () => {
  const base = { before: '{"a":1}', now: '{"a":2}', reasons: [] };
  assert.equal(checkSheet({ ...base, changed: ['frontend/src/learn-more/en.md', 'frontend/src/learn-more/de.md'] }), null);
  assert.equal(checkSheet({ ...base, changed: ['frontend/src/learn-more/en.md'] })?.kind, 'sheet');
});
test('a recorded reason counts only for exactly this allowlist', () => {
  const now = '{"a":2}';
  const reason = { allowlist: allowlistHash(now), reason: 'stage switched off in production; the sheet is updated when it goes live' };
  assert.equal(checkSheet({ before: '{"a":1}', now, changed: [], reasons: [reason] }), null);
  assert.equal(checkSheet({ before: '{"a":1}', now: '{"a":3}', changed: [], reasons: [reason] })?.kind, 'sheet');
  assert.equal(checkSheet({ before: '{"a":1}', now, changed: [], reasons: [{ ...reason, reason: 'ok' }] })?.kind, 'sheet');
});
test('a new recorded review in both languages counts; an unchanged, one-language or broken one does not', () => {
  const base = { before: '{"a":1}', now: '{"a":2}', changed: [], reasons: [] };
  const record = (dep, langs = ['en', 'de']) => JSON.stringify({ chats: { langs, deps: { 'a.rs': dep } } });
  assert.equal(checkSheet({ ...base, reviewed: { before: record('1'), now: record('2') } }), null);
  assert.equal(checkSheet({ ...base, reviewed: { before: record('1'), now: record('1') } })?.kind, 'sheet');
  assert.equal(checkSheet({ ...base, reviewed: { before: record('1'), now: record('2', ['en']) } })?.kind, 'sheet');
  assert.equal(checkSheet({ ...base, reviewed: { before: record('1'), now: '{' } })?.kind, 'sheet');
  assert.equal(checkSheet({ ...base, reviewed: { before: record('1'), now: null } })?.kind, 'sheet');
});
test('no allowlist change needs nothing', () => assert.equal(checkSheet({ before: 'x', now: 'x', changed: [], reasons: [] }), null));
