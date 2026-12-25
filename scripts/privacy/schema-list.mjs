#!/usr/bin/env node
// The schema the privacy allowlist expects, as sorted `table.column` lines (names only).
// Used by schema-check.sh (CI: an empty database built from every migration) and by
// production-deploy.sh (the deployed database, read on the server through the deploy's own
// access). Marco, 23 Dec 2026: no other access to production's schema.
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';

const fileArg = process.argv.find((a) => a.startsWith('--allowlist='));
const file = fileArg ? fileArg.slice('--allowlist='.length) : new URL('../../privacy/allowlist.json', import.meta.url);
const allow = JSON.parse(readFileSync(file, 'utf8'));
const lines = Object.entries(allow.tables ?? {})
  // Views (`(view)`) are not tables; the check compares base tables only.
  .flatMap(([table, entry]) => (entry.columns ?? []).filter((c) => !c.startsWith('(')).map((column) => `${table}.${column}`))
  .sort();
if (process.argv.includes('--fingerprint')) {
  console.log(createHash('sha256').update(lines.join('\n') + '\n').digest('hex'));
} else {
  console.log(lines.join('\n'));
}
