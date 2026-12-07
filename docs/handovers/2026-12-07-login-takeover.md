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

## Remaining

The iPhone Simulator smoke test is the outstanding condition before credential delivery. `scripts/job.sh status login-apple-simulator-build-1918140b` and `scripts/job.sh status login-apple-simulator-check-1918140b` show the persistent jobs. They are queued behind the shared TestFlight job and use the same Xcode lock. The first Simulator build needed a watchOS Simulator slice because the iOS app embeds the Watch app. The queued job can reuse the completed TestFlight XCFramework when its Rust inputs match and otherwise builds both slices. The check builds the latest published test in the isolated Mac checkout, signs in to staging, and starts recording only after the password field is gone.

The job prints `REVIEW_EVIDENCE_DIR`. Copy the named reviewer screenshot and the post-login MP4 from that directory using the existing Mac SSH config. Review them before sharing. Leave the staging fixtures in place. The staging browser and fixture checks have already passed.

The encrypted reviewer PDF and its separate password file are prepared under `.local/login-takeover/` with mode 600. Never print the credentials. After the Simulator check passes, attach the verified PDF, screenshots and short recordings to the completion notification using `scripts/discord-notify.sh done`. Send the PDF password in a separate message via `scripts/discord-notify.sh pdf-password` on stdin. The credentials have not been sent. App Store Connect instructions are in `docs/release/testflight-external.md`.
