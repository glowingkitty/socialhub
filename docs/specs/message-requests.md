# Public profiles in People and message requests

Owner request: Marco, 4 Dec 2026. Server and core first, then web, then Apple (parity).

Code: server `crates/socialhub-server/src/directory.rs`, `message_requests.rs`, migration
`0038_directory_message_requests.sql`; core `crates/socialhub-client-core/src/message_requests.rs`;
ops in `crates/socialhub-web-core/src/lib.rs` (also used by the Apple bridge). Web:
`lib/public-directory.ts`, `components/PeopleRequests.tsx`, `components/MessageRequestSheet.tsx`,
`components/MessageRequestSettings.tsx`, `components/PublicProfileForm.tsx`. Apple: see
`apple/README.md`.

## Public profiles in People

- Every signed-up account (email verified, a public username, not a guest) appears in People for
  everyone, signed-out visitors and guests included, unless it turned on **Settings → Privacy and
  security → Hide me from People discovery** (added; default off).
- A directory entry carries only public fields: account id, public username, public display name
  (falls back to the username), public city (text), the distance in whole kilometres from the
  viewer's city, the public picture and public background versions with the background crop,
  whether the person takes message requests, and the account's public signing key (it seeds the
  generated avatar, as in the guest preview). Never the email, the private name, private photo,
  device keys, or anyone's precise location. The single-profile endpoint adds the public
  receiving key that a message request is sealed to.
- **Location is city-level only.** The public city is set in Edit profile ("Public city",
  optional). The device looks the city up and sends the city's centre, which the server rounds to
  two decimals (about 1 km, the city, not an address). Nobody's private location is used.
- Order in People: the viewer's own circles first (close friends nearby, met nearby, close friends
  elsewhere, met elsewhere), then **Other people**: real public profiles sorted by distance from
  the viewer's city (the same city first, for example Berlin, then the next cities), then real
  profiles without a city ("Around the world"), and only then the dummy profiles.
- The viewer's city: the signed-in viewer's own public city, else the city People already uses
  (`circleContext`, Berlin by default). The client sends it as `near=lat,lon` (rounded to one
  decimal); the server never stores it.
- Excluded: the viewer, accounts the viewer blocked or that blocked the viewer, suspended accounts
  (and those waiting for human review), guests, hidden accounts. People the viewer is already
  connected to stay in their circle and are not repeated.
- **Test and check accounts never show to real people** (owner, 4 Dec 2026). Accounts made by
  this project's own automation (`socialhub-check-…` or `…socialhub-smoke-…` addresses, or an
  `example.test/.org/.com` domain) are flagged `synthetic` at signup outside development;
  migration 0039 backfilled the existing ones. They are left out of the directory, a directory
  profile, user search, the guest preview, public posts, replies, post media and public events,
  except for viewers that are synthetic themselves (so checks still find each other).
- `GET /public/people?near=&offset=&limit=` is paginated (≤ 48 per page, offset ≤ 1000) and
  rate-limited per address (`directory`: 60/min, 600/h, 3000/day) and, with a session, per
  account. It needs no session; with one it also hides blocks and the viewer.
- The client caches the last pages (web: localStorage, Apple: Caches folder) and shows them at
  once; cards keep a fixed square size and new pages are loaded as the end of the list comes into
  view, so nothing jumps.
- Tapping a card opens the same profile screen used for contacts and your own profile (the large
  picture on the background in the rounded header, name, action row, tabs, gestures and bottom
  bar), filled with their public data only: public picture, background, name, username, public
  posts and events. The action row has **Message** where contacts have it: signed up, it opens
  the message request sheet; as a guest it says "Sign up to send message requests" and offers
  sign-up. No met or close-friend controls for people you haven't met. Every entry point (People
  cards, post authors, search, map, links) opens this one screen; there is no separate page.
- The public background is now served without a session (it is public, like the picture).

## Message requests

- From a public profile, a **signed-up** account taps **Message**. That opens a normal chat with
  the person in Chats (the same chat screen, composer and bubbles; owner correction, 4 Dec 2026:
  no separate dialog). The first message sent there is the request (text only, 1–500
  characters); a short line above the composer says so. Afterwards the chat shows the message
  like any sent message, the header reads "Request sent · waiting for <first name>", and a line
  in place of the composer explains that you can write more once they accept. The chat is in the
  sender's Chats list (`request:<acct id>`, built on the device from the sent requests). Once
  accepted, the real chat replaces it with the request as its first message and the composer is
  back. Guests and signed-out visitors keep the Message button; a tap says "Sign up to send
  message requests." and opens sign-up, and no chat is created. If the profile has message
  requests off, the button is not shown.
- **Only accounts with a plan send requests** (owner, 1 Jan 2027); a gift month counts. Without one
  the server answers 402 `plan_required`, the upgrade sheet opens ("Message requests need a
  subscription") and the text stays. Requests already sent, accepted ones and their chats stay.
- Already connected people just open the chat; there is no request.
- **End-to-end encrypted**: the client seals the text to the recipient's receiving key (HPKE,
  `grant_wrap`, context `message-request` with request id, sender and recipient) and a second copy
  to the sender's own receiving key, padded to 256-byte steps. The server stores only the two
  ciphertexts and routing data (ids, state, times).
- The recipient sees requests at the top of People in the **one request stack** shared with
  "says you've met" requests (below, "One request stack"): label "Wants to message you", the
  public name, picture and city, and the first message under the card.
- **Accept** opens a normal end-to-end encrypted 1:1 chat (MLS, like every chat) whose first
  message is the request message, shown as sent by the requester. It does **not** make them met:
  they stay in Other people. The server allows the 1:1 chat for a pair with an accepted request.
- **Decline is silent**: the sender keeps seeing "waiting"; the recipient has no chat until accepting; sending again resolves to the
  same request. Settings → Privacy and security → **Declined message requests** lists them with
  Undo, which puts the card back.
- **Report** (in the card's "…" menu, or right after a decline) uses the report flow and checks of other messages (the reporter discloses the text,
  marked as disclosed by the recipient; the server can't verify it). **Block** stores a
  server-side block (`account_blocks`): the blocked person's requests disappear, they can't send
  new ones, and neither sees the other in the directory. Blocks still also live in the encrypted
  preferences. What else a block does is in "Block" below.
- **Settings → Privacy and security → "Allow message requests from people you haven't met"**
  (default on). Off: the Message button is hidden on your public profile for people you haven't
  met, and the server refuses new requests (`403 message_requests_off`, the same answer as for a
  block, so a block can't be told apart).
- Limits (`limits.rs`): `message_requests` per sender (2/min, 10/h, 20/day); one open request per
  pair (a request the other way gives `409 message_request_waiting`); one request per sender and
  recipient ever (no re-sending after a decline).
- **Quiet** (owner, 6 Dec 2026): no in-app banner, no web push, no APNs alert and no email. A
  request waits at the top of People until it is accepted; an ignored request just stays there.
  (The "New message requests" email setting is gone.)
- With someone's **profile link** (the code in their share link) anyone, guests included,
  messages them at once in a normal chat instead ([profile links](profile-links.md)); requests
  are for people found without it (People, search, posts).

## Private name and picture

Owner, 1 Jan 2027: whoever sends a request shows the recipient who they are. **Technical side only;
no screen uses it yet.** The design comes first, and the apps send nothing until it is approved.

- A **snapshot, not the profile key**: the sender's device copies the private name and a small
  version of the private picture (JPEG, at most 640 px, no metadata), signs them and seals them to
  the recipient's receiving key (`request_intro` in the client core, context
  `message-request-intro` with request id, sender and recipient). The long-lived key could not be
  taken back after a decline and would also open later changes and the rest of the private profile.
- **Fixed size**: always 128 KiB before sealing, also without a name or picture. The server learns
  that a snapshot is attached and nothing about it.
- The recipient opens it with `message_request_intro {id}` → `{"name","picture"}` (base64 JPEG;
  null for what the sender doesn't have). A wrong signature, another request's snapshot or a file
  that isn't a picture is refused. `GET /message-requests/{id}/intro` answers only the recipient
  and not after a decline or block; a declined snapshot is deleted after 30 days.
- Apps opt in with `introduce: true` in `message_request_send`; without it a request is as before.
- For the design: the sender must be told before sending that name and face go along. The server
  can't check the picture, so a changed app could send any image; the recipient's device should
  check it for nudity before showing it, as it does for chat pictures.

## One request stack

Owner request: Marco, 11 Dec 2026 (before: a message request card with visible Report/Block
links and, directly below it, a "These people say you've met" card, both at once).

- Message requests and "says you've met" requests ([invite links](invite-links.md)) share **one
  stack** at the top of People, one card at a time: message requests first, then connection
  requests, each in arrival order. Guests see no message requests. The stack is a region named
  "Requests".
- Each card says what it is above it: **"Wants to message you"** with their first message under
  the card, or **"Says you've met"** with where and when under it ("Met at <place> · 2 days ago",
  when the request names them).
- The next requests **peek out behind the card**, like the in-app notification banner stack, and
  a small **"1 of N"** sits under it while more than one waits; screen readers hear "Request 1 of
  N" (a polite live region on the web, an announcement on Apple when the next card comes).
- **Swipe right accepts, swipe left declines**; the ✕ (left) and ✓ (right) buttons stay outside
  the card, arrow keys on the focused card and screen-reader actions do the same. The next card
  then moves forward from the pile (no motion with reduced motion).
- No visible Report/Block links: a **"…" button** on the card ("More options for <name>") opens a
  menu with **Report** and **Block** (Block asks first). A message request is reported with its
  text (`message_request`), a connection request as the person's profile (`profile`).
- Right **after a decline** the stack offers Block and Report once more for that person: the
  decline's status ("Declined <name>. You can undo this in Settings. Also block or report them?")
  with **Report** and **Block** buttons, in place of the status line; it stays after the last card.
  Blocking from there doesn't decline again.
- Contact import is not part of People's page content: it is reached only from the People plus
  button ("Import contacts": phone contacts, Signal, Telegram, Instagram profile screenshots).
- Code: web `components/PeopleRequests.tsx`, `components/RequestCards.tsx`; Apple
  `PeopleRequestsView.swift`, `RequestCardsView.swift`, kit `PeopleRequestStack.swift`. Tests: web
  `tests/components/people-requests.spec.ts`, `request-cards.spec.ts`, `tests/flows/invite-links.spec.ts`;
  Apple `PeopleRequestStackTests`, `MessageRequestsUITests`, `InviteLinksUITests`. Proof:
  `frontend/scripts/proof-steps/people-requests.mjs`.

## Block

Owner decision, 5 Dec 2026. A block (from a request card, a profile or a 1:1 chat) is one-sided:
the blocker knows, the blocked person is never told. When A blocks B:

1. **The connection ends**, in both directions and in the same transaction as the block, exactly
   like a disconnect (`DELETE /connections/{id}`): both rows become inactive and both people's
   minimum met and close-friends audience versions go up. The answer then carries
   `"rotation_required": true` and the core rotates A's audience keys at once (B's rotate before
   B's next private post, as after any disconnect).
2. **Message requests**: a pending request either way is silently declined (B keeps seeing
   "pending"; sending again gives the same request), and B can't send A a new one
   (`403 message_requests_off`, the same answer as requests turned off).
3. **1:1 messages**: B's messages in a 1:1 chat with A get the normal success answer
   (`{id, sequence, duplicate, created_at}`) but stay with B's own devices: the server stores them
   with B as the only destination, so A's devices never list them and they count for no reply
   reminder. A 1:1 chat B opens with A after the block is left out of A's chat list. A can't
   message B: `403 blocked`. Only application messages are affected; MLS commits and welcomes
   still flow so the chat keeps working after an unblock.
4. **Calls**: B's call to A starts like any call (same answer, `ringing`) but never rings: no web
   push, no VoIP push, no entry in A's call poll, no relayed signals, no missed-call push. It
   rings out on B's side as a call nobody answered. A calling B: `403 blocked`.
5. **Unblock** (`DELETE /blocks/{id}`) only removes the block. It never reconnects them; B's
   messages sent during the block stay hidden; a declined request stays declined (Undo in
   Declined message requests brings it back).
6. **Group chats** are unaffected: both stay members and see each other's group messages and calls.

## API

- `GET /public/people?near=lat,lon&offset=0&limit=24` → `{"people":[{id, username, name, city,
  distance_km, photo_version, background_version, message_requests}], "next_offset"}`.
- `GET /public/people/{id}` → one entry (no distance), `404` for hidden, suspended or guests.
- `GET|PUT /me/public-profile {"name","city","city_point":[lat,lon]|null}`.
- `GET|PUT /settings/discovery {"listed","message_requests"}`.
- `POST /message-requests {"id","recipient_id","message","sender_copy"}` → `{"id","state":"pending"}`.
- `GET /message-requests?declined=true` → `{"incoming":[…],"outgoing":[…]}`; incoming rows carry
  the sender's public fields and receiving key, outgoing rows show a decline as `pending`.
- `POST /message-requests/{id}/accept|decline|restore`, `PUT /message-requests/{id}/chat {"chat_id"}`.
- `POST /blocks {"account_id"}` → `{"blocked", "disconnected", "rotation_required"}`
  (`disconnected` and `rotation_required` are `true` when the block ended a connection);
  `DELETE /blocks/{id}` → `{"unblocked"}` (never reconnects); `GET /blocks` → `{"blocked":[ids]}`.
  Guests can use all three, but block only someone they are connected with or share a chat with
  (anybody else: `403 account_required`), and never get `rotation_required` (no audience keys).
- `403 blocked`: the blocker sending into a 1:1 chat with, or calling, the person they blocked.
- Reports: `target_kind: "message_request"`, `target_id` = request id, evidence `text`.
- Core ops: `directory {near?, offset?}`, `directory_person {id}`, `public_profile`,
  `public_profile_set {name, city, city_point}`, `discovery_settings`, `discovery_settings_set`,
  `message_request_send {recipient_id, text}`, `message_requests {declined?}`,
  `message_request_accept {id}` (→ `{chat_id}`), `message_request_decline`,
  `message_request_restore`, `block {id}` (→ the server answer, plus `audiences` when the core
  rotated keys after `rotation_required`), `unblock {id}`.

## Tests

- Server: `crates/socialhub-server/tests/message_requests.rs` (directory fields, order and
  exclusions, pagination, hide setting, ciphertext only, limits, decline/undo/re-send, setting
  off, block, accept unlocks the chat without a connection, report) and
  `crates/socialhub-server/tests/blocks.rs` (block ends the connection both ways with rotation,
  hidden 1:1 messages with a normal answer, silent calls, `403 blocked` for the blocker, requests
  declined and refused, unblock never reconnects, groups unaffected).
- Core unit tests in `message_requests.rs` (seal/open, padding, context binding, block rotates
  keys when the server asks).
- Web: `tests/unit/public-directory.spec.ts`, `tests/components/people-requests.spec.ts`,
  `tests/real/message-requests.spec.ts` (three browsers against the real server).
- Apple: `apple/README.md` "Written but unrun".
