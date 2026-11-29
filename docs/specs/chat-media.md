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
says "Create an account to send files"); they receive them.

## In the chat

- The bubble has its final shape from the first frame: one item at its own aspect ratio (clamped
  to 1:2 … 2:1); several as a grid of squares (three: one wide on top), four shown with "+N" on
  the last. The blurred preview fills each tile until the decrypted thumb fades in.
- Videos: play icon and duration. Captions sit under the media.
- The sender sees the bubble at once: "Preparing…", "Uploading 40 %" with a bar, "Sending…";
  a failed upload shows "Not sent · Retry" (uploads resume where they stopped).
- Expired media: chat media are kept for **7 days** (`CHAT_RETENTION_DAYS`, the message itself
  30 days); tiles then say "Expired" with "Photos and videos in chats are kept for 7 days."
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

Composer (Marco, 29 Nov 2026): chosen photos and videos show as square thumbnail tiles above the
field (play icon and length on videos, progress while preparing, × to remove), prepared as soon as
they are chosen; no file names or explanation.
