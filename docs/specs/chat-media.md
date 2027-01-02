# Photos and videos in chats

Status: implemented 29 Nov 2026 (shared Rust core, WASM web build, web UI, Apple app). Owner
request of 29 Nov 2026: "images and videos sent in chats don't render properly; there are no
thumbnails." Applies to one-to-one and group chats ([group chats](group-chats.md)).

Code: `crates/socialhub-client-core/src/lib.rs` (`send_chat_media`, `chat_media`,
`check_chat_media`), `media.rs` (variants inherit the chat scope), web-core ops `media_begin`
with `chat`, `chat_send_media`, `chat_media`; web `frontend/src/lib/chat-media.ts`,
`ChatMediaGrid.tsx`, `ChatMediaViewer.tsx`; Apple `ChatMediaLogic.swift`, `ChatMediaViews.swift`,
`AppModel+ChatMedia.swift`. Tests: `crates/socialhub-server/tests/chat_media.rs`,
`frontend/tests/flows/chat-media.spec.ts`, `frontend/tests/real/chat-media.spec.ts`, Apple
`ChatMediaLogicTests`, `LiveSessionTests` (chat media), `ChatMediaUITests` (written, unrun).

## On the sender's device

The post pipeline, unchanged (`preparePostMedia` / `PostMediaProcessing`):

- Photos: a ≈480 px thumb, a 1280 px feed size and the full size up to 2560 px, re-encoded
  (JPEG; WebP for sources with transparency), so EXIF and location are dropped.
- Videos: re-encoded to H.264 at most 1080p/30 fps (only remuxed when already within the
  policy; metadata dropped), with a poster frame (full size, feed and thumb) and the duration.
- A ≈20 px blurred preview (a JPEG data URL, about 1 KB) for the bubble's loading state.

Each size is uploaded as its own chunked media object (`POST /media`, purpose `chat`, this
conversation) encrypted with its own random key; the server checks membership and stores
ciphertext chunks. Then one chat message carries, MLS-encrypted, `{text, media: [{kind, width,
height, duration_ms, blur, filename, file}]}` where `file` is the manifest with its `preview`,
`feed` and `poster` manifests (keys inside). Up to 10 items per message. Signed canonical JSON
allows integers only, hence `duration_ms`. Other files keep the [attachment path](chat-attachments.md).
**Guests can't send** photos, videos or files (the core and the server refuse; the attach button
says "Create an account to send files"); they receive them. With [Guest and Plus](chat-files.md) (off) they can. The attach control now says “Create a free account to send photos and files”.

## In the chat

- The bubble has its final shape from the first frame: one item at its own aspect ratio (clamped
  to 1:2 … 2:1); several as a grid of squares (three: one wide on top), four shown with "+N" on
  the last. The blurred preview fills each tile until the decrypted thumb fades in.
- Videos: play icon and duration. Captions sit under the media.
- The sender sees the bubble at once: "Preparing…", "Uploading 40 %" with a bar, "Sending…";
  a failed upload shows "Not sent · Retry" (uploads resume where they stopped).
- Keeping media: devices keep chat media and the server only relays it, for **30 days** at most
  (`CHAT_RETENTION_DAYS`, was 7; [media sync](media-sync.md)). A tile whose server copy is gone
  never says "Expired": it says "Requested · waiting for your other device" or "Not available on
  this device · Open on your phone". Only view-once and timed media say "Media expired".
  The composer's default choice reads "Kept in the chat" (was "Kept for 7 days").
- The chat list and banners say "Photo", "Video", "3 photos", "A photo and a video".

## Full-screen viewer

Tapping a tile opens the post viewer's surface: pinch and double-tap zoom, swipe between every
photo and video of the chat (web: up/down and the arrow buttons or keys, like posts; Apple:
sideways pages), swipe down or Escape to close, video playback. The footer shows the sender, the
time, the caption and "n of m".

- Web: **Download** saves the decrypted full file with a sensible name (the sender's file name,
  else "SocialHub photo 2026-11-29 14-05.jpg"); **Share** where the browser can share files.
- Apple (iPhone, iPad, Mac): **Save or share** opens the system share sheet with Save Image /
  Save Video (Photos), Save to Files and the rest (allowed difference 5, OS share sheet).

## New devices and older messages

The manifests are in the message, so a new device of a member reads older media through the
account's archive (within the 7-day media retention); `chat_media` looks the message up in the
archive when it is not in the local history.

## Stickers (29 Nov 2026)

A sticker from the app's packs is sent inside the encrypted MLS message as
`{"text":"Sticker: <alt>","sticker":{"id":"<pack>/<name>","alt":"<alt>"}}` (core `send_chat_sticker`;
id `[a-z0-9-]+/[a-z0-9-]+`, at most 64 characters, alt 1–100 characters). No artwork travels: each
client draws it from its own packs by id (web `stickers.ts`, Apple `StickerCatalog`); an unknown id
shows the text. Accounts and guests can send them, in one-to-one and group chats.

Why this exists: from 23 Nov (`9e1b3d2`, web chats on the real backend) until this fix, the web
composer had no sticker handler with a live backend (tapping did nothing), and Apple sent only the
text, so stickers worked in the demo only.

## Full-screen composer and disappearing media

Photos and videos open before sending, with the destination name, a caption field, and a
thumbnail strip. Tap a thumbnail or swipe to move between items. Use the existing post
photo editor to crop and rotate. Drawing uses normalized points in the photo's frame and
is baked into the image on the device before the usual resizing and encryption. Video drawing
is skipped. The default expiry label uses the seven-day media retention.

View-once and timed media use one timer per recipient account. View-once media has a blurred
preview and flame. Only the device that successfully opens the ciphertext can keep the live
viewer open. Closing the viewer blanks the caption and media and sends an encrypted close
control. An interrupted viewer session falls back to a one-hour read deadline. Timed media
offers 10 seconds, one minute, one hour, and one day from opening, subject to normal server
retention. The sender sees a blurred indicator for either option. Disappearing media cannot be
saved or forwarded through the app. A browser can still take screenshots and screen recordings.

The signed MLS application payload carries the policy, caption, keys, and open and close
controls. Storage routing adds an opaque set ID, encrypted object IDs, recipient account
routing, and per-account read deadlines. Read deadlines limit ciphertext delivery. The
cleanup worker removes the encrypted chunks once all remaining recipients have retired
the objects, or normal retention runs out.

## Message actions

Messages support quote replies, editing, pins, forwarding, deletion, selection, and reactions.
Editing and deletion for everyone use a 24-hour window. A private deletion and Clear chat
apply to the current account across its devices. A forwarded message has its own identity.
Forwarded visual media is encrypted with fresh keys scoped to the destination conversation.

The Rust client projects these changes from signed MLS application messages, including
when reading the encrypted archive on a newly linked device. The server stores neither the
action payload nor its display text in plaintext.
