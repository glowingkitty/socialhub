# Stickers: private libraries, own packs and Telegram import

Status: implemented 2026-11-29 (web and Apple). Code: `crates/socialhub-client-core/src/stickers.rs`,
`crates/socialhub-server/src/telegram_stickers.rs`, `records.rs` (purposes), `chat.rs`
(`sticker` objects), `limits.rs` (`stickers`); web `frontend/src/lib/sticker-library.ts`,
`sticker-convert.ts`, `components/StickerView.tsx`, `StickerPacksDialog.tsx`, `EmojiPanel.tsx`;
Apple `apple/SocialHub/Sources/Features/Chats/Stickers/`. Tests:
`crates/socialhub-server/tests/stickers.rs`, `frontend/tests/flows/stickers*.spec.ts`.

## Library

Every person has a private sticker library: the **built-in packs** that ship with the apps
(original artwork, `frontend/static/stickers`, see the media inventory) plus their **own packs**
(made from their images or imported from Telegram). There is no public sticker gallery and the
server hosts no packs for anyone.

- **Accounts:** own packs are end-to-end encrypted owner records, synced to the account's other
  devices through the record feed like contacts ([contact sync](contact-sync.md)):
  - `sticker_pack` — `{v, title, order, source, share}`; `source` is `{kind:"own"}` or
    `{kind:"telegram", name, title, link, sticker_type}` (attribution, kept in the pack info).
  - `sticker` — `{v, pack, order, emoji, format, mime, width, height, size, main, still?, anim?}`.
    `main`, `still` (first frame) and `anim` (an animation for players that cannot play `main`)
    are manifests of owner-only `sticker` objects, each sealed with its own random key
    (`attachment` context, scope `sticker`, no conversation). The record lists them as
    `object_refs`; the server checks they are the owner's own sticker objects.
  - Deleting a sticker record frees its objects at once (they stop counting and the worker
    removes them); deleting a pack deletes its stickers first. Unreferenced objects are collected
    after a day like contact photos.
- **Guests** have only the built-in packs. Creating and importing packs needs an account, like
  sending files (`account_required`); guests can receive every sticker and send built-in ones.
- **Demo build:** own packs live in the browser's IndexedDB.
- **Recently used** is per device (web: `localStorage`, Apple: `UserDefaults`), up to 24.

The server learns how many packs and stickers an account has and their encrypted sizes, nothing
else (no titles, emoji, Telegram names or artwork).

## Limits (`limits.rs` `stickers`, also in `/client-config`)

| Limit | Default | Enforced by |
| --- | --- | --- |
| Stickers per pack | 120 | clients (the pack is inside encrypted records) |
| Packs per account | 100 | server, `429 sticker_pack_limit` |
| Stickers per account | 3000 | server, `429 sticker_limit` |
| Sticker storage per account | 200 MiB encrypted | server, `429 sticker_storage_limit` |
| One stored object | 2 MiB encrypted | server, `413 sticker_too_large` |
| Telegram pack lookups | 6/min, 30/h, 100/day per account | server, `429 telegram_rate_limited` |
| Telegram files | 300/min, 2000/h, 6000/day per account | server, `429 telegram_rate_limited` |

Sticker storage is separate from the daily chat upload allowance.

## Own packs

Create a pack, then **Add stickers** from photos, cut-outs (transparent PNG, for example the
iOS "lift subject" result), PNG, WebP, JPEG/HEIC or GIF. On the device each image is contained in
a transparent **512 × 512** square (web: canvas, WebP where the browser can encode it, else PNG;
Apple: ImageIO/Core Graphics, PNG). Animated GIFs keep their frames unchanged (shown contained in
the square) and get a square first frame as `still`. An optional emoji per sticker can be set in
the pack view. Packs can be renamed, reordered (↑/↓) and deleted in **Manage packs**.

## Telegram import

The person pastes a link — `t.me/addstickers/<name>`, `https://telegram.me/addstickers/<name>`,
`tg://addstickers?set=<name>`, `t.me/addemoji/<name>` — or just the name
(`stickers::telegram_pack_name`). Other Telegram links (channels, `t.me/+…` and `joinchat`
invites) are refused as `not_a_sticker_link`; anything else as `invalid_sticker_link`.

**Server helper** (`telegram_stickers.rs`, accounts only), only Telegram's official Bot API:

- `GET /stickers/telegram/sets/{name}` → `getStickerSet`. Answers `{name, title, sticker_type,
  link, total, truncated, stickers:[{file_id, ticket, format: webp|tgs|webm, emoji, width,
  height, size, thumbnail?:{file_id, ticket}}]}`, cut at the per-pack limit. Unknown packs:
  `404 sticker_pack_not_found`.
- `GET /stickers/telegram/files/{file_id}?ticket=…` → `getFile` + the file download (≤ 1 MiB,
  only `stickers/` and `thumbnails/` paths, `Cache-Control: no-store`). The **ticket** is an HMAC
  over account, file id and an expiry one hour ahead, so the endpoint serves only files of packs
  this account just looked up, without the server keeping any state.
- **Nothing is stored or cached**: no pack names, files or metadata; every lookup asks Telegram.
- Token: `SOCIALHUB_TELEGRAM_BOT_TOKEN` (Vault KV `kv/data/socialhub/staging`, key
  `telegram_bot_token`). Without it the helper answers `503 telegram_import_unavailable` and
  `/client-config` says `telegram_import: false`. `SOCIALHUB_TELEGRAM_API_BASE` points tests at a
  mock.

**On the device** each file is fetched, checked by its first bytes and stored encrypted in a new
pack whose `source` keeps the Telegram title and link. Progress shows "Importing n of N", and
items that fail are listed with the reason; the others are kept. Formats:

| Telegram | Stored `main` | Web | Apple |
| --- | --- | --- | --- |
| Static WebP | WebP as is | `<img>` | ImageIO (WebP) |
| Animated TGS (gzipped Lottie JSON) | TGS as is (+ thumbnail as `still`) | lottie-web 5.13.0 (MIT), SVG renderer, loaded on demand | lottie-ios 4.5 (Apache-2.0) |
| Video WEBM (VP9 with alpha) | WEBM as is (+ `still`, `anim`) | `<video muted loop playsinline>` where VP9 alpha works; else `anim` | `anim` (APNG via ImageIO), else `still` |

**Video stickers and Safari.** Safari and every browser on iOS/iPadOS cannot show VP9 with its
alpha channel, and AVFoundation cannot decode WebM. A browser that can (Chromium, Firefox)
converts the video on the device into an **animated PNG** (`anim`: 256 px, 15 fps, at most 3 s,
smaller steps if it would exceed the object limit; encoder in `sticker-convert.ts`, no
dependency) and a 512 px first frame (`still`). An import made on Safari or the Apple app keeps
Telegram's thumbnail as `still`; the next time the library is opened in a capable browser the
missing animations are added (`sticker_update`). Until then the sticker shows its still frame.

## Sending

A sticker is a chat message like any other, inside the chat's MLS encryption. The body is
`{text: "Sticker: <alt>", sticker: {id, alt, …}}`:

- **Built-in**: `id` = `pack/name` only; every client draws it from its own copy of the packs.
- **Own or imported**: `id` = `own/<sticker id>` plus `format`, `emoji`, `width`, `height` and
  `media` — the artwork re-encrypted for this chat with a fresh key (a chat attachment, see
  [chat attachments](chat-attachments.md)), and `still` / `anim` the same way when present. The
  recipient needs no pack: it decrypts the parts like other chat media (7-day server
  retention, like chat files; afterwards the bubble says the sticker is no longer available). Optional `pack: {title, link}` only when the sender turned on
  "Send this pack's link" for that pack; the recipient then sees **Add this pack**, which opens
  the Telegram import with that link (accounts).
- Guests can send built-in stickers and receive all stickers; sending own stickers needs an
  account (the artwork travels as a chat attachment).

**Display**: stickers have no bubble. Animated stickers loop, pause when off screen and show
their first frame under `prefers-reduced-motion` (Apple: Reduce Motion).

## Legal and moderation

Packs are copyrighted works of their artists. Importing a pack for private use in one's own
chats is the intended use; there is no public gallery, no hosting of packs for others and no
re-publishing. The terms of use say that people may only add stickers they have the rights to
use and that imported packs stay private. Stickers in encrypted chats are checked only when
reported, like other chat media: **Report** on a sticker message sends the decrypted sticker
(its still frame) as evidence with the report ([trust and moderation](trust-moderation.md)).

## Tests

- Server (`crates/socialhub-server/tests/stickers.rs`, mocked Bot API, synthetic fixtures from
  `scripts/stickers/make-fixtures.sh`): own pack create/rename/reorder/delete, sync to a second
  device, nothing readable on the server (records and objects), owner-only artwork, per-pack,
  pack, storage limits, guests refused, Telegram lookup of all three formats, tickets bound to
  the account, a non-sticker file refused, no caching, invalid and private links, unknown packs,
  rate limits per account.
- Web (`frontend/tests/flows/stickers*.spec.ts`, mocked helper `tests/telegram-mock.ts`): create a
  pack from images, import all three formats with a failed item, picker with recently used,
  manage (rename, reorder, delete), sending and receiving static, animated and video stickers,
  reduced motion, guest limits, invalid links and rate limit messages; iOS Safari emulation
  (`iphone-*.spec.ts`, WebKit) for the video fallback.
