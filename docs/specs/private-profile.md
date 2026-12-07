# Private profile (shared with people you meet)

Status: implemented 2026-11-28 in the shared Rust core and the server; the web and Apple UI
(QR text, scanner prefill, profile editor) follow separately. Code:
`crates/socialhub-client-core/src/private_profile.rs`, `crates/socialhub-server/src/private_profile.rs`,
ops in `crates/socialhub-web-core/src/lib.rs` (also used by `socialhub-apple-core`). Tests:
`crates/socialhub-server/tests/private_profile.rs`, `tests/apple_core.rs`
(`apple_private_profile_travels_with_the_qr_key`), unit tests in `private_profile.rs`.

## What it is

Each person can share a private profile with the people who scan their connection QR code:
photo, name, username, the messengers they want to share (Signal, Telegram, Instagram,
WhatsApp, other links, in the contact model's account shape), phone, email, home city and a
short note. The home address is not part of it (7 Dec 2026): it has its own record and reaches
only the connections allowed to see it (see "Home address and who sees it"). After a scan, the scanner's app fetches and decrypts it and prefills
the new contact. Every field is optional. The owner chooses which fields to include from
**About me → Ways to reach me**.

After confirming the connection, the scanner opens the saved person's **About me** in People.
Contact methods appear before the bio. **Message** opens the SocialHub conversation on demand.
A fresh scan of the same person's shared profile updates the previously shared contact methods
in place while preserving the scanner's own entries, notes, and pictures.

## Keys and who can read what

- **Profile key `K`**: 32 random bytes per identity, created on first use (first
  `profile_shared_set` or first `connection_code`).
- **The QR code carries `K`** next to the connection token (see "QR text"). Whoever sees or
  photographs the QR code can read the profile as long as that code is valid for them.
- **Active connections** receive `K` inside the end-to-end encrypted peer card (field
  `profile_key`, only to active connections, never to pending-request peers), so people who
  connected some other way, and everyone after a key rotation, can refresh the profile.
- **The owner's own devices**: the published packet also holds `K` sealed with the account
  master key (`owner_key`, context `private-profile-key`). The master key is what the login
  method protects (password wrapper, passkey PRF wrappers, recovery key), so a new or paired
  device opens `K` after login without anything else to sync. A guest has a single device and
  keeps `K` in its encrypted device journal (the owner copy on the server only opens with that
  device's master key).
- **The server** stores one signed packet per owner and can decrypt neither envelope. It sees:
  the owner id, the version (a millisecond timestamp, so roughly when the profile last
  changed), the padded ciphertext size (multiples of 1 KiB), and who fetched it when. It never
  sees `K`.

## Encryption

`seal(K, plaintext, context)` from `socialhub-crypto` (XChaCha20-Poly1305 with a
context-derived working key). Context: `{"purpose":"private-profile","owner_id":…,"version":…}`.
Plaintext: canonical JSON `{"v":1,"owner_id","version","shared":{…},"pad":"   …"}`, padded to
a multiple of 1 KiB, at most 72 KiB. A reader checks that the envelope opens with the context
of the owner it expected (from the code token or the peer id) and the version the server
named, that the plaintext repeats them, and validates every field again (photo type sniffed,
account links limited to `https:`, `http:`, `tel:`, `mailto:`, `sms:`). Wrong key, tampering,
or an envelope moved to another owner or version fail with `private_profile_undecryptable`.

Limits of what this protects: anyone holding `K` could forge a profile envelope, but only the
owner's signed `PUT` is stored, so forging also needs control of the server. The server could
serve an older version of the same owner (rollback); readers cannot tell.

## Shared fields

`shared` object; unknown keys are refused, `null` and empty strings drop a field:

| Field | Shape |
| --- | --- |
| `name` | text, ≤ 200 characters |
| `username` | the username rule (3–40, `a-z0-9_`, starting with a letter) |
| `photo` | input: base64 string, data URL or `{"data"}`; stored as `{"mime","data"}`; ≤ 48 KiB decoded; JPEG, PNG, WebP, HEIC, AVIF, GIF |
| `accounts` | ≤ 50 contact accounts (`platform` in instagram/whatsapp/signal/telegram/link/text, `raw`, optional `kind`, `href`, `label`, `handle`, `phone`, `note`, `via`, `added_at`) |
| `phone` | contact phone rule (≤ 40, digits and ` +-().`) |
| `email` | text, ≤ 254 |
| `home_city` | a contact place `{"name", "lat_e6"?, "lon_e6"?, "source"?}` |
| `note` | text, ≤ 2,000 characters |
| `interests` | private interests `{"ids":[…],"custom":[…]}`: ≤ 30 unique ids `[a-z0-9_]{2,40}`, ≤ 5 custom tags by the tag rule (docs/specs/interests.md), unique by folded text; empty sets are dropped |
| `story` | the About me story's private items (below): ≤ 12, each `{"id", "kind", …, "after"?}`; an empty list is dropped |

## Ops (web worker and Apple bridge)

- `profile {}` → `{"username", "shared":{…}, "shared_version":n|null, "shared_published":bool,
  "home_address":{"address","visibility"}}` (no key; the own row and the home address record
  are re-checked at most once a minute). `shared.home_address` mirrors the own address (stored
  form) for apps written before 7 Dec 2026; it is never published with the shared fields.
- `profile_shared_set {"shared":{…}}` → same as `profile`. Online: fetches the own row first,
  then publishes a new version. An offline guest stores it and publishes with the next code.
  A `home_address` in `shared` (older apps) is saved to the home address record instead,
  keeping its visibility (`account_required` for a guest, `offline` without a session).
- `connection_code {}` → `{"token","expires_at","refresh_in_ms","grace_seconds","profile_key"}`.
  `profile_key` is `K` as unpadded base64url (43 characters). The own row is re-checked at most
  once a minute so a key rotated on another device reaches this device's QR code. If the
  profile cannot be published the code still works: `profile_key` is `null` and
  `profile_error` names the reason.
- `private_profile_fetch {"token","key"}` → `{"owner_id","version","shared":{…}}`. Keeps `K`
  for that owner on this device. Errors: `invalid_profile_key`, `404: unavailable` (invalid or
  expired code), `409: connection_code_used`, `404: private_profile_missing` (nothing
  published), `private_profile_undecryptable`, `429: profile_rate_limited`.
- `private_profile_refresh {"peer_id"}` → same result, with the key kept from a scan or a peer
  card; for a connection that lets this account see their home address, also `home_address`
  (display form) and `shared.home_address` (stored form) from their last peer card. Errors: `no_profile_key`, `403: private_profile_not_allowed` (no connection or pending
  request), `private_profile_undecryptable` (the owner rotated; wait for the next peer card).
- `profile_key_rotate {}` → `{"profile_key","version"}`; then syncs peer cards so active
  connections get the new key.
- `profile_private_name_set {"name"}` → same as `profile`. Sets (or, with empty text, clears)
  only `shared.name`, keeping the other fields of the latest version; then syncs peer cards.

## Private name

The private name (`shared.name`) is how someone introduces themselves (e.g. Christopher),
separate from the public username. Added 2026-11-28.

- **Signup** asks for it in the first step after "Create account", together with the optional
  private photo: the step's Continue needs a name; closing the dialog leaves it unset. A guest who
  signs up finds the name from the guest phase there, editable. Edit profile shows it next to the
  username and both photos (a guest: the name only, required).
- **Scanners** read it with the rest of the private profile (QR key) and get it as the new
  contact's Name.
- **Connections** get it in the end-to-end encrypted peer card (`private_name`, active
  connections only, like `profile_key` and the image; pending-request peers do not). A changed
  name bumps the card version (also when it changed on another device of the owner). Readers
  check it with the `name` rule and keep it as `peer_private_names` on the device; `connections`
  rows carry `peer.private_name` and `peer_cards_sync` returns `private_names`. Apps show
  connections by the private name and fall back to the username (`card_name`, then the account
  username) when there is none.
- The server sees neither: the profile envelope and the card grant are ciphertext, no
  migration was needed.

### Guests: private name only

Owner decision, 30 Nov 2026. A guest enters only the private name (and the Terms and Privacy
consent) in the sheet that opens before their device identity is created; there is no guest
username any more.

- **Core**: `guest_start {"name"}` stores it with `profile_private_name_set` semantics (offline:
  in the device journal; published, encrypted, with the next connection code). `guest_start
  {"username"}` is still accepted from older clients. `profile` returns `"username": null` for such
  a guest.
- **Server**: unchanged. A guest's server row never had a username (`accounts.username` is NULL
  for device-origin identities since migration 0007); names always travelled only in end-to-end
  encrypted peer cards. No migration.
- **Peer cards**: `username` is now optional. A card needs a valid `username` or `private_name`
  (else `invalid_card`); the display name is the username, or the private name when there is
  none. A sender without a username (a guest, reachable only in person by QR) also includes
  `private_name` in cards to pending-request peers, so the request shows who it is from;
  accounts still send it to active connections only. `connection_requests` names a request by the
  card's private name when present. The first card version of a name-only guest is created when
  the name is set.
- **QR text**: a guest's code is `token#k=<profile_key>`, without `u=`; the scanner gets the name
  from the encrypted private profile. Accounts keep `u=<username>`.
- **Signup** (upgrade in place) keeps the private profile, so the name stays; the account username
  is chosen in the signup form (empty for a new guest).
- **Migration**: a guest from before this change has a local username (web `localStorage`
  `socialhub-local-profile`, Apple `LocalProfileStore`, and the core's card username). On load the
  apps use it as the private name until it is edited and, when the core's private profile has no
  name, store it there (`profile_private_name_set`). The old username is kept (cards still carry
  it; signup offers it as the username), so nothing is lost.

## QR text

Old: `token#u=<username>`. New: `token#u=<username>&k=<profile_key>`. `k` is optional: a
scanner that finds no `k` (old codes, a failed publish) connects as before without the
prefill. Both parts after `#` are URL-encoded key/value pairs; `profile_key` uses only
`A–Z a–z 0–9 - _`, so it needs no escaping. The fragment is never sent to the server.

## Server

| Endpoint | Who | Result |
| --- | --- | --- |
| `PUT /profile/private` | the owner (guest or account), signed packet | `{"version"}` |
| `GET /profile/private/own?known=<version>` | the owner's devices | `{"version","packet"}`, or `{"version"}` when `known` is current |
| `GET /profile/private?code=<token>` | anyone signed in with a valid code | `{"owner_id","version","envelope"}` |
| `GET /profile/private/{owner_id}` | active connection or pending request (either way) | `{"owner_id","version","envelope"}` |

Packet: `{"message":{"v":1,"purpose":"private-profile","owner_id","version","previous","envelope","owner_key"},"signature"}`,
signed with the owner's signing key. The server checks exact fields, owner, signature, both
envelopes, `previous < version`, size (`private_profile_bytes`, 112 KiB canonical JSON, 413
`private_profile_too_large`), and the version: it must grow (409
`private_profile_version_regression`; the identical packet again is an idempotent retry) and
`previous` must equal the stored version, 0 for the first (409 `private_profile_conflict`), so
two devices of one account cannot overwrite each other's key unnoticed; the core re-reads and
retries once. Readers never receive `owner_key`. Table `private_profiles` (migration 0015), one
row per owner, deleted with the account.

The code fetch checks the token exactly like a scan (signature, expiry with the 5-second grace,
uses left for this scanner, not the issuer itself) but does not use it up or create a request.
The token travels in the query string; it is valid for at most 30 seconds and does not contain
`K`.

## Limits

| What is counted | Guest | Account | Guest traffic per client IP | 429 detail |
| --- | --- | --- | --- | --- |
| Profile fetches (code or peer id; counted before the code is checked) | 10/min, 100/h, 500/day | 20/min, 200/h, 1,000/day | 60/min, 600/h, 3,000/day | `profile_rate_limited` |
| Profile versions published | 5/min, 60/h, 200/day | 10/min, 120/h, 500/day | — | `profile_rate_limited` |

## About me story (owner request, 5 Dec 2026)

About me on your profile tells a little story about you, below the description and home city
(own view: before your names and interests; others: after the about text). It is inspired by
prompt cards in dating apps, but aimed at meeting in person and real friendships. Up to **12
items** in **one free order**, mixed:

- **Prompt card**: a starting phrase from the curated catalog `frontend/src/lib/story-prompts.json`
  (36 original prompts such as "I'm happiest when…", "Ask me about…", "You'll find me at…"; ids
  never change; a retired prompt keeps working on old cards) and an answer of 1–250 characters.
- **Linked project**: one of your own projects, shown as a small card that opens the project.
- **Highlighted photos**: 1–6 of your own image posts, shown as squares; a tap opens the post.

Items are added with **+ Prompt / + Project / + Photos**, edited, deleted, and reordered by
dragging the handle, with **Move up / Move down**, or with ↑/↓ on the handle. Every change saves
at once.

**Visibility per item** (decision): each item is either for **People you've met** (the default)
or for **Everyone**.

- *People you've met* items are the private profile's shared field `story`, end-to-end
  encrypted with the rest of it (above). Connections, and anyone who scanned your QR code, open it
  on their device; the server never sees the answers.
- *Everyone* items are `accounts.public_profile.story`, saved with `PUT /me/public-profile`
  (`story`; like the other fields, a request without `story` keeps it, `[]` clears it). Every new or
  changed answer goes through the same guideline check as the public about text, with the prompt
  as context, and the same friendly errors (`about_guidelines`, `about_check_unavailable`); a
  refusal saves nothing and gives no strike. A public item may only link your **own public
  project** or **own public posts** (`story_item_not_public`), so a public profile never names
  something private. Guests have no public profile, so all their items are private.

**One order, two lists.** The public list is stored in order. A private item carries `after`, the
id of the public item it follows (none: at the start); the owner's apps split the single order into
both lists on save and merge them on load. Anchors instead of positions keep the public list free
of gaps, so strangers can't tell how many private items exist. A private item whose anchor is gone
goes to the end.

**Who sees what.** The owner and connections see the public and private items merged; strangers,
the public People profile and your own public view see the public items in order. Projects and
photos are stored as ids only: each viewer resolves them through the normal access path (the
person's projects and posts as that viewer may see them), so a met-only post never appears to a
stranger, and anything missing or no longer visible is skipped silently. An empty story shows
nothing on someone else's profile.

**Item shape** (public and private): `{"id": "[a-z0-9]{4,32}", "kind": "prompt", "prompt": "<catalog
id>", "answer": "…"}`, `{"id", "kind": "project", "project": "<uuid>"}` or `{"id", "kind": "photos",
"posts": ["<uuid>", …]}`; private items may add `"after": "<item id>"`. Ids are unique per list,
post ids unique per item. The server validates public items (`invalid_story`, `too_many_story_items`,
`unknown_story_prompt`, `invalid_story_answer`); the core validates private items with the same
rules on input and on every decrypted profile. A full private story of the longest answers fits the
plaintext cap next to the largest photo and note; beyond that, `private_profile_too_large`.

Code: `crates/socialhub-server/src/about_story.rs`, `crates/socialhub-client-core/src/about_story.rs`,
web `lib/about-story.ts`, `components/OwnStory.tsx`, `components/StoryView.tsx`, Apple
`SocialHubKit/AboutStory.swift`, `Features/Profile/StoryViews.swift`. Tests:
`crates/socialhub-server/tests/about_story.rs`, `frontend/tests/flows/about-story.spec.ts`,
`frontend/tests/real/about-story.spec.ts`, `AboutStoryTests.swift`, `AboutStoryUITests.swift`.

## QR connect and self-heal (Marco, 6 Dec 2026)

A real QR connect left both people with half a profile: the scanner had the name (from the QR key)
but no picture or About me, and the code owner saw "Someone 19d8". Causes and fixes:

- **Stale vault after the PQ identity**: an account gets its post-quantum identity on one device;
  its other devices kept opening their journal with the vault from before, so every hybrid (v2)
  card or grant to the account failed to open, silently. The first card sync of every app start
  now re-reads the bundle and reopens the vault with the master key
  (`Client::refresh_pq_vault`); an account still without a PQ identity gets one there.
- **Stale own picture keys**: the same start-up heal re-reads the own private picture and
  background from the encrypted owner record (another device may have replaced them).
- **One fresh card per heal generation** (`CARD_HEAL` in peer_cards.rs): every device sends each
  peer a new card once after updating, because a peer that could not open an earlier card can't
  ask for one. Receivers reopen every stored card on each sync, so existing connections heal
  without reconnecting.
- **QR key kept at preview**: `connection_preview` (the app's scan) keeps the profile key like
  `private_profile_fetch`, so About me opens right after the scan. Apple retries a failed read
  after 30 s (web already did).
- **Met keys**: see posting.md "Connecting".
- **Guests read what is shared with them** (Marco: the guest scanner saw the generated placeholder
  instead of the private picture): the media route refused every guest read except chat media,
  and every post route needed an account. Guests now read like accounts, under the same per-object
  rules: a private picture or background only for an active connection of its owner, a post only
  with a current audience grant (`media.rs readable`, `social.rs` post reads and `/posts/likes`).
  Guests still cannot upload, post, comment or like.
- **Picture keys in the QR record**: the record sealed under `K` carries, beside `shared`, the
  private picture and background manifests (`media`, the same manifests the peer card carries;
  older apps read only `shared`). The scanner keeps them at preview, so the picture and
  background decrypt the moment the scan is redeemed, before the owner's peer card arrives. The
  owner's app reseals the record before every code when the picture changed
  (`sync_qr_media`). Anyone holding `K` already sees the QR photo; the full-size bytes still
  need an active connection on the server.
- **The share (profile) link stays public**: someone who arrives by profile link and starts a
  chat is not a connection, so none of the above applies to them (no private name, About me,
  picture, background or met posts) until the owner uses "Share my private profile".
- **Fast connect**: `connection_redeem` sends a card to the new connection only (one round trip)
  instead of a full card sync; grants and cards to everyone else follow on the next sync, within
  seconds. The scan sheet shows who was scanned (QR photo and private name) as soon as the preview
  decrypts, with "Connecting…", on web and Apple. Timings (`tests/connect_timing.rs`, release,
  local server plus 120 ms per round trip, a new guest scanning an account): until the profile
  opens 2.2 s → 1.7 s (redeem 6 → 3 round trips); before, About me, picture, background and met
  posts never showed for a guest; now About me, picture and background show at once and met posts
  after the owner's next poll (≤ 3 s, the owner's device wraps the met key).
- Tests: `crates/socialhub-server/tests/met_connection.rs` (guest → account and account →
  account: name, picture, background, About me, met posts and "where we met" on both sides; the
  share-link guest sees public data only; the stale-vault device), `tests/connect_timing.rs`,
  web `frontend/tests/real/met-connection.spec.ts`,
  Apple `InterestsTests.testAFailedPrivateProfileReadIsRetriedAfterThirtySeconds`.

## Where we met (shared between the two people)

Owner decision, 6 Dec 2026: "where we met" (place, address, city, date) is shared between the two
connected people, end to end in the pairwise peer card (`meeting_place` plus `meeting_place_at`,
the edit time in ms). Either side may set or edit it; the latest edit wins (equal times keep the
local value). A card from an older app (no time) only fills in a place this side never set.
`peer_cards_sync` returns the agreed place per connection (`meeting_places`), and the contact entry
linked to that connection (`socialhub-profile` account) follows it: a newer edit from the person
updates the contact (`contacts_changed: true` tells the apps to reload contacts), and an edit of
the contact's place is shared with the person. Places saved on contacts before a device ran this
version stay private notes until edited. Code: `peer_cards.rs` (`merge_meeting_place`),
`meeting_places.rs`.

## Home address and who sees it

Owner decision, Marco, 7 Dec 2026. A person may add their home address and choose who sees it:
**close friends** (`close_friends`, the default) or **everyone I've met** (`met`). It is never
public: never in the private profile (whose key travels in the QR code and to every
connection), the QR code, profile links, share links or the public profile. Before this the
address was a shared field, so everyone who scanned the QR code or was connected could read
it; the web app only hid it by the *viewer's* own labels, which protected nothing.

- **Storage and own devices**: one owner record, purpose `home_address` (allowlisted by the
  server), sealed with the master key like the close-friends list, plaintext
  `{"v":1,"address":<place>|null,"visibility":"close_friends"|"met","pad":"  …"}` padded to
  exactly 1 KiB. Every device of the account reads the same record (`home_address` op, and at
  most once a minute with `profile` and card syncs). Guests have no owner records and cannot
  set one.
- **The place**: the contact model's `home_address` place (`label` required, optional
  `street`, `housenumber`, `postcode`, `city`, `country`, `source`, coordinates). Input takes
  stored micro-degrees (`lat_e6`/`lon_e6`) or decimal `latitude`/`longitude`; ops return the
  display form (decimal degrees). At most 900 bytes as canonical JSON
  (`home_address_too_large`).
- **Delivery**: only in the end-to-end encrypted pairwise peer card, only to active
  connections. Every connection's card carries a `home` field of exactly 1 KiB
  (`{"address":<place>|null,"pad":"  …"}`): the address when the connection may see it
  (visibility `met`, or `close_friends` and they are on the close-friends list), else `null`.
  Cards to close friends and to other connections are therefore the same size, and the server
  learns nothing about close-friend status. Pending-request peers and people writing through a
  profile link get no `home` field at all.
- **Changes**: setting or clearing the address, changing its visibility or changing the
  close-friends list (while the address goes to close friends) bumps the card version, so every
  connection gets a new card at once (a single changed card would point at who was promoted or
  demoted). A demoted friend's next card has no address and their app removes the one it held.
  Before a card that carries the address is sealed, the device re-reads the record and the
  close-friends list (checked within the last 5 seconds), so another device's demotion or
  narrower visibility is never undone by a stale copy; other devices' changes are picked up at
  most a minute later by the card sync. What a person already saw stays with them.
- **Reader side**: the address from the latest card per connection
  (`peer_home_addresses`, cleared when a newer card has none) appears as
  `peer.home_address` in `connections` rows, as `home_addresses` `{peer_id: place}` in
  `peer_cards_sync`, and in `private_profile_refresh`. Disconnected people drop out of all three.
- **Migration**: an address in the own private profile (published by an older app) moves into
  the record with visibility `close_friends` (unless the record exists), and the private profile
  is republished without it; readers already drop `home_address` from any private profile
  version they open. Runs on the first card sync of an app start.
- **Ops**:
  - `home_address {}` → `{"address": <place, display form> | null, "visibility":
    "close_friends" | "met"}`, read fresh from the record.
  - `home_address_set {"address": <place> | null, "visibility"?: "close_friends" | "met"}` →
    same shape. A missing visibility means `close_friends`. Then syncs peer cards. Errors:
    `invalid_home_address`, `invalid_coordinates`, `home_address_too_large`,
    `invalid_home_address_visibility`, `account_required` (guest), `offline`.
- **Limits**: the peer card cap (`peer_card_bytes`) is 16 KiB to fit the padded field.
- Code: `crates/socialhub-client-core/src/home_address.rs`, `peer_cards.rs`; tests: unit tests
  in `home_address.rs` and `private_profile.rs`, `crates/socialhub-server/tests/home_address.rs`.

## Revocation

Anyone who ever scanned a QR code (or saw one) keeps `K` and can read every version published
under it, until the owner rotates the key; connections then get the new key by peer card.
After a rotation, past scanners can no longer fetch through a code (codes expire) or by peer id
(a disconnected person loses access; a pending request still allows the fetch, but the old key
no longer opens the envelope). What anyone already fetched and saved in their contacts stays
with them: that is inherent to sharing. Disconnecting does not rotate the key automatically.
