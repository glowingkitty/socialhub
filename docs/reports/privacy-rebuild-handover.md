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

## Rollout to production (Marco, 23 Dec, late): open until everything is live and the old data is gone

No fixed go/no-go date any more: each stage goes to production as soon as it meets all conditions
below, without waiting for the others if it works on its own. 26 Dec 18:00 is only the last moment
for new risky changes before Congress. When a stage meets them all, switch it on, update its Learn
more sheet (de + en) in the same release and tell Marco in two lines. If one isn't met, ask him with
one recommendation.

Conditions per stage, each with evidence:
- [ ] every test of the stage green on E2B (and the integrated tree)
- [ ] independent attack review: no open serious finding
- [ ] migration test: no message or account lost
- [ ] speed within the limit: nothing a person does often more than 100 ms (or 10 % above 1 s) slower,
      measured old against new on staging with a slow phone and mobile network (app start, chat list,
      open chat, send/receive, groups of 10 and 50, push to visible, profile, contacts 10/100/500,
      feed with private posts, event page, sign-in on a new device, restore, background battery/data)
- [ ] web and Apple builds that handle the stage are in people's hands
- [ ] fresh backup and a tested way back
- [ ] Learn more sheet updated in the same release (chat 3e67e882 owns the texts; tell it first)

Landing the spec on dev (agreed with the Learn more chat, 24 Dec): its check
(`frontend/tests/unit/learn-more.spec.ts`) hashes single PA rows. Right before `ci-submit`, send
that chat the commit and worktree path; it reviews en and de and returns one commit changing only
`frontend/src/lib/learn-more-reviewed.json`, which goes into the same landing. A row changed after
its review means asking again.

| Stage | Built | Tests | Review | Migration | Speed | Builds out | Live |
|---|---|---|---|---|---|---|---|
| a (sealed push ids, strict and one-time QR, ended connections deleted) | yes | green | open | open | QR scan 0.54 s median (was 2.7 s) | open | no |
| b (contacts, private profiles) | yes | green | open | open | open | open | no |
| c (sealed sender, mailboxes, padding) | yes | green | open | open | open | open | no |
| d (events, communities, private posts) | yes | green | open | open | open | open | no |
| e (recovery key, safety numbers) | yes | green | open | open | open | open | no |

Separate yes, asked actively with a date right after the switch has run cleanly: deleting the old
readable connection data (every copy, including old backups). Until then nobody claims the server
can't know who knows whom, and public text says "built on the same ideas as Signal".

Open gaps found by the Signal comparison (docs/reports/privacy-vs-signal.md), to fix before the
stage they touch goes live:
- Healing after a key theft: chats are MLS groups, and the client never makes a self-update, so a
  new epoch only comes with a member change. Fix: an MLS self-update commit on a schedule (OpenMLS
  `self_update`, e.g. every N messages or each day), so a stolen key stops working soon.
- Group invite links (`group_links.rs`, server and core) still use readable routes that name the
  person joining and the group, with no privacy switch. Fix: link joins through the sealed mailbox
  (stage c) before c goes live.

### 23 Dec night: attack review outcome
Independent review (3 critical, 7 serious, 8 moderate). Fixed on this branch, tests pending the
E2B budget reset: QR every-path single use (S2, mine); old two-person routes refused, ending a
contact deletes the pair's rows (S1, S7, M8); anonymous requests on their own warm connection,
tokens stocked ahead, contact-request identity binding (S3, S4, S5, L3, L5); master rotation at
the recovery-key upgrade, no new password wraps, a write key per profile key (C3, M7, M4).
Speed helper fixed a message-loss bug (out-of-order MLS) and one-by-one reads; local chat history
and batched background backup in progress (the whole backup was re-uploaded per message).
Still open: C1 (web and Apple don't use stages b-e yet: needs client wiring and a forced update),
C2 (old readable data: deletion needs Marco's yes), S6 (approvals not signed), M1, M2, M3, M5, M6
and the stage e residual (old backup + password still yields the identity keys). The web needs a
second API host name for the separate anonymous connection (infra; needs Marco's consent).
Recommendation sent to Marco: stage a before Congress, b-e after Congress.

### 24 Dec early: speed after local history and batched backup
`privacy_speed::privacy_rebuild_is_not_noticeably_slower`, release build on E2B, 12 runs, phone
time = local time + sampled mobile round trips (median 120 ms), old (switches off) vs new (all on):
every frequent flow is within the limit, also with transfer counted (app start 1977 to 116 ms,
open a chat 306 to 1 ms, send and receive 1130 to 290 ms, group of 50 1145 to 356 ms, push to
visible 1291 to 290 ms, contacts 500 246 to 129 ms, feed 249 to 116 ms). Sign-in on a new device
with the recovery key (stage e) 2395 to 1809 ms, restore 511 to 120 ms, idle 12,000 to 1,200
requests an hour. The recipient's backup now runs in the background, batched, and the delivered
item is acked only after it is stored (`privacy_backup.rs`): 1.2 MB for a lone message, 60 KB per
message in a burst of 20. Still to do for the speed condition: the same table on staging with a
real slow phone and mobile network (the E2B figures use sampled round trips), and battery.

### 24 Dec: scheduled MLS self-update (healing), held back
Built and green on E2B in the worktree socialhub-fix-mls (c7407d782, 2fab2203f, f14532410,
c838526cf; PA-38, `privacy_healing.rs`, 4 tests, plus the sealed, backup, routes and chat suites).
Not on this branch yet: the old chat path also refreshes, with every switch off, so it would change
live chats as soon as an app build ships, without a switch. Before merging: put the old-path refresh
behind a switch (or ship it only with stage c), after Congress. Open in it: community channels left
out, signing key not rotated, a member who never sends never heals, a rare fork when a commit races
a chain two or more epochs ahead, 3 past epochs kept open in sealed groups.

### 24 Dec 05:00 UTC: Apple compile and approval, corrected
- The Apple compile has NOT run yet. The first check-only run got no macOS slot within its 360 min
  limit and ended 02:21 UTC (`Apple not started`); its web lane failed on the unapproved
  `scheduled_post_charges` table. Rebased on dev (old tip d39b0cc18) and requested again.
- Both questions to Marco were dropped from the outbox unsent (marked answered at this chat's
  context change). Queued again for 10:00 UTC. The approval code is now PRIVACY-519061737066
  (it replaces ca0dad8efea5): also the web link to github.com, and the guard accepts a new
  `learn-more-reviewed.json` review (en and de) as a sheet update.
- The Learn more check is on dev, so its review commit has to be part of the landing.

### 24 Dec: after the lockdown chat lands (agreed split, its boolean format wins)
- [ ] preferences.rs: drop our `lockdown` key and `{on, places}` check, keep their boolean and
      256-byte padding; `privacy_qr.rs` sets `true`.
- [ ] contact_list.rs `met.at` (stage b): no automatic time while `lockdown_cached()`.
- [ ] `met_prompt` in the cards is false while lockdown is on, own setting untouched, fresh cards
      on every switch; `asks_where_met` calls theirs. Web and Apple prompts then use the peer's value.
- [ ] NotificationService.swift: keep both parts (sealed ids opened, generic lockdown text).
- [ ] `lockdown_is_invisible` (PA-24) on their SHA; it must cover the `message_requests` step too.
- [ ] Generic lockdown text is applied last, after the sealed push ids are opened (whoever lands
      second checks it).

## 25 Dec 12:30 Berlin: stage a waits for one approval. START HERE

Nothing is on dev, main or production. Branch: worktree ../socialhub-privacy-a (stage a only). The
full a-e tree is commit 6ebce93f8 (`refs/devhost/ship/6ebce93f85b1`); keep it, it holds b-e.

**Blocked on Marco:** PRIVACY-7a336975544e, for two columns and one web forward that the email change
on dev (2f8683acf) added. Asked 25 Dec 11:31 Berlin. The allowlist edit is uncommitted in the
worktree; without the approval the web check refuses the candidate, so no Mac run starts either.

**After the approval:** `approval.mjs record RECEIPT`, commit it with the allowlist, submit with
`SOCIALHUB_CI_URGENT=1`, land on dev, send the SHA to the chat "SocialHub release unblock and
TestFlight ship" (it builds TestFlight; cutoff 26 Dec 08:00 Berlin, then it ships without stage a).

**Decided or changed today**
- The app follows the QR switch: `GET /connections` sends `qr_private`; while `privacy_qr_strict` is
  off, codes carry the profile key as before. A device that has not synced yet leaves it out.
- Ending a contact keeps the 1:1 chat (today's apps list chats from the server).
- Connections ended before the switch keep their rows; deleting them needs Marco's own yes.
- Learn more: reviewed for all switches off. Commit 37b98d516 (new Connect text) is held for the
  release that turns `privacy_qr_strict` on. Tell that chat before every switch.

**Open before the first production switch (`privacy_delete_ended`):** result of the switch-over test
and of today's app code against the new server (tests/privacy_ended.rs), speed on staging with a slow
phone and network, a fresh backup with a tested way back, Learn more text, policy text, and the way
to production (deploys go through the Hetzner takeover chat).

**Policy text, held until that switch is live** (docs/legal/privacy-policy.md and its two copies):
- In "What our server keeps", after "Who you are connected with ...": "When you remove or block
  someone, we delete the record of that connection, the request that started it and the keys you
  shared through it. Your chat with them stays until you delete it. A block stays, so that it keeps
  working. Connections that ended before [date of the switch] are still stored as ended."
- In "How long", a new row: "**Ended connections:** the connection record is deleted at once when
  you remove or block someone. Connections that ended before [date] are kept as ended for now."

**Found, not part of stage a:** a block does not stop the blocked person from connecting through the
blocker's current QR code (no block check in `connection_codes.rs` scan and redeem; same on dev).

## 24 Dec 18:00 Berlin: paused until 25 Dec 11:00 (Marco: Claude usage)

**Marco's decisions today**
- Guard change approved: PRIVACY-519061737066 (receipt d3e013456cd0cf05), recorded and committed.
- Rollout is settled, don't ask again (receipt ad3fd9f2c7a8015e): stage a goes live as soon as its
  checks, migration test, backup with way back, Learn more and policy text are proven, before
  Congress if possible. b-e the same way, each when proven, not during Congress if messages could
  get lost. Deleting old readable data still needs its own yes.
- Don't wait for the Mac: land the parts that work with today's apps first.
- He wants it on the iPhone too, ready for 26 Dec (receipt b6702e776b8a1849).

**State of stage a.** Nothing is on dev, main or production. 35 commits on c88808229 plus this note,
rebased on origin/dev at 17:35 UTC without conflicts; guard `--ci` ok.

| Part | Server | Web | iPhone / Mac | Can go live with today's apps? |
|---|---|---|---|---|
| Delete ended contacts (`privacy_delete_ended`) | built | no UI needed | no UI needed | Probably (read from code, NOT tested): today's client rebuilds its list when `active_count` differs. Gap: one contact ended and one added between two syncs keeps a stale row until the next change; the new core closes it (`active_digest`). |
| Delete delivered messages (`chat_relay_early_delete`) | already on dev, not ours | - | - | Check its production state and conditions in docs/specs/chat-history.md |
| Sealed push ids (`privacy_push_sealed`) | built | not affected | needs new build | No: today's build can't open `"r"` v2, so taps lose their chat and calls their id |
| QR shows no private profile (`privacy_qr_strict`) | built | needs new core | needs new build | No: old apps would open About me seconds later (over the speed limit) |
| One-time QR (`privacy_qr_once`) | built | needs new core | needs new build | No: old apps leave no sealed copy, and a second scan of the same code fails |

The web's shared core is the same Rust the apps link, so the gate asks for an Apple run for it too.
Only the server crate, web TypeScript, guard, scripts and docs land without a Mac.

**Proven:** E2B tests of the whole tree green before the two last rebases (not re-run since); speed
on E2B within the limit; Apple run 51597201391 on df627d906: `tier1-prepare` (native dependencies,
the Rust core for Apple) succeeded.
**Not proven:** the Swift apps (iOS, Mac and Watch jobs were cancelled before they started, no
macOS runner in 8 min), today's apps against the new server, migration test, staging speed on a slow
phone, backup and way back, Learn more and policy text (no policy text drafted).

**Mac check in the queue.** Background task of this chat, worktree ../socialhub-privacy-check,
script and logs in /tmp/claude-1001/s/061222189453/scratchpad/ (`apple-loop.sh`, `apple-N.log`).
It resubmits by itself when dev moves, but starts no new try after 05:27 UTC on 25 Dec, and it stops
if this chat's process is closed; then start the script again. The candidate is over the 25-commit
batch limit, so its web lane is refused and the run exits 1 even when Apple is green: read the
Apple jobs, not the exit code. Submitting anything else from this chat replaces this check.

**Shortest path to TestFlight on 26 Dec**
1. Part 1, no Mac: new branch from origin/dev with fcdadbff5, c14a9d948, the server files of
   ae426713b, 67444501b, 98e146ac1, e8b16344f, ed7d7d628 and d07197bd2, and the approval commit.
   No crypto, client-core or web-core changes (the b-e server code needs `socialhub_crypto::pad`).
   Restore `.githooks/pre-commit` handling as its own point: that path alone counts as Apple-relevant.
   In the spec, rows whose test isn't in part 1 may not say `done` (spec-check).
   Test today's client core against the new server with `privacy_delete_ended` on: end, block,
   reconnect, chat again, message still on its way, history on both sides.
2. Learn more chat reviews (en + de) and returns its commit; `scripts/ci-submit.sh`.
3. Part 2, one Apple run: the core, web and Swift commits of stage a only
   (also 9e41b6051, 3894c8047, 1061901a8). Under 25 commits. Merge lockdown first if it is on dev.
4. Part 2 on dev and main, then TestFlight through `mac_testflight_queue.py enqueue --app socialhub`.
   The Mac builds only origin/main.
5. Production: fresh backup and tested way back, migration test, staging speed, Learn more + policy;
   then `privacy_delete_ended`. The push and QR switches only when people have the new build.
   An old iPhone build breaks with sealed pushes, so that one needs a forced update or a
   per-device version check on the server (not built).
Biggest risk: free Macs. Every step before 3 works without one.

**b to e by 26 Dec without risking messages**
- b, c, d: no. Neither web nor the apps use them yet, both need wiring and a forced update, and c
  changes how every message travels. Review findings are open too.
- e, recovery key: no. It rotates the account's master key; a mistake locks people out.
- e, safety numbers: the only realistic candidate. The calculation is local and tested, but it has
  no core call wiring confirmed and no screen on web or iPhone. Only if stage a is finished first.
- MLS self-update: no, it changes live chats without a switch.
