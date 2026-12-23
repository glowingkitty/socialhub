#!/usr/bin/env node
// Daily and post-release check (PA-22): production's schema, table and column NAMES only (never a
// row), against privacy/allowlist.json. Also reports new approval records, so a forged one shows up.
//
//   node scripts/privacy/prod-schema.mjs [--host IP] [--key FILE] [--allowlist FILE] [--alert]
//
// Exit 1 on any difference. --alert asks Marco through /home/superdev/bin/notify-marco (the gate
// decides when it goes out). Runs from the dev host, the only address with SSH to the VM.
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const arg = (name) => { const i = process.argv.indexOf(name); return i > 0 ? process.argv[i + 1] : null; };
const host = arg('--host') ?? readFileSync(join(homedir(), '.config/socialhub-production/cutover-host'), 'utf8').trim();
if (!/^(\d{1,3}\.){3}\d{1,3}$/.test(host)) throw new Error('no production host');
const allow = JSON.parse(readFileSync(arg('--allowlist') ?? join(root, 'privacy/allowlist.json'), 'utf8'));
const INFRA = new Set(['_sqlx_migrations']);

// A forced-command key (user shschema, Postgres role schema_reader without table privileges): the VM
// runs only /usr/local/sbin/socialhub-schema-names, which prints sorted `table.column` lines from
// pg_catalog. No SQL is sent and no row can be read.
const key = arg('--key') ?? join(homedir(), '.config/socialhub-production/schema-read_ed25519');
const out = execFileSync('ssh', ['-i', key, '-o', 'IdentitiesOnly=yes', '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=yes',
  '-o', 'ConnectTimeout=15', `shschema@${host}`], { encoding: 'utf8', timeout: 60_000 });
const live = new Map();
for (const line of out.split('\n').filter(Boolean)) {
  const [t, c] = line.split('.');
  if (INFRA.has(t)) continue;
  if (!live.has(t)) live.set(t, new Set());
  live.get(t).add(c);
}
const diff = [];
for (const [t, cols] of live) {
  const entry = allow.tables?.[t];
  if (!entry) { diff.push(`unlisted table ${t}`); continue; }
  for (const c of cols) if (!entry.columns.includes(c)) diff.push(`unlisted column ${t}.${c}`);
}
for (const [t, entry] of Object.entries(allow.tables ?? {})) {
  if (!live.has(t)) diff.push(`table ${t} is in the allowlist but not in production`);
  else for (const c of entry.columns) if (!live.get(t).has(c)) diff.push(`column ${t}.${c} is in the allowlist but not in production`);
}
// New approval records since the last run (state outside the repo).
const state = join(homedir(), '.local/state/socialhub-privacy');
mkdirSync(state, { recursive: true });
const seenPath = join(state, 'approvals-seen');
const approvals = (existsSync(join(root, 'privacy/approvals.jsonl')) ? readFileSync(join(root, 'privacy/approvals.jsonl'), 'utf8') : '')
  .split('\n').filter(Boolean).map((l) => JSON.parse(l));
const seen = existsSync(seenPath) ? Number(readFileSync(seenPath, 'utf8')) : 0;
const fresh = approvals.slice(seen).map((a) => `PRIVACY-${a.digest.slice(0, 12)} (receipt ${a.receipt})`);

console.log(`production schema: ${live.size} tables; ${diff.length} difference(s) from the allowlist`);
for (const d of diff.slice(0, 50)) console.log(`  ✗ ${d}`);
if (fresh.length) console.log(`new approval records: ${fresh.join(', ')}`);
if (process.argv.includes('--alert') && (diff.length || fresh.length)) {
  const text = diff.length
    ? `Production's database differs from the privacy allowlist in ${diff.length} place(s), first: ${diff[0]}.`
    : `New privacy approvals recorded: ${fresh.join(', ')}. Did you give them?`;
  execFileSync('/home/superdev/bin/notify-marco', ['ask', '--text', text, '--recommendation',
    diff.length ? 'Let the privacy chat revert the unlisted change today' : 'Reply only if one is not yours'], { stdio: 'inherit' });
}
writeFileSync(seenPath, String(approvals.length));
process.exit(diff.length ? 1 : 0);
