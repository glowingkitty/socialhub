# Shared posts, events, spaces and projects in chats

Status: implemented 2026-12-12 (core, server, web, iOS/iPadOS/macOS, watchOS). Owner bug (Marco,
12 Dec): a post shared to someone through a chat showed only a generic link preview.

## What people see

- **Post card.** A post shared through Share → a recent chat shows as a post card in the chat
  bubble: the author's avatar and name, the time, the place, the text (up to 4 lines, then
  "Show more", shown only when the clamp actually hides text, which expands it in the bubble), the first photo or video as a thumbnail
  with a "+N" badge when the post has more, the audience icon (public, met, close friends)
  and the AI label when the post's media is likely AI-generated. Tapping the card opens the post
  in the normal full-screen post view. The link stays in the message text for older apps; the
  bubble shows the card instead of the link.
- **Not for you.** A met or close-friends post the recipient isn't allowed to see shows a neutral
  card: lock mark and "This post isn't available to you". Nothing of the post (text, place,
  media) is shown, and the card doesn't open anything.
- **Deleted.** A post its author deleted shows "Post deleted". Edits show at once: the card is
  built from the current post each time the chat opens.
- **Loading and offline.** Until the post has loaded (or when the device is offline) a public
  post's card shows the sender's snapshot (author, time, text excerpt, place, the media count);
  a met or close-friends post shows only the author and the audience icon.
- **Events, spaces and projects** shared from their Share sheet show the mention card
  (docs/specs/chat-mentions.md): mark or cover, name, date and venue or area. Tapping opens the
  page; an item the reader can't see says "This event isn't available" (and so on). A link to an
  event, space or project this device doesn't know and that came without a snapshot stays a link
  card.
- **Older messages.** A message that is only a link to a post of this app (`/p/<id>`) or to an
  event, space or project (`/?panel=event:<id>`) shows the same card, with no snapshot.
- **Watch.** A compact card under the message: mark (photo thumbnail or item mark), author or
  name, and one line of text or detail; "Not available" / "Post deleted" when so. Tapping opens
  the post or item on the Watch when it is there.

## Privacy

- The reference is part of the **encrypted message body** only:
  `{"text": "<link>", "shared": {"kind": "post"|"event"|"space"|"project", "id", …snapshot}}`.
  The server stores and relays the sealed message as before; it never learns what was shared.
- Post snapshot (`crates/socialhub-client-core/src/shared_items.rs`): `audience`, `author`,
  `author_id`, `created_at`; **public posts only** also `text` (≤280 characters), `location`,
  `media_count`, `media_kind`, `ai`. The core drops content fields of met and close-friends
  posts on send and on read, so a recipient outside the audience learns nothing from the message.
  No media keys, thumbnails or URLs travel in the message.
- The card is built on the recipient's device: `shared_post` asks the server for the post
  (`GET /posts/{id}`, which carries no chat context) and opens it in the core. Met and
  close-friends posts open only with the recipient's audience key; without it the answer is
  "unavailable", the same as for a post that doesn't exist.
- Deletion: when an author deletes a post the server keeps a tombstone with the opaque post id
  and the time only (`post_tombstones`, 30 days, docs/legal/data-inventory.md), so the card can
  say "Post deleted". After 30 days the card says "isn't available".
- Who can share: the existing Share rules (docs/specs/posting.md): public posts to any recent
  chat; met posts to chats whose members are all mutual connections of the author; close-friends
  posts by their author to close friends.

## Core and API

- `chat_send` takes `shared` (web and Apple use the same dispatcher in `socialhub-web-core`);
  `Client::send_chat_text_shared` cleans it with `shared_items::attached` and puts it in the body.
  Scheduled messages keep it too. Forwarded messages keep it. A malformed reference is dropped,
  never an error.
- The history projection adds `shared` (cleaned again) to each message row.
- `shared_post {id}` → `{"state":"available","post":…}` | `{"state":"deleted"}` |
  `{"state":"unavailable"}`; network errors stay errors (the card keeps its snapshot).
  The server answers `410 deleted` for tombstoned posts.

## Implementation

- Core: `shared_items.rs` (rules and unit tests), `chat_messages.rs`, `timeline.rs`
  (`shared_post`), `scheduled_messages.rs`, `socialhub-web-core` (`chat_send`, history, op).
- Server: `social.rs` (`post_get` tombstone answer, tombstone on delete), `worker.rs` (purge),
  migration `0112_post_tombstones.sql`; test `crates/socialhub-server/tests/chat_shared_items.rs`.
- Web: `frontend/src/lib/shared-items.ts` (snapshot, link fallback, card state),
  `SharedPostCard`, `SharedItemCard`, `MessageBubble`, `ShareRecipients`, `PostShare`,
  `GatheringShare`; tests `frontend/tests/unit/shared-items.spec.ts`,
  `frontend/tests/flows/chat-shared-items.spec.ts`, proof steps
  `frontend/scripts/proof-steps/chat-shared-items.mjs`.
- Apple: `SocialHubKit/SharedItems.swift` (the same rules, `SharedItemsTests`),
  `SharedPostCardView.swift` in the app, the bubble and the share sheets, `SharedItemChip` on
  watchOS; `ChatSharedItemsUITests`.
