# Community chat moderation handover

Work is on `feat/community-chat-moderation`. The [design](../specs/community-chat-moderation.md) records Marco’s verified 11 December decision. Community channels are ordinary encrypted MLS groups linked to the preserved Communities ID. A public save grants no channel access. The owner-only API and `socialhub community-channel-create` provision channels for an existing owner. Ownership claims for imported listings are separate.

Web and Apple collapse the channels into one row, show the combined unread count, and use the existing chat UI for each channel. The server persists the community policy and enforces a rolling limit across all of its channels and sender devices. `community_quorum.rs` implements account-level random reviewer selection and the approved voting rules. This logic has no live authority until the delivery service authenticates and persists reviewers and verdicts.

## Remaining work before release

1. Bind native reviewer eligibility to authenticated app/device proof and channel membership. The photo flow in `photo_app_attest.rs` verifies a purpose-specific assertion. Reuse its validated primitives only after binding the new purpose to the moderation payload. Provide a verifier path for supported native clients and define how unsupported versions continue local screening without server verdict authority.
2. Persist the message revision, selected accounts, deadline, and immutable authenticated votes. Implement quarantine, a 24-hour review transition, replay-safe delivery after release, and moderation tombstones. Cover previews, attachment access, live relay cursors, history transfer and restore. Verify the moderator and member quorums with adversarial account and device cases.
3. Run the native offline classifier before recipient output and implement the E2E evidence inbox, silent delivery block, MLS removals, fresh archive epochs, and rejoin on unban. Add the admin policy controls, review list, ban evidence, unban and weekly digest on web and Apple.
4. Exercise the completed behavior through the real stack and the native simulator, then register the verified revision on `origin/main` for the shared TestFlight batch.
