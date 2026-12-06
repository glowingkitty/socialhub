# Handover: instant chat list, instant send, encrypted receipts (6 Dec 2026)

Marco's three requests in one chat: the chat list opens at once from an encrypted cache, a sent
message is in the chat the moment Send is tapped (Sending… → Sent → Delivered → Read, "Not sent ·
Retry"), and end-to-end encrypted Delivered/Read receipts. Web, iPhone, iPad, Mac and Watch.

## Numbers

- Chat list: sync 2564 ms / 41 requests → 81 ms / 1 request; new device 3172 → 710 ms; cached rows
  drawn at 220 ms on web (docs/specs/chat-list-cache.md).
- Tap to bubble (web, real server and WASM core in E2B, `frontend/tests/real/chat-sending.spec.ts`):
  241 → 14 ms with no added delay, 1826 → 9 ms with 150 ms per request (docs/specs/chat-sending.md).

## Read receipts default: off

Off until a person turns them on; reciprocal one-to-one, one switch per group, Delivered always on.
Why: defaults stick (SOUPS 2025: 47% keep the default; WhatsApp, on by default, 62% on vs
iMessage 26%), the pressure of "seen" falls on the reader (CHI 2017), reciprocity makes "on" a
choice both people made, and a question in every chat adds friction and its own social signal.
Full comparison of Signal, WhatsApp, Telegram, iMessage and Threema with sources:
docs/reports/read-receipts-default.md. Protocol: docs/specs/chat-receipts.md.

## State

- Main `ef0da2d4`, staging `ef0da2d4` (migration 0054_chat_receipts; receipts are in the account
  export and deleted with the account or an emptied chat).
- E2B on `ef0da2d4`: frontend, rust-lint and web-core (chat sending, receipts, chat-list cache)
  passed. Rust workspace: 81 test binaries passed; failing identically on main without this work
  (`01929587`): account_free (422 vs 403 on connection requests), device_enrolment's paired-watch
  test (`chat_messages: 404: unavailable`), and browser.rs in the plain shell sandbox
  (`@playwright/test/index.mjs` not found). Playwright component/flow shards: the same map,
  contacts, posts and circles specs fail on main.
- Fixed here: Retry after a background outbox retry had already delivered the message gave
  `409 idempotency_conflict`; the core now confirms the message that is there
  (group_chats.rs `a_sent_message_keeps_the_apps_id_and_a_retry_never_duplicates_it`).
- TestFlight: the shared Mac queue builds main `01929587`, which contains all Apple parts of this
  work (later commits are server-only for this feature). Apple tests are written, not run (owner
  rule); the kit compiles locally.

## Parity

Same states, texts, rules and retry on web and Apple. Drawn natively: the Default/On/Off segmented
control and the group switch (no allowed exception needed). apple/README.md lists the details.
