# Chat file attachments (current pipeline)

Status: describes the code as of 2026-11-27. This is the single-object attachment path the web
app uses for chat files other than photos and videos (those: [photos and videos in chats](chat-media.md)). Large images and videos use the separate chunked media path
([media](media.md), `POST /media`). Guests cannot send through either path; see
[rate limits](rate-limits.md#guests-and-files).

## Upload

1. **Encrypt on the device** — `Client::send_chat_file` → `Client::upload_file`
   (`crates/socialhub-client-core/src/lib.rs`). The core refuses guests (`account_required`)
   and files over 4 MiB of plaintext (`prototype_file_limit_4_mib`; this is the limit the web app
   reaches through the `chat_send` op with bytes, `crates/socialhub-web-core/src/lib.rs`). It
   draws a fresh random 32-byte key, seals the file with the `seal` op (XChaCha20-Poly1305 with
   a derived key, `crates/socialhub-crypto/src/lib.rs`) under the context
   `{"purpose":"attachment","object_id","purpose_scope":"chat","conversation_id"}`, serializes
   the envelope as canonical JSON (the blob) and computes the blob's SHA-256.
2. **Reserve** — `POST /attachments {id, purpose:"chat", conversation_id, size, digest}`
   (`attachment_create`, `crates/socialhub-server/src/chat.rs`). The server refuses guests (403
   `account_required`), checks that the caller is an active member of the conversation, that the
   blob is 40 bytes to 20 MiB and the digest is 64 lowercase hex characters, and charges the
   daily upload allowance (all non-contact objects created since UTC midnight: 1 GiB free,
   4 GiB basic, 10 GiB creator; 429 `daily_upload_limit`). It stores a `pending` row in
   `attachments` with `expires_at` = now + 7 days (history relays: 1 hour; contact photos: no
   expiry, 50 MiB per owner). Repeating the same id with the same fields is idempotent.
3. **Upload bytes** — `PUT /attachments/{id}/bytes` (`attachment_upload`): owner only, refused
   after expiry (410); the body is streamed with a hard stop at the reserved size (413
   `object_too_large`), and the exact length and SHA-256 must match the reservation (422
   `object_integrity_failed`). The server stores the ciphertext in the S3 bucket (Garage in
   development and staging; `crates/socialhub-server/src/storage.rs`, SigV4 path-style) under
   the object id and marks the row `ready`. Requests above 21 MiB are refused before routing
   (`crates/socialhub-server/src/lib.rs`).

## Message

4. **Reference in MLS** — the manifest `{"object_id","key","filename","context","digest"}` is the
   `attachment` field of the chat body `{"text":caption,"attachment":manifest}`, which is
   MLS-encrypted like any text message and also sealed into the chat archive
   (`send_chat_body`). The server never sees the key, the file name or the plaintext.

## Download

5. **Fetch and open** — `Client::download_chat_file` finds the message in the history, checks
   that the manifest's context names this conversation, and `download_file` fetches
   `GET /attachments/{id}/bytes` (`attachment_download`: current conversation members only;
   410 `expired`, 409 `upload_pending`). The core checks the blob's SHA-256 against the manifest
   and opens it with the manifest key and context. The web app gets the decrypted bytes through
   `WebCore.chat_file(chat, message)` (`crates/socialhub-web-core/src/bindings.rs`). Guests can
   download files sent to their chats.

## Expiry

6. The maintenance worker (`crates/socialhub-server/src/worker.rs`) deletes the S3 object and
   marks the row `expired` once `expires_at` has passed, and also removes uploads still
   `pending` after one day. Chat files are therefore readable for seven days; the encrypted
   message that references them stays in the history.
