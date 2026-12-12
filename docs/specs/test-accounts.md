# Test accounts on shared servers

Owner rule, 5 Dec 2026: staging holds only real people's accounts plus the listed permanent test
accounts. Test runs clean up after themselves.

## Marking

An account is a test account (`accounts.synthetic`) when it is created with:

- the header `X-SocialHub-Test-Account: <secret>` (guest registration and signup), where
  `<secret>` is the server's `SOCIALHUB_TEST_ACCOUNT_SECRET` (compared in constant time).
  Development and E2B servers also accept `1`. Anything else is ignored (owner, 6 Dec 2026):
  the header used to work for anyone, so any client could mint hidden accounts that erased
  themselves, with their strikes and reports, a day later. Clients send it when:
  - web: `localStorage["socialhub-test-account"]` holds the value before the app starts
    (`markTestAccounts(context)` in `frontend/scripts/staging-test-accounts.mjs`, which uses
    `SOCIALHUB_TEST_ACCOUNT_SECRET` from the environment, else `1`);
  - Apple app and CLI (shared Rust transport): `SOCIALHUB_TEST_ACCOUNT=<value>` in the
    environment (`LiveGuestUITests` passes the runner's `SOCIALHUB_TEST_ACCOUNT_SECRET`, set with
    `TEST_RUNNER_SOCIALHUB_TEST_ACCOUNT_SECRET` for xcodebuild, else `1`);
  - direct API calls: `TEST_ACCOUNT_HEADERS` from the same module;
- outside development, an example.test/.org/.com address (reserved domains that receive no
  code, so nobody can sign up with one by accident). `socialhub-check-…` and `…socialhub-smoke-…`
  addresses at real domains need the header: an address alone no longer makes a self-erasing
  account;
- an address in `crates/socialhub-server/permanent-test-accounts.txt`.

Requests with the honoured secret are also not counted in the per-address signup limit
([rate limits](rate-limits.md)).

### The secret

- Staging: Vault KV `kv/data/socialhub/staging`, key `test_account_secret` (at least 32 visible
  ASCII characters, for example `openssl rand -hex 32`, written into Vault without echoing it).
  `scripts/staging.sh` passes it to the server as `SOCIALHUB_TEST_ACCOUNT_SECRET`; the server
  refuses to start with a shorter one, and without one it honours no header.
- Test runs on the dev server read it without printing it:
  `export SOCIALHUB_TEST_ACCOUNT_SECRET="$(scripts/staging-test-accounts.sh secret)"` (the script
  refuses to write to a terminal). Never log, commit or paste it.
- E2B and development servers need none (`1` works there).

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

### Two-device call pair

`call-device-a@example.org` and `call-device-b@example.org` (owner, 12 Dec 2026): connected to each
other, plan Plus, password only (no second step), hidden, `expires_at` = creation + 21 days. Made
with `docker exec -e SOCIALHUB_CALL_PAIR_PASSWORD=… socialhub-staging-server-1 staging_call_pair
seed|reset|expires` (the password lives in the operator's private env file, never in git). Used by
`apple/scripts/device-call-pair.sh` on the build Mac: a real call between a cabled iPhone or iPad
and another device or the Mac app (`LiveCallPairUITests`). No chat is seeded: the calling device
starts it after both signed in.

### TestFlight review demo accounts

`testflight-review@…` (the App Review login: email and password, second step **off**) and
`testflight-demo@…` (its pre-connected contact "Jamie Demo" with a profile, a public post,
two "met" posts including an original generated illustration, a 1:1 chat and the small group
"Sunday Walk"). Both are listed above (hidden, never swept) and carry `accounts.expires_at` =
creation + 21 days: the worker's maintenance pass erases them then
(`test_accounts::expire_demo_accounts`, also outside the 24-hour sweep). Recreate them with
`scripts/staging-review-fixture.sh reset` (password from `SOCIALHUB_APP_REVIEW_PASSWORD` in the
host's staging env, never in git); `staging_review_fixture expires` prints the dates. The
earlier two-secret review accounts (`appreview@…`) are erased by `seed`/`reset`.

Development and E2B servers flag nothing by address and do not sweep, so the real-backend tests
still see each other.
