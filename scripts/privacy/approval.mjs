#!/usr/bin/env node
// Marco's approvals for the privacy guard (PA-20). No chat may approve its own exception.
//
//   node scripts/privacy/approval.mjs digest            what Marco would approve: the code and the
//                                                       allowlist growth since the last approval
//   node scripts/privacy/approval.mjs record RECEIPT    after Marco answered "I approve PRIVACY-…"
//                                                       through the owner connector: checks the
//                                                       receipt and appends privacy/approvals.jsonl
//
// `record` accepts only a receipt that the owner connector verifies for this chat and whose exact
// text contains the PRIVACY code of the files as they are now. Once privacy/approval-key.pub exists,
// it also needs --signature (from the separate-user signer) and CI verifies it.
import { execFileSync } from 'node:child_process';
import { appendFileSync, readFileSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { APPROVALS, ALLOWLIST, PROTECTED, digest, leaves } from './guard.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const read = (p) => (existsSync(join(root, p)) ? readFileSync(join(root, p), 'utf8') : null);
const verifier = process.env.OWNER_MESSAGE_VERIFY || '/home/superdev/projects/OpenMates/scripts/owner_message.py';
const [command, receipt] = process.argv.slice(2);
const d = digest(read);
const code = `PRIVACY-${d.slice(0, 12)}`;
const approvals = (read(APPROVALS) ?? '').split('\n').filter(Boolean).map((l) => JSON.parse(l));

if (command === 'digest') {
  console.log(code);
  const last = approvals.at(-1);
  if (last) {
    const before = leaves(JSON.parse(execFileSync('git', ['cat-file', 'blob', last.commit_files[ALLOWLIST]], { cwd: root, encoding: 'utf8' })));
    const added = [...leaves(JSON.parse(read(ALLOWLIST)))].filter((l) => !before.has(l));
    console.log(`allowlist entries added since the last approval: ${added.length}`);
    for (const l of added.slice(0, 50)) console.log(`  + ${l}`);
    for (const p of PROTECTED) {
      if (p === ALLOWLIST) continue;
      const blob = last.commit_files[p];
      const old = blob ? execFileSync('git', ['cat-file', 'blob', blob], { cwd: root, encoding: 'utf8' }) : '';
      if ((read(p) ?? '') !== old) console.log(`  changed: ${p}`);
    }
  }
} else if (command === 'record' && receipt) {
  const genesis = process.argv.includes('--genesis');
  if (genesis && approvals.length) throw new Error('the genesis record exists already');
  const out = execFileSync('python3', [verifier, 'verify', receipt], { encoding: 'utf8' });
  if (!out.startsWith('VERIFIED')) throw new Error(`the owner connector did not verify ${receipt}`);
  const text = out.split('\n').slice(1).join('\n').trim();
  if (!genesis && !text.includes(code)) throw new Error(`Marco's text must contain ${code} (the files changed since he was asked?)`);
  const signature = process.argv.find((a) => a.startsWith('--signature='))?.slice(12);
  if (read('privacy/approval-key.pub') && !signature) throw new Error('approval-key.pub exists: a --signature= from the signer is required');
  const commit_files = Object.fromEntries(PROTECTED.map((p) => [p,
    read(p) == null ? null : execFileSync('git', ['hash-object', '-w', join(root, p)], { encoding: 'utf8' }).trim()]));
  const record = { digest: d, receipt, text, recorded_at: new Date().toISOString(), commit_files, ...(signature ? { signature } : {}) };
  appendFileSync(join(root, APPROVALS), JSON.stringify(record) + '\n');
  console.log(`recorded ${code}; commit privacy/approvals.jsonl together with the approved files`);
} else {
  console.error('usage: approval.mjs digest | record RECEIPT');
  process.exit(2);
}
