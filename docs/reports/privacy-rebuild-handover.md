# Privacy rebuild: handover (23 Dec 2026)

Owner chat "Privacy architecture" (Marco's brief of 23 Dec, receipts 2c3b9a4d05e21eaa,
280e0e0437875436). Design and requirements: [privacy-architecture.md](../specs/privacy-architecture.md).

## Where the work is

- Worktree `/home/superdev/projects/socialhub-privacy`, detached at origin/dev `1955b55ed`.
  **Nothing committed yet**: the commit hook blocks until the genesis approval record exists
  (`node scripts/privacy/approval.mjs record 2c3b9a4d05e21eaa --genesis`; receipt valid until
  25 Dec 11:00 UTC). Record it once the protected files (allowlist, guard, lib, spec-check,
  approval, guard.test, workflow, hook) are final, then commit; after that, any change to them
  needs Marco's yes with the `PRIVACY-<code>` from `approval.mjs digest`.
- Snapshot of every changed and new file: `~/.local/state/socialhub-privacy/snapshot-*.tar.gz`
  (restore with `tar xzf` inside a fresh worktree at `1955b55ed`).

## Done (not yet proven green in E2B unless said)

- Stage 0: `privacy/allowlist.json` (165 tables, 46 shrink-only exception tables), guard
  (`scripts/privacy/guard.mjs`, `lib.mjs`), commit hook (`.githooks/pre-commit`), Claude Bash hook
  (`.claude/hooks/privacy-guard.sh`, blocks `--no-verify`/`-n`/hooksPath), workflow
  `.github/workflows/privacy.yml`, approvals (`approval.mjs`), spec check, schema check from the
  migrations in Tier 1 (`schema-check.sh`) and at deploy (fingerprint), release gate in
  `production-deploy.sh`. The remote daily check was dropped (Marco, 23 Dec: no production access).
  Guard tests 19/19 green in E2B (before the stale-as-warning change).
- Dump test `crates/socialhub-server/tests/privacy_dump.rs`: first run found the expected
  links plus `chat_epochs`, `device_packages` (now exceptions, stage c). Evidence is now per
  recovery (a link counts as covered when one of its tables is an exception).
- Stage a code behind switches (all default off; table in the spec):
  `privacy_push_sealed` (apns.rs, notifications.rs: ids sealed to the device as `"r"` v2,
  VoIP `"r"` v1 with `c`), `privacy_qr_strict` (connection_codes.rs, private_profile.rs),
  `privacy_delete_ended` (social.rs `forget_connection`, message_requests.rs block; devices
  rebuild on an `active_digest` mismatch, no new column). Client core: QR never carries the
  profile key; disconnect rotates it. Apple: Kit `applyRouting` v2 + `routedUserInfo`,
  extension opens `"r"`, VoIP reads the call id from the route; Kit test added.
- In flight at handover: E2B run of fmt + clippy + privacy_dump, push_notifications,
  private_profile, offline_qr, met_connection (log
  `/tmp/claude-1001/s/061222189453/scratchpad/run4.log`). Existing tests that use
  `connection_code_with_profile()["profile_key"]` (private_profile.rs) now get `null` and must
  move to the peer-card key path.

## Next, by dependency (no time estimates, Marco 23 Dec)

1. Make run3 green; write `tests/privacy_qr.rs::code_opens_no_private_profile`; fix tests that
   relied on the QR key.
2. Freeze the shared interfaces for b, c and d in one spec section and one migration
   (delivery token, recipient mailbox, profile-blob verifier, event mailbox, key formats,
   versions). Only then start helpers, one per stage, own worktree, own files:
   b contacts/private profiles (client-core contacts, social.rs), c sealed sender
   (chat.rs, relay, calls.rs, message_requests.rs), d events/posts (events, posts, reminders),
   e recovery key/safety number (crypto, client-core keys). The integrator keeps
   allowlist, guard, dump test, spec and landing order.
3. Genesis approval, commit, push workflow, `ci-submit.sh` to dev; rulesets with
   privacy-guard required (CI chat 617f825f, Marco's yes).
4. Staging with stage-a switches on, attack review by an independent Opus chat,
   performance before/after on E2B, migration test, one Apple run at the end, forced update.
5. One ❓ to Marco for production switch plus deletion of all copies (list in the summary of
   the owner chat: live DB, nightly pg_dumps 14 days, Hetzner backups, snapshot
   socialhub-1-pre-cutover, old socialhub-staging stack until 5 Jan, S3 ciphertext, logs).
   Go/no-go 26 Dec 18:00 Berlin: ship every stage that passes.

## Lockdown mode (Marco, 23 Dec)

Agreed with the lockdown chat (23 Dec): flag `lockdown` in encrypted preferences, always written; core calls `lockdown_set {on, places}` and `lockdown_plan {on}` (each ordinary setting sent separately, spaced, never batched); `met_prompt: Option<bool>` in the peer card (missing = on), added by us at the stage-b format freeze; we write `privacy_dump.rs::lockdown_is_invisible` once they send their main SHA (compare lockdown vs the same settings off by hand). PA-24..PA-27 in the spec: formats for events (d), communities (d) and contacts (b) must allow these. The lockdown chat will contact us about interfaces; agree on them while freezing the shared formats.

## Recovery conflict (Marco's point 5)

Early delete (`relay::early_delete`) already deletes a message only after every recipient
device acked **and** each recipient has a native copy or a backup. The 30-day recovery for
free users is kept by making that backup the user's own encrypted message backup (sealed to the
account master key, stored under the recipient's mailbox with no sender or chat in clear):
the server holds one opaque blob per user, not per-message sender metadata. No real trade-off
known; ask Marco only if the backup size or the free-tier quota turns into one.

## QR open latency (PA-4 trade-off, measured in `connect_timing`)

Without the key in the QR, About me, the private picture and background open once the owner's
card arrives: after the owner's next poll (every 3 s while the app is open), not at the scan.
To keep it instant: on redemption the server sends the owner's devices an opaque wake (no ids,
PA-10 style) so the owner card is published at once; the scanner's open then costs one owner
round trip. To do before staging; re-measure with `connect_timing`.

## 23 Dec, afternoon

- Committed locally: `a7d7d3a2f` guard rails (genesis approval PRIVACY-2bcafeba8c18). Stage a
  staged, waiting for E2B run 11 (`scratchpad/run11.log`); the guard blocked a new column
  (`accounts.connections_reset_revision`), replaced by `active_digest` (nothing stored).
- Shared formats for b, c, d frozen in the spec. Helpers queued with
  `scripts/claude-remote.sh launch` ("Privacy stage b|c|d|e"; worktrees
  `/home/superdev/projects/socialhub-privacy-<stage>` off `a7d7d3a2f`; migration ranges
  0140/0150/0160/0170; allowlist proposals in `privacy/proposals/<stage>.json`, one combined
  approval from Marco).
- Told Marco: before Congress guard rails + stage a (+ e if green by 26 Dec 18:00); b, c, d
  right after. Asked for his yes to make privacy-guard a required check on dev and main.

## Guard gap to fix in the combined approval

`lib.mjs pushFields` reads only `apns::push_each|apns::push|webpush::send*` calls and `Alert`
literals outside the push files; `apns::push_all` (photo_confirmation.rs wake, chat scheduling,
connection_codes.rs `connections_wake`) is not read. Their payloads today hold only `aps`,
`content-available`, `kind` (and `sealed`), all allowlisted, but the guard must see them. Add
`apns::push_all` to the call list together with the stage b–d allowlist growth (needs Marco's
yes: guard file).

## QR open speed (PA-4)

Owner side: web syncs peer cards every 1 s while the QR is shown (`watchScans`); Apple gets a
`connections_sync` background wake on redemption and on a first peer card (server, only with
`privacy_qr_strict`). Scanner side: web polls every 1 s for 15 s after redeeming; Apple gets the
same wake when the owner's first card arrives. Allowed parity difference: web has no silent push.

## QR speed decision pending (asked Marco 23 Dec)

With targeted card calls (`df546159c`) About me opens ~6.6 s after a scan (phone estimate in
`connect_timing`) vs 5.1 s with the key in the QR. Asked Marco: A (keep strict, recommended)
or B (one-time sealed key per code, instant, first user of a photographed code within 25 s
gets the profile). Stage a does not go to staging before his answer.

## Billing (Stripe chat, 23 Dec)

Random per-account references instead of the account id: `billing_refs(account_id, billing_ref,
apple_token, created_at)` (migration 0135 in that chat's branch; ours no longer uses 0135),
commits e21f8164e, 79eec3e83, 6ea3ad673, 0eecc7f0c, 2cf1014d8 (E2B rust-test passed
2cf1014d8d9f). Proposal `privacy/proposals/billing.json` goes into the combined approval.

## 23 Dec, evening: decision B, speed, schema check

- **QR decision B (Marco, 23 Dec)** is built behind `privacy_qr_once`:
  - a one-time key per code, in the QR text only;
  - its sealed copy lives in Dragonfly only, with a TTL, and is handed out once (GETDEL);
  - the first preview uses the code up;
  - the owner gets a contentless push and an in-app notice with Remove and block, which rotates the profile key;
  - lockdown and offline codes fall back to strict.
  - Tests: PA-28..PA-32 (privacy_qr.rs, privacy_dump.rs::owner_is_told_and_can_remove).
  - Remaining risk (recorded in the spec): whoever scans first within the validity time.
- **Speed after a scan (PA-33)**, `connect_timing::scan_shows_the_full_result_fast_on_both_phones`, release build on E2B, sampled mobile round trips (median 120 ms):
  - before: About me opened after about 2.7 s (8.8 s in the debug-build estimate) with the guest setup in the path, plus the GPS wait on iOS;
  - after: scanner median 540 ms / p95 759 ms, owner median 670 ms / p95 894 ms;
  - guest setup (median 0.93 s) now runs while the camera opens.
  - Not yet measured on real iPhones (later, in the one Apple run).
- **Schema check (Marco: no production access).** Tier 1 builds the schema from every migration and compares it with the allowlist. The deploy compares on the server and gets back only match or differs. The daily remote check is removed.
- **Helpers:**
  - b (tree 8b1f121) and d (tree 3b41e5fe, plus the social.rs/spaces.rs hunks) are green and waiting for Marco's combined approval;
  - c is converging on b's mailbox (lands right after b);
  - e is running.
- **Open:**
  - the web notice should show app-wide like Apple (parity defect, apple/README);
  - port the QR to b's v2_contact_invite before b is switched on.
