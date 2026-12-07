# End-to-end encrypted media (images and videos)

Status: implemented for chats and private posts, 2026-11-22. Code:
`crates/socialhub-crypto/src/lib.rs` (`stream`), `crates/socialhub-client-core/src/media.rs`,
`crates/socialhub-client-core/src/native.rs` (`FileSource`, `DiskCache`),
`crates/socialhub-server/src/media.rs`, migration `0003_media.sql`. Tests:
`crates/socialhub-server/tests/media.rs`. Benchmarks: [media report](../reports/scale-benchmarks.md).
**Analysis/moderation of private media is intentionally not implemented**; see "Analysis hook".

## Format

- **Per-file keys.** Every file and every preview gets its own random 256-bit content key and a
  random 15-byte nonce prefix. Nothing is reused across files or recipients.
- **Chunked STREAM encryption.** Plaintext is split into 1 MiB chunks. Chunk `i` is sealed with
  XChaCha20-Poly1305 under `HKDF(file key, "socialhub/media/v1/" ‖ context)` with nonce
  `prefix ‖ i (u64 BE) ‖ last-flag`. The AAD is the canonical context
  `{object_id, purpose_scope, conversation_id, size, chunk_count}`. Consequences: chunks cannot be
  reordered, dropped from the end (truncation) or moved to another object. Each chunk decrypts
  on its own, which gives **seekable playback**. Encryption is deterministic for a given key and
  nonce, so a resumed upload re-encrypts identical bytes.
- **Overhead:** 16 bytes per MiB (0.0015 %). Ciphertext size = plaintext + 16 × chunks.
- **Manifest = read capability:** `{v, kind:"media", object_id, key, prefix, context, scope,
  conversation_id, size, chunk_size, chunk_count, mime, sha256 (plaintext), filename, preview}`.
  It travels only inside an MLS-encrypted chat message or an encrypted private-post body.
  Receivers validate it before any request (`validate_manifest`). After a full download the
  plaintext SHA-256 is checked, so a server that substitutes a whole different (validly
  encrypted) object would also need the key, which it does not have.
- **Previews/thumbnails** are separate single-chunk encrypted objects (≤ 1 MiB) referenced from
  the manifest, so they load first. The platform makes them (iOS: AVFoundation/ImageIO; web:
  canvas/WebCodecs; CLI: `--preview FILE`); the core only encrypts them. The core has no image
  or video decoder on purpose.
- **Types:** JPEG, PNG, WebP, HEIC/AVIF, GIF, MP4/QuickTime (`ftyp`), WebM, detected by magic
  bytes. Other files keep using chat attachments.
- **Metadata:** photos and videos are cleaned before encryption ([posting](posting.md) "Media
  metadata"); files and voice messages (`chat_file`) lose the metadata of every format the core
  knows (PDF, Office, OpenDocument, MP3, FLAC, Ogg, WAV, WebM, HEIC/AVIF; [chat
  files](chat-files.md) "Metadata").

## Server

Ciphertext chunks are stored as one S3 object each (`media-<id>-<index>`). PostgreSQL keeps
`media_objects` (owner, purpose, conversation, ciphertext size, chunk count, status, expiry) and
`media_chunks` (index, size, SHA-256 of the ciphertext chunk), with no keys, types or names.

| Endpoint | Behaviour |
| --- | --- |
| `POST /media {id, purpose: chat\|post, conversation_id?, size, chunk_count}` | Reserve. Idempotent per id. Checks chat membership, size ≤ 2 GiB plaintext, the chunk count implied by the size, and the existing daily upload allowance (1/4/10 GiB encrypted, shared with attachments). |
| `PUT /media/{id}/chunks/{i}` | Owner only, any order. Exact expected size. The same bytes again → success (`replayed`); different bytes → `409 chunk_conflict`. |
| `GET /media/{id}` | Status; the owner also gets `received` indices, which is how uploads resume. |
| `POST /media/{id}/complete` | All chunks present with the declared total → `ready`. Calls the analysis hook (a no-op). |
| `GET /media/{id}/chunks/{i}` | Readers: the owner, active chat members, or readers of a published private post that references the object (the post's own audience rule). This is the seek and resume primitive. |
| `POST /posts` `media_refs` | Links the author's own `ready` post media to a **private** post. Public posts with media are refused (`public_media_unsupported`) until the public moderation pipeline exists. |

**Retention** follows the existing policy: chat media expires after **7 days** (like chat
attachments). Private-post media lives as long as the post. Unfinished uploads, and post media
never attached to a post, expire after one day. The worker deletes the chunk objects and rows;
expired media answers `410`.

## Client core

- `prepare_media(source, scope, chat, filename)` reads the source once (SHA-256, type) and
  creates the manifest with fresh keys. `add_preview` encrypts and uploads a preview.
- `upload_media(manifest, source)` persists the upload in the encrypted journal, reserves the
  object, asks which chunks the server already has, and uploads only the missing ones
  (resumable after a crash, a lost response or offline use). It re-checks the source hash, so a
  changed file is never mixed into an upload.
- `media_chunk`, `download_media` (streaming into a sink, final SHA-256 check) and
  `read_media_range(offset, len)` (decrypts only the covering chunks: seeking).
- **Parallel transfer:** uploads, downloads and range reads keep up to 8 chunk requests in
  flight (`PARALLEL_TRANSFERS`, via `Transport::request_many`; native clients use threads, WASM
  falls back to one at a time). Memory stays bounded (8 MiB of ciphertext per window).
  Chunks are still sealed and hashed in order; downloads are decrypted, hashed and
  delivered to the sink in order, so resume (`received`), per-chunk authentication and the
  final SHA-256 check are unchanged. A failed request fails the window; the next
  `upload_media` resumes from the chunks the server already has.
- **Caching:** a `ChunkCache` stores *ciphertext* chunks, which are useless without the
  manifest. The native `DiskCache` (`<journal>.media-cache/`, mode 0700, size-capped with the
  oldest evicted first, default 512 MiB via `SOCIALHUB_MEDIA_CACHE_MB`) makes repeated viewing
  and seeking free of network requests. Locally cached copies are the user's own and are not
  removed when server retention ends; the size cap bounds them.
- `send_chat_media` / `chat_media` and `post_with_media` connect media to chats and posts.

## CLI

```text
socialhub media send CHAT_ID clip.mp4 --preview thumb.jpg
socialhub media post 'Our walk' --audience met --file a.jpg --file b.mp4 --preview a-thumb.jpg
socialhub media download CHAT_ID MESSAGE_ID out.mp4 [--range OFFSET:LEN] [--preview]
socialhub media post-download POST_ID 0 out.jpg
socialhub --offline media send CHAT_ID clip.mp4    # queued in the encrypted journal
socialhub media resume                             # finish uploads, then send/publish
```

Downloads are written to a new private (0600) file and removed again if verification fails.

## Analysis hook (open decision)

The architecture spec requires a disclosed AI-origin/safety analysis of private-post media
before encryption. That discussion is scheduled separately, so **no media is analysed or sent to
any processor**. The two places a check would go are present and inert:

1. **Client, before encryption:** `Client::media_check: Option<fn(&Value) -> Result<()>>` is
   called in `prepare_media` with `{mime, size, scope}`. It is unset everywhere. A future check
   would run here (and would see plaintext, so it needs the agreed disclosure).
2. **Server, before `ready`:** `media::before_media_ready` is a no-op. It could later require a
   signed analysis receipt bound to the object id and ciphertext digests.

Open: whether private-post media is analysed at all, which processor, what is disclosed, receipt
format, outcomes (pending/allowed/review/rejected/error) and whether chat media stays exempt
(the current direction: no automatic chat scans).

## Limits and next steps

- Uploads are sequential, one chunk per request; parallel chunk upload is a client change
  (the server already accepts any order). See the benchmark report.
- The server learns sizes, chunk counts, timing and which chat or post an object belongs to.
- Video streaming to a native player needs a platform adapter (for example an AVAssetResourceLoader
  that maps byte ranges to `read_media_range`); the CLI proves the range primitive.
