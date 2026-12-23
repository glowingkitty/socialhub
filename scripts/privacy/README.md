# Privacy guard

The server must never be able to read or derive who knows whom, who talks to whom, or who goes
where (AGENTS.md "Privacy", [spec](../../docs/specs/privacy-architecture.md)). This guard makes
that checkable, so the code can't drift from it again.

## What is checked

`privacy/allowlist.json` lists, with a reason each:

- every server **table and column** (read from `crates/socialhub-server/migrations/`);
- every server **log line** that names a person (account, sender, peer, email, …); a line with
  two person identifiers is never allowed;
- every **push payload field** (APNs and web push), marking identifiers; identifiers are allowed
  only as temporary exceptions;
- every **third-party host** named in server, core, web or Apple code;
- **analytics or telemetry SDKs** (none today).

`exceptions` holds today's known violations (audits of 23 Dec 2026), each with the stage that
removes it. Exceptions **can only shrink**: removing an entry needs no approval, adding or
changing one does.

## Where it runs

| Where | Command | Notes |
| --- | --- | --- |
| Commit hook (Claude, Codex, plain git) | `.githooks/pre-commit` → `guard.mjs --staged` | only the files the commit changes; well under a second |
| Claude/Codex tool guard | `.claude/hooks/privacy-guard.sh` | refuses `git commit --no-verify`/`-n` and `core.hooksPath` changes |
| **Required CI check** on dev and main | `.github/workflows/privacy.yml` → `guard.mjs --ci` | the real barrier: full tree, approvals, append-only history; no skip, quarantine or baseline |
| Before every production release | `scripts/privacy/release-gate.sh <sha>` | guard plus the dump test (`crates/socialhub-server/tests/privacy_dump.rs`) |
| Daily against production | `scripts/privacy/prod-schema.mjs` (timer `socialhub-privacy-schema`) | table and column names only, never rows; alerts Marco on a difference |

## When the guard stops you

1. Prefer not to store it. Keep relationships on the devices (encrypted records, sealed sender).
2. If the server truly needs it, add the entry with a reason, add a row to
   `docs/legal/data-inventory.md`, and ask Marco:
   `node scripts/privacy/approval.mjs digest` prints the `PRIVACY-…` code and what grew.
   Send an `ask` push with that list. Marco answers in his own words through the owner connector,
   with the code (for example "I approve PRIVACY-1a2b3c4d5e6f").
3. `node scripts/privacy/approval.mjs record <receipt>` checks the receipt with the owner connector
   and appends `privacy/approvals.jsonl`. Commit it with the approved files.

**No chat may approve its own exception.** The same applies to any change to the guard, its tests,
the hook or the workflow. The approval log is append-only.

## Limits (honest)

- The guard reads code statically. Payloads built far from a push call, or identifiers hidden in
  error text, can slip past it. The dump test is the second line: it captures real pushes and dumps
  every row after a realistic scenario.
- Until the separate-user signer exists (`privacy/approval-key.pub`), an approval record is checked
  for form and the owner connector receipt, not cryptographically: chats share the OS user with the
  connector. Every new record is reported to Marco by the daily check, so a forged one would show up.
  Once the key is committed, CI requires a valid Ed25519 signature on every later record.
- A chat acting as the repository owner on GitHub could still edit the workflow or the rulesets.
  The daily production check and the approval report are the backstop for that.
