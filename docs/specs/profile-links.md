# Profile links

Owner request and decision: Marco, 6 Dec 2026. Web first, then Apple (iPhone, iPad, Mac); parity.
Replaces the personal invite link of [invite links](invite-links.md) (its "invited you to
connect / Sign up" modal is gone). Builds on [public profiles and message requests](message-requests.md),
the guest identity of [account-free](account-free.md) and the name sheet of
[group invite links](group-invite-links.md).

Code: server `crates/socialhub-server/src/profile_links.rs` (+ `chat.rs` allowances and the chat
list marker, `directory.rs::linked`, `social.rs::CARD_RELATION` and `PRIVATE_RELATION`), migration
`0051_profile_links.sql`, limits `limits.profile_links`; core
`crates/socialhub-client-core/src/profile_links.rs` (+ `peer_cards.rs`); ops in
`crates/socialhub-web-core/src/lib.rs` (`profile_link`, `profile_link_chat`,
`profile_link_met`, also used by the Apple bridge). Web: `lib/profile-link.ts`,
`lib/profile-share.ts`, `ProfileLinkSheet.tsx` + `ProfileLinkPanel.tsx`, `LinkChatTop.tsx`,
`ProfileLinkSettings.tsx`, `ShareProfile.tsx`, `ProfilePage.tsx`. Apple: see `apple/README.md`.

## The decision

A plain public profile link has nothing secret in it, so anyone who sees a public profile (People,
search, a post) could open the same URL. Marco chose (6 Dec 2026):

1. **Found without the code** (People, search, under a post, someone sharing your profile): only
   **signed-up** accounts can send a **message request**; guests can't. Requests arrive
   **quietly**: no push, no email, no in-app banner. They wait at the top of People; a chat starts
   only when you accept, and an ignored request just stays there.
2. **Your share link** carries one **stable, secret code** per account. It is forwardable, never
   expires and works for many people at once. With the code, **anyone, guests included**, opens
   your public profile directly (no sign-up wall) and can message you at once. The chat arrives
   in your Chats as a normal chat marked "via your profile link".
3. **Abuse**: rate limits per sender and per code, Block, and resetting the code in Settings
   (old links stop at once).

The in-person QR code is unchanged: it rotates (~25 s), proves you met and gives the met
connection with the private profile. The share link doesn't touch it.

## The link

`<web>/u/<account id>#c=<code>&f=<fingerprint>`

- `code` = base64url(SHA-256("socialhub/invite-link/v1" ‖ master key ‖ version)), 43 characters.
  Every device of the account computes the same link; the server stores only SHA-256(code) and
  the version (table `invite_links`, no expiry since migration 0051) and can't produce it. The
  domain string is the old invite link's, so links shared before 6 Dec 2026
  (`/i/<code>#f=…&n=…`) still open the same profile.
- `f` is the owner's identity fingerprint (the one the QR code carries). The opener's device
  checks the identity the server returns against it before it creates the chat; a mismatch
  stops with "This link doesn't match the person it names".
- Both live in the fragment, which browsers never send to a server. The app strips the fragment
  from the address bar at once (the profile opens as a panel, like any profile), sets `no-referrer`, and keeps the link in
  memory and this tab's sessionStorage so signing up in between keeps it. The code reaches the
  server only in request bodies.
- **Reset** (Settings → Privacy and security → Your profile link → Reset link) stores the next
  version: the old code stops at once. Chats that already started stay (block to stop one).
- Guests have no profile link: their Share shows the in-person QR code only.

## Opening a link

- **Only public data** (Marco's correction, 6 Dec 2026): the link can be forwarded, so it shows
  only the public picture, public name and username, the public about and posts. Never the private
  name or anything from the private profile, not on the profile, the name sheet or in the chat.
- **Web**: `/u/<id>` with a code opens the public profile straight away (public name, picture,
  background, about, posts) with **Message**; no modal or wall first. A small "New here? Get
  SocialHub" hint shows for visitors without an identity. The profile opens even when the owner
  hides from People discovery (the link is their own choice); suspended accounts, blocks either
  way and unknown or reset codes say "This link doesn't work anymore".
- **Message**:
  - Signed in, or a guest with an identity on this device: the chat opens directly.
  - No identity: the group-invite bottom sheet (profile blurred behind it, slides up): "Message
    <name>", "End-to-end encrypted · No account needed", the name you introduce yourself with,
    and the Terms of Use and Privacy Policy. Then the device gets a guest identity (local keys,
    proof of work, no email) and the encrypted chat opens.
  - Already connected or already chatting: that chat.
- **Apple**: `/u/*` is a universal link; the app shows the same profile with Message and the
  same sheet.

## The chat

- A normal end-to-end encrypted 1:1 chat (MLS, as every chat), not a message request. It never
  makes the two connected ("met").
- **Owner side** (`link: "received"`): at the top, "<name> wrote via your profile link. You
  haven't met in person." with **one** action, **We've met in person** (Marco's correction, 6 Dec
  2026: the private profile is only for people you've met; there is no "Share my private
  profile"). It asks "Met <name> in person?" ("Only if you really have. <name> gets a request to
  confirm. Once they do, you're connected and see each other's private profiles.") with **Yes,
  we've met** / **Not now**. Yes sends the **normal met request** (core `profile_link_met` →
  `POST /connections/request`, stored with `via = 'chat'`; no paid-plan check for a linked pair).
  The chat and profile display the sent request as “Waiting for <name> to confirm.” In the profile
  the person who sent it can remind or cancel. The recipient can confirm in the chat, profile, or
  People. The active connection drives the banner, profile and People list. Both sides remove the
  banner when the connection is active and exchange their private pictures end-to-end encrypted.
- **Sender side**: a guest (no account) sees at the very top of the history: "This is SocialHub.
  A private social network for the people you've met in person. Your chats are end-to-end
  encrypted. Sign up to keep your chats on all your devices, post, and use everything else. This
  chat comes with you." with **Sign up**. Signing up upgrades the guest identity in place
  (same account id), so the chat and the guest's keys carry over.
- Names: the sender's peer card reaches the owner (a guest's private name; an account's
  username, its private name only after a connection). The owner's private name and private
  profile reach the sender only after they are connected: `/profile/private/{owner}` uses
  `PRIVATE_RELATION` (connections and requests, never `link_chats`), and peer cards carry the
  private name only for connections.
- Guests stay text-only as everywhere. Block and Report work as in every 1:1 chat: a blocked
  sender's chat and messages stay hidden, and the link answers them "doesn't work".

## Limits (`limits.rs` `profile_links`, see [rate limits](rate-limits.md))

| What | Limit | Error |
| --- | --- | --- |
| Code resets per account | 5/min, 20/h, 50/day | 429 `profile_link_rate_limited` |
| Link opens per client address (`/profile-links/inspect`) | 30/min, 300/h, 1,000/day | 429 `profile_link_rate_limited` |
| New link chats per guest | 2/min, 5/h, 10/day | 429 `profile_link_rate_limited` |
| New link chats per guest address | 5/min, 15/h, 40/day | 429 `profile_link_rate_limited` |
| New link chats per account | 3/min, 10/h, 30/day | 429 `profile_link_rate_limited` |
| New link chats per owner (all senders) | 5/min, 20/h, 60/day | 429 `profile_link_busy` |

Opening the link again for a chat that exists is not counted. Messages inside the chat keep
their usual limits (guests' lower ones included).

## API

| Request | Who |
| --- | --- |
| `GET /profile-link` → `{"link":{"version"}|null}` | accounts |
| `POST /profile-link {version, token_hash}` → `{"link":{"version"}}` (`409 profile_link_version` unless current + 1) | accounts |
| `POST /profile-links/inspect {token, owner_id?}` → `{owner_id, own, profile}` (`profile` = the public profile with the keys a chat needs) | anyone (per-address limit) |
| `POST /profile-links/chat {token, owner_id?}` → `{owner, version, new}` | guests and accounts |
| `GET /profile-links/chats` → `{sent:[owner ids], received:[sender ids]}` | guests and accounts |
| `GET /chats`, `GET /chats/{id}`: 1:1 chats carry `"link": "received" \| "sent"` | members |

`404 profile_link_unavailable` (unknown, reset, someone else's id, blocked, suspended),
`409 own_profile_link`. A `link_chats` row (sender, owner, link version, time) allows the pair's
1:1 chat (`check_new_members`), key packages and peer cards; it is unique per pair.

Core ops: `profile_link {reset}` → `{id, code, version, fingerprint}`;
`profile_link_chat {code, owner_id, fingerprint, existing}` → `{chat_id, owner, new}`;
`profile_link_met {peer_id}` → `{id, state}` (the normal met request; `not_linked` without a link
chat; returns the open request or `accepted` instead of sending twice). Sync sends the device's
card to `sent` owners only.

## Privacy

Stored: the code's hash and version per account, and one `link_chats` row per pair. Both are in
the account export (`profile_link`, `link_chats_started`, `link_chats_received`) and go with
account deletion ([privacy](privacy.md)). The server never sees the code in a URL, the name sheet's
name (it travels in the end-to-end encrypted peer card) or any message.

## Tests

- Server: `crates/socialhub-server/tests/profile_links.rs` (stable code, hash only, no expiry,
  reset, hidden profiles, guest and account chats without meeting, names in cards, no private
  name or private profile through a link, "We've met in person" as a normal request that connects
  only when accepted, own link, caps per owner and per guest, blocks, deletion, quiet requests);
  `tests/privacy.rs` covers `link_chats`.
- Core: unit test in `profile_links.rs`.
- Web: `tests/flows/invite-links.spec.ts` (Share profile link, Copy, Reset in Settings, demo),
  `tests/real/profile-links.spec.ts` (four browsers against the real server: guest without
  account, signed-up friend, no private name on the link, the owner's single "We've met in
  person" and the guest confirming it, quiet request via People and accept; the code never in a
  URL or Referer). Previews: `ProfileLinkPanel`, `LinkChatTop`.
- Apple: `apple/README.md` "Written but unrun".
