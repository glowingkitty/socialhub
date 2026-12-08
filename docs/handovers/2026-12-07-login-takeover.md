# Login rework handover

Continue in `/home/superdev/projects/socialhub-auth2fa`, on `auth-2fa`. The main checkout has unrelated work. The original implementation and handover from the Claude chat are in this same worktree. The original local note is `.local/handover-auth-2fa.md`. The continuation, commands, and logs are under `.local/login-takeover/`.

## Delivered

- Login, the email or authenticator second step, passkey PRF, recovery setup and reminders, and the settings flow use the shared Rust core across the browser and Apple clients.
- Older accounts use a one-time migration with their existing factor. The normal password endpoint gives older and unknown accounts the same response. The verified passkey count comes from the server. Password-only login does not itself grant a recent factor confirmation.
- Staging serves server and web revision `1918140b4e03`. Old review fixtures were erased and their replacement login and demo contact expire on 28 December 2026 UTC. The review password lives in the owner-only staging env. The deploy and fixture verification passed, including login, the demo contact, posts, photo upload, both chats, events, and spaces.
- Phone and desktop browser recordings passed on staging. The direct chat is shown as `review_contact`. The group is Sunday Walk. Proof and captions are under `frontend/test-results/discord-proof/staging-review` and `frontend/test-results/discord-proof/account-protection`. Reviewed frames and web references for the Apple screens are under `.local/login-takeover/`.
- The shared TestFlight request is registered for `1918140b4e03`. Build `202612072339` was already running at revision `ac33cbee807a`, which contains the runtime revision. Subsequent commits affect tests and release instructions. The latest published Simulator test revision is `4b00c91d`.

## Verification

- `E2B frontend passed 1918140b4e03 2m11s`
- `E2B rust-test passed 1726a918b8ff 7m07s` (8 tests)
- `E2B web-core passed 1726a918b8ff 14m24s` (7 focused browser tests)
- `E2B web-core passed ac33cbee807a 13m24s` (2 security tests, including the corrected remote sign-out observation)
- `E2B web-core failed(1) 45e3724aff43 16m16s`. Four tab cases fail on base on the same missing Sign up button. Two tab cases pass.
- Local Swift kit and kit tests compiled, and Rust formatting and web checks passed.

## Completion

The iPhone 17 Simulator passed the targeted staging review sign-in test with zero failures.
It entered the account without an email or authenticator code and showed the seeded contact
and group. The iOS Simulator app and test bundle compiled from the matching TestFlight core.
The named screenshot and the recording of the signed-in state are under
`.local/login-takeover/iphone-review/`. The staging web and native screenshots show the same
two seeded conversations. The native recording begins after the password field closes.

TestFlight processed SocialHub 0.2.0 build `202612072339` for iOS and macOS. Its revision
`ac33cbee807a` includes the staged login runtime. The encrypted reviewer PDF and proof were
sent to Discord, and the PDF password was confirmed in a separate message. The staging
reviewer and demo contact expire on 28 December 2026 UTC.
