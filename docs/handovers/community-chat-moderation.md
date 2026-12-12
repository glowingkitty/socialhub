# Community chat moderation handover

The first increment originated on `feat/community-chat-moderation`. Marco approved merging and releasing that increment independently of live moderation. The [design](../specs/community-chat-moderation.md) records Marco’s verified 11 December decision. Community channels are ordinary encrypted MLS groups linked to the preserved Communities ID. A public save grants no channel access. The owner-only API and `socialhub community-channel-create` provision channels for an existing owner. Ownership claims for imported listings are separate.

Web and Apple collapse the channels into one row, show the combined unread count, and use the existing chat UI for each channel. The server persists the community policy and enforces a rolling limit across all of its channels and sender devices. `community_quorum.rs` implements account-level random reviewer selection and the approved voting rules. This logic has no live authority until the delivery service authenticates and persists reviewers and verdicts.

## Remaining work before releasing live moderation

1. Bind native reviewer eligibility to authenticated app/device proof and channel membership. The photo flow in `photo_app_attest.rs` verifies a purpose-specific assertion. Reuse its validated primitives only after binding the new purpose to the moderation payload. Provide a verifier path for supported native clients and define how unsupported versions continue local screening without server verdict authority.
2. Persist the message revision, selected accounts, deadline, and immutable authenticated votes. Implement quarantine, a 24-hour review transition, replay-safe delivery after release, and moderation tombstones. Cover previews, attachment access, live relay cursors, history transfer and restore. Verify the moderator and member quorums with adversarial account and device cases.
3. Community removal and bans already rotate every channel through the MLS removal flow, with fresh archive epochs and no grants for the removed account ([membership](../specs/community-spaces-and-membership.md#channels-and-mls)). Live moderation still needs the following. Run the native offline classifier before recipient output and implement the E2E evidence inbox, silent delivery block, MLS removals, fresh archive epochs, and rejoin on unban. Add the admin policy controls, review list, ban evidence, unban and weekly digest on web and Apple.
4. Exercise the completed behavior through the real stack and the native simulator, then register the verified revision on `origin/main` for the shared TestFlight batch.

## Verification

- `E2B playwright passed bf7908f5e94f 1m29s` — collapsed and expanded disclosure, keyboard, and phone and laptop layout.
- `E2B shell passed bf7908f5e94f 3m22s` — private membership, metadata projection, owner-only policy updates, and rate enforcement across channels.
- `E2B shell passed f5b6a605ea22 1m44s` — seven reviewer selection and quorum cases.
- `E2B web-core passed 9fa4b75acba2 14m39s` — real encrypted channel navigation on phone and laptop.
- `E2B shell passed 181d635d3c19 1m27s` — recorded the component disclosure with readable captions. Reviewed browser recordings are kept privately under `.local/proof/`.
- The Apple Foundation kit compiled. The simulator tests and screenshots are written and await the native run. TestFlight for the channel navigation increment can run independently of the live moderation work.
