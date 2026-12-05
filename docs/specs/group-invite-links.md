# Group invite links

Owner request: Marco, 5 Dec 2026. Web first, then Apple (iPhone, iPad, Mac); parity.

People join a group chat through a link or its QR code, **without an account**, and the group
stays end-to-end encrypted. Builds on [group chats](group-chats.md) (MLS, admins, limits), the
guest identity and its name sheet ([account-free](account-free.md)), and the key-in-the-fragment
pattern of share links ([posting](posting.md)) and [invite links](invite-links.md).

Code: server `crates/socialhub-server/src/group_links.rs` (+ `chat.rs` join checks), migration
`0042_group_invite_links.sql`, limits in `limits.rs` (`group_links`); core
`crates/socialhub-client-core/src/group_links.rs` (+ `groups.rs`: the sealed record carries the
link, `maintain_group` handles join requests); ops in `crates/socialhub-web-core/src/lib.rs`
(`group_link*`, also used by the Apple bridge). Web: `lib/group-invite.ts`,
`GroupInviteLink.tsx` (inside `GroupInfo.tsx`), `GroupJoinSheet.tsx` + `GroupJoinPanel.tsx`.
Apple: `GroupInviteLinkView.swift`, `GroupJoinSheet.swift`. Tests:
`crates/socialhub-server/tests/group_links.rs`, `frontend/tests/flows/group-invite-links.spec.ts`
(demo), `frontend/tests/real/group-invite-links.spec.ts` (real server, four browsers).

## Flow

- **Admins**: Group info → "Invite via link" shows the link and its QR code, Share link (share
  sheet, else copy) and Copy link, "Expires in N days · M people joined (of max)", two choices
  ("Link works for": 1 day, **7 days** (default), 30 days, Never; "People who can join": no
  limit, 10, 25, 50, 100), **Reset link** (a new link; the old one stops at once) and **Turn off
  link** (stops at once; "Make invite link" starts again). Both ask for confirmation.
- **Opening the link** (web or app, `/g/*` is a universal link): the group's chat, blurred, with
  a sheet that slides up: photo, name, member count, "end-to-end encrypted", "Join group".
  Without an identity on the device the same sheet asks for the private name and acceptance of
  the Terms of Use and Privacy Policy (as for scan-to-chat). Accounts and existing guests just tap
  Join. While a member's device adds them: "Waiting for a member's device to add you…". Then the
  sheet slides away and the chat opens. Someone already in the group goes straight to the chat.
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
- **Adding**: a member's device (any member, polled from the chat list) leases the request (45 s,
  so two devices don't both add), checks the signature and the proof with S, claims the joiner's
  key packages and makes the usual MLS commit (`add_member` with `join_request`) with a fresh
  epoch. A bad proof is refused (`invalid_proof`). The server only checks that an open request
  exists for that account; it can't add anyone by itself.

**Why this design**: the alternatives were (a) the server adds the joiner (an "external commit"
with group state the server holds: the server could add itself or anyone, breaking end-to-end
encryption) or (b) admins approve each request by hand (safe, but not "tap a link and join").
Asking a member's device to check a secret the server never sees keeps the server out of the
group while still joining without anyone's manual approval.

**Trade-offs**: joining waits until some member's device is online (usually seconds in an active
group; the sheet says so). Anyone holding the link can join, as with every invite link: admins
limit that with expiry, a join limit, reset and turn-off, and can remove people. The server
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

The existing rule caps a group with a guest at 5 members, which would make links useless for
guests. **A group that has ever had an invite link allows guests up to the normal group size
(`group_members`, 100)**; hand-made groups keep the 5-member guest rule. Guests in such groups
stay text-only, can't create groups and keep their message limits; admins can remove them, and a
removed person can't rejoin by link.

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
| Group size | `group_members` (100) | 409 `group_full` |
| Removed by an admin | can't rejoin by link | 403 `removed_from_group` |

Unanswered requests are deleted after 7 days (maintenance worker). A reset drops open requests.

## API

| Request | Who |
| --- | --- |
| `GET /chats/{id}/invite-link` → `{version, active, expires_at, max_joins, joins}` | members |
| `PUT /chats/{id}/invite-link {version, token_hash, preview, expires_in_days?, max_joins?}` | admins (same version: settings; version + 1: reset) |
| `DELETE /chats/{id}/invite-link` | admins |
| `POST /group-links/inspect {token}` → `{chat_id, version, preview, members, full, member, pending, …}` | anyone (per-IP limit) |
| `POST /group-links/join {token, request}` → `{id, chat_id, state}` | guests and accounts |
| `GET /group-links/requests/{id}` → `pending \| member \| refused \| gone` | the requester |
| `POST /chats/{id}/join-requests/{rid}/lease {device_id}` / `…/refuse {reason}` | members |

## Privacy

Stored: the token hash, the sealed preview, expiry, join limit, count and creator (set to null
when that account is deleted), and open requests (account, link version, signed packet) until
they're handled or 7 days old. Both appear in the account export and go with account deletion
([privacy](privacy.md)).
