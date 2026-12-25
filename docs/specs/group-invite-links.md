# Group invite links

Owner request: Marco, 5 Dec 2026. Web first, then Apple (iPhone, iPad, Mac); parity. Corrections
the same day (combined here): the New group flow asks the name first, then "Invite people";
"Invite people" sits at the top of a group's chat; **"Approve each person who joins" is the
default**; and every group has at most **20 members**.

People join a group chat through a link or its QR code, **without an account**, and the group
stays end-to-end encrypted. Builds on [group chats](group-chats.md) (MLS, admins, limits), the
guest identity and its name sheet ([account-free](account-free.md)), and the key-in-the-fragment
pattern of share links ([posting](posting.md)) and [invite links](invite-links.md).

Code: server `crates/socialhub-server/src/group_links.rs` (+ `chat.rs` join checks), migration
`0042_group_invite_links.sql` and `0045_group_link_approval.sql`, limits in `limits.rs` (`group_links`); core
`crates/socialhub-client-core/src/group_links.rs` (+ `groups.rs`: the sealed record carries the
link, `maintain_group` handles join requests); ops in `crates/socialhub-web-core/src/lib.rs`
(`group_link*`, also used by the Apple bridge). Web: `lib/group-invite.ts`,
`GroupInviteLink.tsx` (inside `GroupInfo.tsx`, and as "Invite people" from `GroupChatTop.tsx` at
the top of the chat), `GroupJoinSheet.tsx` + `GroupJoinPanel.tsx`, `NewGroupDialog.tsx`.
Apple: `GroupInviteLinkView.swift`, `GroupJoinSheet.swift`. Tests:
`crates/socialhub-server/tests/group_links.rs`, `frontend/tests/flows/group-invite-links.spec.ts`
(demo), `frontend/tests/real/group-invite-links.spec.ts` (real server, four browsers).

## Flow

- **New group**: the group's name first (required; "Give the group a name.") with an optional
  photo, then **Invite people**: the 4 people you most recently chatted with (from the chats on
  this device, newest first; filled up from your other people when there are fewer) and a search
  for everyone else. The refined design says under each name how you know them (Close friend or
  Met; approved board `S4PhInvite`), only on your own screen; the earlier sheet has no such label. **Skip** creates a group with only you;
  people join later by link.
- **At the top of a group's chat** admins see **Invite people** ("Share a link or QR code ·
  N/20 members") which opens the link view below, and the people asking to join: "Anna wants to
  join via invite link" with **Accept** and **Decline**.
- **Admins**: "Invite people" (top of the chat) or Group info → "Invite via link" shows the link and its QR code, Share link (share
  sheet, else copy) and Copy link, "Expires in N days · M people joined (of max)", three choices
  ("Who can join": **Approve each person who joins** (default) or Anyone with the link can join;
  "Link works for": 1 day, 7 days, **30 days** (default; owner, 6 Dec 2026), Never; "People who can join": no
  limit, 10, 25, 50, 100), **Reset link** (a new link; the old one stops at once) and **Turn off
  link** (stops at once; "Make invite link" starts again). Both ask for confirmation.
- **Opening the link** (web or app, `/g/*` is a universal link): the group's chat, blurred, with
  a sheet that slides up: photo, name, member count, "end-to-end encrypted", "Join group".
  Without an identity on the device the same sheet asks for the private name and acceptance of
  the Terms of Use and Privacy Policy (as for scan-to-chat). Accounts and existing guests just tap
  Join. With approval on, the sheet says "An admin approves each person who joins." and, after
  Join, "Waiting for an admin to accept you…"; a declined request says so. Otherwise, while a
  member's device adds them: "Waiting for a member's device to add you…". Then the sheet slides
  away and the chat opens. A full group shows "Group is full (20/20)" and Join is disabled. Someone already in the group goes straight to the chat.
- Members see "Anna joined via invite link" (an end-to-end encrypted system line the joiner
  sends once; it also carries the private name so people who aren't connected see a name).
- **Guests** are text-only as everywhere: text, stickers they own and calls; no photos, videos,
  voice messages or files (the attach and microphone buttons say "Create a free account to send
  photos and files"). Accounts send media as usual.
- A link that doesn't work says why: expired ("Ask an admin of the group for a new one"), reset
  or turned off, its join limit reached, the group full, or removed by an admin.
- Admins remove people as before; someone removed by an admin can't come back through the link.
  Moderation and reports work as in other groups.

## Design: add on request by a member's device

`<web>/g/<token>#k=<secret>`: both are 32 random bytes, base64url.

- **token** names the group's current link. The server stores only `SHA-256(token)`, with the
  link's version, expiry, join limit and count.
- **secret** S is in the fragment, which browsers never send to a server. The app strips it from
  the address bar at once (and sets `no-referrer`). Members keep S in the group's signed, sealed
  record (`invite: {version, token, key}`), which only members decrypt and which is re-sealed for
  every MLS epoch; any admin's device can show the link again.
- **Preview**: `{conversation_id, name, photo (≤48 KiB thumbnail)}` sealed with S
  (XChaCha20-Poly1305). The server hands it out for a valid token and can't read it. The opener
  checks that it names the same group the server says.
- **Join request**: the joiner signs `{purpose: "group-link-join", request_id, conversation_id,
  link_version, account_id, proof}` with its identity key, where `proof` = AEAD(S, context
  `{conversation_id, link_version, account_id, signing_public_key}`). The proof shows knowledge of
  S, bound to this identity and group. The server can neither check nor forge it.
- **Approval** (default): the request also carries `intro`, the joiner's private name sealed
  with S, so admins see who asks without the server learning the name. An admin's device lists
  the requests (each checked as below; bad ones are refused), and Accept marks the request
  approved (`POST /chats/{id}/join-requests/{rid}/approve`, admins only) and adds the person at
  once; Decline sets it `declined`. Members' devices add only approved requests; the server
  refuses to lease an unapproved one (409 `join_request_not_approved`).
- **Adding**: a member's device (any member, polled from the chat list) leases the request (45 s,
  so two devices don't both add), checks the signature and the proof with S, claims the joiner's
  key packages and makes the usual MLS commit (`add_member` with `join_request`) with a fresh
  epoch. A bad proof is refused (`invalid_proof`). The server only checks that an open request
  exists for that account; it can't add anyone by itself.

**Why this design**: the alternative was the server adding the joiner (an "external commit" with
group state the server holds: the server could add itself or anyone, breaking end-to-end
encryption). Asking a member's device to check a secret the server never sees keeps the server
out of the group. On top of that, Marco chose admin approval as the default (5 Dec 2026): a
leaked link then admits no one by itself; "Anyone with the link can join" turns it off for
groups that want one-tap joining.

**Trade-offs**: joining waits for an admin (approval) or until some member's device is online
(usually seconds in an active group; the sheet says which). With open joining, anyone holding the
link can join, as with every invite link: admins limit that with approval, expiry, a join limit,
reset and turn-off, and can remove people. The server
learns that an account asked to join a group (like any membership) but not the group's name,
photo or messages.

**Why it's safe**:
- The server never sees S: not in requests (the fragment isn't sent), not in the preview
  (sealed), not in the proof (an AEAD output). The real-backend test records every request of
  four browsers and checks that S, the group name, the names and the messages never appear.
- A forged request (wrong S, someone else's identity, an old link version) fails the member's
  check and is refused; the server test sends one.
- Reset bumps the version: old tokens stop at the server at once and old proofs no longer match.
- New joiners get a fresh epoch and no earlier keys: they can't read messages from before they
  joined (as for every group add).

## Group size (decision)

Marco, 5 Dec 2026: **every group has at most 20 members, you included, guests included**
(`limits.group_members`, one config value; it replaces the earlier 100 and the separate 5-member
rule for groups with a guest). Guests stay text-only, can't create groups and keep their message
limits; admins can remove them, and a removed person can't rejoin by link.

- At 20 the link admits no one: new joins get 409 `group_full`, the sheet, the chat's invite
  entry, Group info and the link view say "Group is full (20/20)", and Add people is disabled.
- Requests made before the group filled up wait (`waiting: "room"`): they are added when someone
  leaves or is removed, or an admin declines them.
- A group can start with only its creator (Skip in New group).

## Limits (`limits.rs` `group_links`, see [rate limits](rate-limits.md))

| What | Limit | 429/4xx detail |
| --- | --- | --- |
| Link writes per admin (make, reset, settings, turn off) | 10/min, 30/h, 100/day | `group_link_rate_limited` |
| Link opens per client IP (`/group-links/inspect`) | 30/min, 300/h, 1,000/day | `group_link_rate_limited` |
| Joins per link | 20/min, 60/h, 300/day | `group_link_busy` |
| Joins per guest | 3/min, 10/h, 20/day | `group_join_rate_limited` |
| Guest joins per client IP | 10/min, 30/h, 100/day | `group_join_rate_limited` |
| Joins per account | 5/min, 20/h, 50/day | `group_join_rate_limited` |
| Open requests per group | 25 | `group_link_busy` |
| Expiry | at most 30 days, or never; default 7 | 410 `group_link_expired` |
| Join limit | `max_joins` set by an admin | 409 `group_link_full` |
| Group size | `group_members` (20, you and guests included) | 409 `group_full` |
| Removed by an admin | can't rejoin by link | 403 `removed_from_group` |

Unanswered requests are deleted after 7 days (maintenance worker). A reset drops open requests.

## API

| Request | Who |
| --- | --- |
| `GET /chats/{id}/invite-link` → `{version, active, expires_at, max_joins, joins}` | members |
| `PUT /chats/{id}/invite-link {version, token_hash, preview, expires_in_days?, max_joins?, approval?}` | admins (same version: settings; version + 1: reset; approval defaults to true) |
| `DELETE /chats/{id}/invite-link` | admins |
| `POST /group-links/inspect {token}` → `{chat_id, version, preview, members, capacity, full, approval, member, pending, …}` | anyone (per-IP limit) |
| `POST /group-links/join {token, request, intro?}` → `{id, chat_id, state}` | guests and accounts |
| `GET /group-links/requests/{id}` → `pending \| member \| refused \| declined \| gone`, `waiting: approval \| room` | the requester |
| `GET /chats/{id}/join-requests` → open requests with `approved` | members |
| `POST /chats/{id}/join-requests/{rid}/approve` / `…/refuse {reason: "declined"}` | admins |
| `POST /chats/{id}/join-requests/{rid}/lease {device_id}` / `…/refuse {reason}` | members (lease: approved requests only when approval is on) |

## Privacy

Stored: the token hash, the sealed preview, expiry, join limit, count and creator (set to null
when that account is deleted), and open requests (account, link version, signed packet) until
they're handled or 7 days old. Both appear in the account export and go with account deletion
([privacy](privacy.md)).
