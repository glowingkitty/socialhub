# Profile picture likes, replies and history

Status: in progress 7 Dec 2026 (server, shared core, web, Apple). Owner decisions of 7 Dec 2026.
Builds on [profile images](profile-images.md); nothing there changes unless named here.

## What people can do

1. **Like** a profile picture they can see: the current ones and visible past ones. Everyone who
   can see a picture sees its like count and whether they liked it (like posts). Only the owner
   sees **who** liked it (tap the count). A guest (no account) can't like; you can't like your
   own picture.
2. **Reply** ("comment" button, like on posts): there are **no public comments**. The button opens
   the one-to-one chat with the owner (or creates it) with the picture quoted above the composer,
   like a story reply. The message is an ordinary end-to-end encrypted chat message carrying a
   reference to the picture (owner id and picture id), never the picture itself. Every chat rule
   applies unchanged: the button does exactly what the profile's Message button does (a normal
   chat with a connection, a message request with someone you haven't met, the profile link or
   shared-group cases, blocked and "message requests off" people show no button). The quote shows
   the picture as the viewer may see it now; a picture that was deleted or hidden shows "Profile
   picture no longer available".
3. **History**: replacing a profile picture (public or private) keeps the replaced one as a **past
   picture**. Its visibility starts as **Only me**. Per past picture the owner chooses:
   - **Only me** (default),
   - **People I've met** (active connections),
   - **Everyone** (also the public profile and the share link).
   The public profile and share link only ever show the current public picture and past pictures
   set to Everyone. **Delete** (one tap, no confirm, a short "Deleted" note) removes a past
   picture completely: its stored files or encrypted media, its check record reference and all
   its likes. Viewers swipe through the pictures they may see in the full-screen viewer.
4. Every new picture still goes through the same preparation and check (crop on the device,
   metadata stripped by re-encoding, CSAM hash matching, Jev guidelines, Sightengine or Jev's
   photo reading). History adds no new upload path, with one exception: making an encrypted past
   picture visible to Everyone (below) uploads its plaintext, whose hashes must equal the hashes
   that picture's check passed, and its CSAM hash matching runs again (never skipped).

Removing the current picture (Remove) still deletes it completely; it does not go to the history.
Repositioning a picture keeps it the same picture (no history entry, likes kept). The silent
three-size backfill and a re-upload of the same large file are also the same picture.

## Who sees which picture

| Picture | Owner | Connection | Anyone else (also signed out) |
| --- | --- | --- | --- |
| Current private | ✓ | ✓ (decrypted on the device) | – |
| Current public | ✓ | ✓ | ✓ |
| Past, Only me | ✓ | – | – |
| Past, People I've met | ✓ | ✓ | – |
| Past, Everyone | ✓ | ✓ | ✓ |

Blocked in either direction: nothing (the list is empty, likes and images are "unavailable").

### Only the large size is kept (owner, 7 Dec 2026)

A past picture keeps **only its large variant** (≤ 2048 px long edge, ≤ 4 MiB, as every upload is
capped by the device and the server); its small and medium variants are deleted when it is
replaced. Places that show a past picture small (the viewer's strip, the reply quote) scale the
large one down on the device. No original is ever stored: uploads stay the cropped, re-encoded
sizes the device prepared (server limit 4 MiB per variant, at most 3 variants).

### Encryption

A past **public** picture stays a plaintext object (moved to its own key when it is replaced). A past
**private** picture stays end-to-end encrypted: its media keys stay in the owner's encrypted
`private_profile` record (`history`, all past private pictures, for the owner's other devices),
and peer cards carry `history` only for past private pictures set to People I've met (newest 24).
Lowering the visibility drops it from the next peer cards, and the server refuses its media to
connections from then on. Setting an encrypted past picture to **Everyone** reveals it: the owner's
device decrypts it and uploads the plaintext variants; the server checks they are the exact
checked bytes, runs CSAM hash matching again, stores them as plaintext objects and deletes the
encrypted media. Lowering it again later keeps it as plaintext served only to the allowed people
(the server enforces it); it is not encrypted again.

## API (server)

All ids are opaque UUIDs. Times are milliseconds.

- `GET /people/{id}/profile-pictures` (a device is optional: signed-out visitors see the public
  ones) → `{"pictures":[{id, kind:"public"|"private", current, encrypted, check_id?, sizes, ai,
  set_at, retired_at?, likes, liked, visibility?}]}`: current private, current public, then past
  ones newest first, filtered by the table above. `visibility` only for the owner;
  `check_id` only for encrypted ones (the client matches it to the keys it holds).
- `GET /profile-pictures/{id}/image?size=small|medium|large` plaintext pictures only (current
  public or a revealed/public past one), with the same access rule. A past picture always
  returns its one large variant.
- `POST /profile-pictures/{id}/like`, `DELETE /profile-pictures/{id}/like` (accounts; not the
  owner; `{liked}`). `GET /profile-pictures/{id}/likes` (owner only) →
  `{"likes":[{account_id, username, at}]}` newest first.
- `PUT /me/profile-pictures/{id} {visibility, variants?}` (past pictures only, `409
  picture_current` otherwise). `variants` (base64: the one large variant) is required to set an
  encrypted one to `everyone` (`409 picture_reveal_required`), and must hash to its check's large
  hash (`409 image_not_checked`).
- `DELETE /me/profile-pictures/{id}` (past pictures only).
- `PUT /me/profile-image/{public|private}` accept `same_picture: true` (Reposition); the response
  carries `retired` (the id of the picture that became a past picture, or null) and `picture`
  (the current picture's id).

Storage: `profile_pictures` (one row per picture ever set: account, kind, set and retired times,
and once retired its check id, objects, encryption, AI label, sizes and visibility) and
`profile_picture_likes`. Their check records are kept while a past picture refers to them, and
their encrypted media don't expire. GDPR export lists both; account deletion deletes them with
their objects.

## Shared core (web worker and Apple, same JSON ops)

- `profile_pictures {person}` → the server list, with encrypted entries kept only when this
  device holds their keys (own history, or the peer card's history / current picture).
- `profile_image {person, kind:"picture:<id>", size}` → bytes of any listed picture (encrypted
  ones decrypted and verified against their check, like the current private one).
- `profile_picture_visibility {id, visibility}` (reveals an encrypted one for `everyone`),
  `profile_picture_delete {id}`, `profile_picture_like {id, liked}`, `profile_picture_likes {id}`.
- `chat_send_picture_reply {chat, text, owner, picture}` → an encrypted message whose body has
  `picture_reply: {owner, picture}`; a message request carries the same reference
  (`message_request_send {…, picture_reply}`).

## UI (web and Apple alike)

- **Full-screen viewer** (tap a profile picture): the pictures this viewer may see, current first,
  swiped sideways (web: also ‹ › buttons and the arrow keys), with "2 of 5" and, on past ones,
  "From <month year>". Under the picture: the heart with the count (tap to like; the owner's count
  opens "Liked by"), and for someone else's picture the reply button (speech bubble).
- **Own pictures**: the existing Private/Public tabs gain **Past** (with the count). Each past
  picture shows its visibility as a three-way choice (Only me · People I've met · Everyone), the
  likes, and Delete. An encrypted picture set to Everyone shows "Making it public…" while it is
  revealed.
- **Reply**: the chat opens with the picture quoted above the composer ("Replying to Ana's profile
  picture", the small picture, ✕ to drop it); the sent bubble shows the same quote, and the
  owner's copy says "Replied to your profile picture".
- Apple: the same states (haptic on like, native sheets); web reference screenshots are named in
  `frontend/scripts/apple-reference.mjs`.

## Tests

Server `tests/profile_pictures.rs`; core unit tests; web unit, component and flow specs
(`profile-picture-history`), a real-backend spec; Apple kit tests for the parsing and the
carousel model.
