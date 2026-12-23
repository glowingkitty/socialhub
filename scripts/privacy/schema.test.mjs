// PA-22: production's schema is checked through releases only (Marco, 23 Dec 2026).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync, mkdtempSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';

const root = new URL('../../', import.meta.url).pathname;
const list = (...args) => execFileSync('node', [join(root, 'scripts/privacy/schema-list.mjs'), ...args], { encoding: 'utf8' });

test('the schema list matches the allowlist', () => {
  const allow = JSON.parse(readFileSync(join(root, 'privacy/allowlist.json'), 'utf8'));
  const lines = list().trim().split('\n');
  const expected = Object.entries(allow.tables).flatMap(([t, e]) => e.columns.filter((c) => !c.startsWith('(')).map((c) => `${t}.${c}`)).sort();
  assert.deepEqual(lines, expected);
  // The fingerprint changes with any table or column, and is the sha256 of psql's -At output.
  const dir = mkdtempSync(join(tmpdir(), 'schema-'));
  const other = structuredClone(allow);
  other.tables.accounts.columns.push('peer_id');
  writeFileSync(join(dir, 'a.json'), JSON.stringify(other));
  assert.notEqual(list('--fingerprint'), list('--fingerprint', `--allowlist=${join(dir, 'a.json')}`));
});

test('CI builds the schema from the migrations and the deploy refuses a different one', () => {
  const suite = readFileSync(join(root, 'scripts/e2b/suite.sh'), 'utf8');
  assert.match(suite, /tier1-web\)[\s\S]*?scripts\/privacy\/schema-check\.sh/);
  const deploy = readFileSync(join(root, 'scripts/production-deploy.sh'), 'utf8');
  assert.match(deploy, /schema-list\.mjs" --fingerprint --allowlist=/);
  assert.match(deploy, /die "production schema differs/);
  // No remote access of its own (no other user, key or host).
  assert.doesNotMatch(deploy, /prod-schema|schema-read|shschema/);
});
