# Group chats

Status: implemented 29 Nov 2026 (server, shared Rust core, WASM web build, web UI, Apple app).
Owner request of 28 Nov 2026 (voice call): "I can't create group chats in Chats." Group chats were
already part of v1 ([product](product.md), [architecture](architecture.md)) and the server, the
core and the CLI (`chat new`, `chat add-member`, `chat remove-member`) already ran multi-member
MLS conversations; this adds what was missing: creating groups from the app, admins, leaving,
an encrypted name and photo, multi-device catch-up, the UI on web and Apple, and limits.

Code: `crates/socialhub-server/src/chat.rs` (routes, rules), migration
`0025_group_chats.sql`, `crates/socialhub-client-core/src/groups.rs` (all group operations),
`crates/socialhub-crypto/src/mls.rs` (multi-device add, empty commit), web
`frontend/src/lib/group-chats.ts`, `NewGroupDialog.tsx`, `GroupInfo.tsx`, Apple
`GroupChats.swift`, `NewGroupView.swift`, `GroupInfoView.swift`. Tests:
`crates/socialhub-server/tests/group_chats.rs` (both MLS adapters),
`frontend/tests/flows/group-chats.spec.ts` (demo), `frontend/tests/real/group-chats.spec.ts`
(three browsers against the real server).

## What people can do

- **Create** (accounts; the demo too): Chats → plus (or "Start a conversation") → **New group**.
  First the name (required, up to 60 characters) and an optional photo, then **Invite people**:
  the 4 people you most recently chatted with and a search for others you have met and close
  friends (name, private name or username), or **Skip** to start the group with only you
  (Marco, 5 Dec 2026). No new top-level UI. Admins find **Invite people** (link, QR, join
  requests) at the top of the group's chat ([group invite links](group-invite-links.md)).
- **The plus chooser** ("Say hello to someone", Marco, 6 Dec 2026; web, iOS/iPadOS/macOS and Watch
  alike): **New group** on top, then a search (name or username) and only real people you're
  connected with, never demo filler (the pure demo shows its connected sample people). People you
  haven't chatted with yet, or not in the last 14 days (direct chat), come first, the newest
  connection first (the core's `connected_at`; demo: the meeting date; undated after dated, then
  by name); people you chat with regularly go last, the least recently chatted first. One rule:
  `frontend/src/lib/chat-candidates.ts` and `SocialHubKit/ChatCandidates.swift` (same vectors).
- **Group info** (tap the group's name in the chat): photo, name, members with "Admin" /
  "Creator · admin", **Mute** (the chat list's mute choices), **Leave group**. Admins also
  **Rename**, **Add/Change/Remove photo**, **Add people**, **Remove** someone, **Make admin** /
  **Remove as admin**. The creator always stays an admin and cannot be removed.
- **System lines** in the chat for created, added, removed, left, renamed, photo changed or
  removed, and role changes ("Lena made Noah an admin").
- **List and filters**: groups show their photo or a generated avatar (initials of the name on a
  gradient, original and media-off safe) and their name; the **Groups** filter, unread, the
  **unanswered** highlight and reply reminders, and in-app banners ("Lena in Supper club") work
  as for one-to-one chats. Muted chats show no banner.
- **Guests** (account-free devices) join groups they are added to and **send text only** (no
  attachments, as decided for guests). **Creating groups is for accounts** (choice: simpler and
  it keeps the anti-spam rule that guests talk only to people met in person; the admin who adds a
  guest vouches for them). Every group has at most 20 members, guests included (Marco, 5 Dec 2026; guests
  stay text-only; [group invite links](group-invite-links.md)).

## Profiles from a group

Marco, 6 Dec 2026. In a group chat, tapping another person's **name or photo** on their message
opens their profile in the regular profile page (Group info → a member does the same).

- **What you see** follows the usual privacy rules: the private profile only when you're
  connected and they shared it with you; otherwise their public profile.
- **Guests** get a guest card instead: their name in the group, a placeholder picture (the
  generated avatar), a "Guest" tag and "joined without an account"; no posts, events, share or
  "We've met".
- **Message**: connections and people you've had a chat with open the existing chat. People you
  haven't met get a message request ([message requests](message-requests.md)). With a **guest**
  you share a group with (or, as a guest, with someone in your group) a one-to-one chat opens
  right away: being in the same group vouches for the pair, as the admin who added them or the
  invite link did for the group. The server checks that both are active members of a common
  group (`check_new_members`); without one, a guest still needs an in-person connection.
- **Block** (with the usual confirmation) and **Report** (a profile report) are on every profile
  of someone else.

Code: web `MessageBubble.tsx` (`onAuthor`), `ChatsPage.tsx` (`openPersonProfile`), `ProfilePage.tsx`
(guest card, Block · Report); server `chat.rs` (shared-group vouch); Apple `ChatScreen.swift`,
`ProfileScreen`. Tests: `frontend/tests/flows/group-profiles.spec.ts`,
`frontend/tests/real/group-profiles.spec.ts`, `crates/socialhub-server/tests/group_links.rs`.

## Encryption and membership (chosen behaviour)

Each group is one MLS group (OpenMLS or mls-rs, the same adapters as one-to-one chats; the device
keeps one MLS member per device, identity `account:device`).

- **Every add and every removal is an MLS commit with a fresh archive epoch.** The epoch's archive
  key (an MLS exporter secret) is granted only to the accounts that are members *after* the
  change. So a **removed member cannot read anything sent afterwards** (no MLS leaf, no grant, and
  the server no longer delivers to them), and a **new member cannot read anything sent before
  they joined** (no grant for earlier epochs, not in the MLS group then). The new member sees
  messages from when they join: stated in the "Add people" screen.
- **Leaving**: the leaver sends a "left" line, then `POST /chats/{id}/leave`. The server stops
  delivering to them at once and marks them `pending_removal`. Before anyone sends again, the
  next remaining member's device commits the removal with a fresh epoch (the server refuses new
  messages with `409 pending_group_removal` until then), so nothing new is encrypted to the
  leaver's devices. A group without an active admin after a leave gets one: the member who
  joined first.
- **Multi-device**: creating or adding a person adds every device of theirs that has published
  a key package (one MLS commit, one welcome per device). A member's newer device is added by
  one of that member's own devices when it opens the group (`maintain_group`), or by an admin
  re-adding the person; until then the new device shows "This device is being added to the
  group". Older messages within the 30-day retention reach a new device through the account's
  archive grants (offline catch-up); devices that were offline sync by sequence on return.
- **Name and photo**: a record `{name, photo, updated_by, version}` signed by the admin who set it,
  sealed with the current epoch's archive key (`purpose: chat-group-info`) and re-sealed,
  unchanged, with every new epoch (the commit carries it; the server refuses a group commit
  without it). Removed members therefore cannot read later renames. Clients accept a record only
  if its signer is not a current non-admin member; demoting the signer or the signer leaving
  makes an admin re-sign it.
- **Photo** (owner decision of 12 Dec 2026): checked for nudity **on the admin's device only**
  (the Desert Ant Moderator, as for the private background), registered as two SHA-256 digests
  (`POST /images/private-check {kind:"group"}`, App Attest proof from the Apple apps, purpose
  `socialhub-group-photo-v1`), then encrypted on the device as two media objects (purpose
  `group`, readable by current members) whose keys are only inside the sealed record. Members
  verify the bytes against the check's digests. No server-side model, guidelines check, CSAM
  scan or AI label (nothing on the server can see it); `POST /images/check` refuses kind `group`
  before decoding. A refused photo creates no group. Ops `group_create` / `group_photo_set` take
  `evidence`; the bytes are used as the apps prepared them (re-encoded from pixels).
- **Name check**: `POST /chats/group-name/check` runs the guidelines model (Jev; mock in tests)
  on the name. The name passes through the server once over TLS for this check and is neither
  stored nor logged; only a rate-limit counter is kept. Everything else about the name is
  end-to-end encrypted.

## What the server sees (minimised)

| Data | Why |
|---|---|
| Opaque group id, `kind = group`, creator | routing, the rules below |
| Active members, admins, when each joined, who left and still awaits removal | delivery, authorising adds/removals/renames |
| Sizes, times, sequence numbers of messages, commits and welcomes; device ids of welcomes | delivery and ordering (as for one-to-one chats) |
| Sealed name/photo record and its version; the photo's media object ids | storage only; ciphertext |
| Image check outcome and SHA-256 of the photo variants | to let members verify the photo |

Never: the name (except the transient check), the photo, any message or system line.

## API

| Request | Who |
|---|---|
| `POST /chats {id, adapter, members, kind: "group"}` | accounts; counts against `groups` |
| `GET /chats/{id}` → `kind, info, info_version, admins, pending_removals, members` | members |
| `POST /chats/{id}/messages` with `add_member` / `remove_member` and `info` | admins; any member for a device of an existing member or a leaver's removal |
| `PUT /chats/{id}/info {expected_version, info, photo_objects}` | admins; `info.epoch_id` = current epoch |
| `PUT /chats/{id}/members/{account}/role {role}` | admins; the creator stays admin |
| `POST /chats/{id}/leave` | members |
| `POST /chats/group-name/check {name}` | accounts |

Account deletion: a group with other members stays; the first-joined admin (else member)
becomes its creator. One-to-one chats close as before.

## Limits (`crates/socialhub-server/src/limits.rs`, see [rate limits](rate-limits.md))

- `group_members_by_plan` (Guest and Plus, off): `{guest: 5, paid: 50}`. The size then follows the plan of
  whoever started the group; guests may start one. When a plan ends nobody is removed, the group only
  can't grow.
- `group_members`: 20 per chat, you and guests included (Marco, 5 Dec 2026; one config value).
  At the cap: 409 `group_full`, shown as "Group is full (20/20)" ([group invite links](group-invite-links.md)).
  A group can start with only its creator.
- `groups` (accounts): 3 per minute, 10 per hour, 20 per day. Guests, only with
  `group_members_by_plan`: 2, 5 and 10; without it they can't start any. Their groups have no photo.
- `group_checks` (name checks): 10 per minute, 60 per hour, 200 per day. Guests: 5, 20 and 40.
- Messages count like other chat messages (system lines too); MLS commits and welcomes don't.

## Not in v1

Member-visible "seen by", @mentions, per-member nicknames, group
descriptions, admin-only posting, moving history to new members.
