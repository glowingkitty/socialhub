# Test accounts on shared servers

Owner rule, 5 Dec 2026: staging holds only real people's accounts plus the listed permanent test
accounts. Test runs clean up after themselves.

## Marking

An account is a test account (`accounts.synthetic`) when it is created with:

- the header `X-SocialHub-Test-Account: 1` (guest registration and signup). Clients send it when:
  - web: `localStorage["socialhub-test-account"] = "1"` before the app starts
    (`markTestAccounts(context)` in `frontend/scripts/staging-test-accounts.mjs`);
  - Apple app and CLI (shared Rust transport): `SOCIALHUB_TEST_ACCOUNT=1` in the environment
    (`LiveGuestUITests` sets it);
  - direct API calls: `TEST_ACCOUNT_HEADERS` from the same module;
- a test address outside development: `socialhub-check-…`, `…socialhub-smoke-…`, or an
  example.test/.org/.com domain;
- an address in `crates/socialhub-server/permanent-test-accounts.txt`.

Test accounts never show to real people: People directory, directory profiles, user search,
guest preview, public posts, replies, media and events. Other test accounts still see them.

## Cleanup

- **Teardown.** Every run or script that creates staging accounts erases them when it ends, also
  on failure: `scripts/staging-test-accounts.sh erase EMAIL_OR_ID…` from a `trap … EXIT`, or
  `trackTestAccount(…)` in Node (erases on exit, Ctrl-C and uncaught errors).
- **Daily sweep.** Outside development the worker erases test accounts older than 24 hours
  (`test_accounts::sweep`, 20 per maintenance pass). By hand:
  `scripts/staging-test-accounts.sh sweep [--dry-run] [--older-than-hours N]`.
- Erasure is the full "Delete account" erasure: account, profile, pictures, posts, media
  objects, chats, connections, requests and keys.
- `erase-test-account` takes a test address or the id of a flagged test account and refuses
  anything else, including the permanent test accounts.

## Permanent test accounts

Listed in one place, `crates/socialhub-server/permanent-test-accounts.txt` (addresses only, never
credentials). They are always flagged, so always hidden, and never erased by the sweep or by
`erase-test-account`. Currently: the real-device posting check account (`ipaddevicecheck`).

Development and E2B servers flag nothing by address and do not sweep, so the real-backend tests
still see each other.
