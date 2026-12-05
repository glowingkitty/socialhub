# Handover: group invite links + Marco's group corrections (5 Dec 2026)

Spec: [group invite links](../specs/group-invite-links.md) (design, safety, trade-offs, size
decision, limits, API); [group chats](../specs/group-chats.md); [rate limits](../specs/rate-limits.md).

## What's done
- **Invite links**: `<web>/g/<token>#k=<secret>`. The server keeps only the token hash and a
  sealed preview. A member's device checks each join request against the secret and adds the
  person with a fresh MLS epoch, so joiners don't see earlier history. Guests join with a name and
  the terms, and are text-only.
- **Marco's corrections**:
  - New group asks the name first, then Invite people (4 recent chats, search, Skip, so a group
    can start with only you).
  - "Invite people" sits at the top of a group's chat, with the join requests (Accept / Decline).
  - "Approve each person who joins" is the default. "Anyone with the link can join" is the other
    choice.
  - One size for every group: 20 members, guests included (`limits.group_members`). The cap shows
    as "Group is full (20/20)".
  - Apple New group: a dark scrim instead of the light backdrop, and the floating + is hidden
    under dialogs.
- Server/core: migrations `0042`, `0045`; `group_links.rs` (server and core); web-core ops
  `group_link*`.
- Web: `NewGroupDialog`, `GroupChatTop`, `GroupInviteLink` (+ `GroupInviteDialog`), `GroupJoinSheet`
  / `GroupJoinPanel`, `real.ts` (join requests kept per chat so group refreshes don't drop them).
- Apple: `NewGroupView` (GroupViews.swift), `GroupChatTop.swift`, `GroupInviteLinkView.swift`,
  `GroupJoinSheet.swift`, kit `GroupChats` / `GroupInvites` / `LiveGroupLinks`.

## Evidence
- `E2B shell passed c52058778e56` (Rust: group_links, group_chats, account_free)
- `E2B frontend passed 04479e04fef4`
- `E2B playwright passed 04479e04fef4` (28 demo group tests, phone + laptop)
- `E2B web-core passed 8ec4891f2dc2` (real backend: invite links with 4 browsers, group chats,
  chat files, stickers)
- The full web-core suite at 04479e04 had 22 failures. Most are in specs this work doesn't touch:
  another chat's run at d63fb50c, before these changes, failed 21 tests in guest-preview, tabs,
  connected, demo-filler and others. The 2 that were this work's are fixed (see the run above).
- Staging: server and web at 8ec4891f, migrations up to 0045. Three fresh browser contexts showed
  that a link drops its key from the address bar, never sends it, and explains a dead link.

## Open
- A signed-in check on staging needs Marco: staging has no readable test mailbox, so a script
  can't sign up fresh accounts there.
- Apple: the app compiles only on the Mac (TestFlight). The kit tests and XCUITests are written
  but unrun (owner rule). There are no simulator screenshots yet; they need the Mac reachable
  over Tailscale.
- Parity differences (all allowed): the system sheet for "Invite people" on Apple versus a modal
  on the web (6), haptics on Accept/Decline (2), the share sheet (5).
