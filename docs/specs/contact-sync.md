# Contact model and multi-device sync

Status: implemented and tested through the CLI, 2026-11-22 (milestone 1 backend). Code:
`crates/socialhub-client-core/src/{contact_model,contact_sync,links}.rs`,
`crates/socialhub-server/src/records.rs`, migration `0002_record_sync.sql`. End-to-end tests:
`crates/socialhub-server/tests/contacts_sync.rs` (two and three real CLI devices) and
`tests/cli.rs`. The web demo is **not** connected; it keeps browser-local fixtures.

## Contact model (v2)

The fields match the web demo's `SavedContact` (`frontend/src/lib/types.ts`). Everything below
is inside the client-encrypted payload; the server sees none of it.

| Field | Shape (display, `contacts show`) | Notes |
| --- | --- | --- |
| `name` | string ≤ 200 | first name or the name you use for them |
| `phone`, `email` | string | phone: digits, spaces, `+-().` |
| `notes` | string ≤ 10,000 | owner-only |
| `relationship` | `met` \| `close_friend` | the contact's own state; independent of server connection/audience state |
| `messenger_order` | array of platform keys (`signal`, `whatsapp`, `telegram`, `instagram`, `bluesky`, `mastodon`, `phone`, `email`, `other`) | the owner's order of ways to reach the contact; the first one is what Message, Spotlight, Siri, catch-up and birthday actions use. Unlisted keys follow in the default order |
| `photo` | `{object_id, size, mime}` or null | "photo of you two"; an encrypted contact object, ≤ 4 MiB plaintext, JPEG/PNG/WebP/HEIC/AVIF/GIF by magic bytes. The key and encryption context stay inside the encrypted record |
| `accounts` | list of `{id, platform, kind, raw, href, label, handle?, phone?, note?, added_at, via}` | `raw` is exactly what was scanned. Platforms: signal, whatsapp, telegram, instagram, link, text. Opaque codes never yield a phone number or username |
| `preferred_messenger` | derived | Signal → WhatsApp → Telegram → Instagram |
| `home_cities` | list of `{name, latitude?, longitude?}` ≤ 20 | |
| `home_address` | `{label, street?, housenumber?, postcode?, city?, country?, latitude?, longitude?}` or null | sensitive; still owner-only |
| `met` | `{name, address?, city?, country?, latitude?, longitude?, date?}` or null | "where we met"; `date` is `YYYY-MM-DD` |
| `created_at`, `updated_at` | RFC 3339 | `updated_at` is the newest field edit |

Coordinates are stored as integer micro-degrees (`lat_e6`, `lon_e6`, about 0.1 m) because
the canonical JSON used for AEAD contexts has no floats. The link parser (`links.rs`) is the
shared-core port of `frontend/src/lib/contact-links.ts`. It contacts no one and performs no
lookup. Older v1 payloads (`add-contact`, vCard/JSON import, Signal links, the browser
harness) are read as v2 with zero clocks, so any later edit wins over them.

## Sync design

**Merge rule: per-field last-writer-wins with hybrid logical clocks.** Each field is a register
`{value, clock}` where `clock = (wall ms, counter, device id)`. A device's next clock is later
than its wall clock and every clock it has seen, so an edit made after seeing another edit
always wins, even with skewed device clocks. Concurrent edits to the *same* field resolve
deterministically on every device (later clock; the device id breaks exact ties). Edits to
*different* fields both survive. Linked accounts are a keyed map of registers (a removed
account keeps a `null` register), so two devices adding different accounts offline keep both.
The merge is commutative, associative and idempotent (unit-tested), which makes retries and
re-merges safe. Notes are one register; concurrent edits to the same note keep the later one
(no text merge). That limitation is reported as a conflict, described below.

**Deletion wins.** Deleting leaves a server tombstone with **no ciphertext**. An offline edit of
a contact deleted elsewhere is dropped and reported (`deleted_elsewhere` with the dropped
fields), never silently resurrected. Reported conflicts are also `overwritten_by_newer_edit`,
listing local field edits that lost to a newer edit from another device.

**Server: ciphertext plus minimal sync metadata** (`encrypted_records`, `record_sync`):

| Stored | Why |
| --- | --- |
| owner, opaque record id, purpose (`contact`) | routing and isolation |
| `revision` | optimistic concurrency (`expected_revision`) |
| `seq` (per-owner change sequence) | ordered incremental pull; assigned under the owner row lock, so a cursor never skips an in-flight commit |
| `deleted`, `updated_at` | tombstones and their retention |
| `write_id` | idempotent retry of a write whose response was lost |
| `object_refs` | opaque ids of the owner's encrypted photo objects, for garbage collection |
| ciphertext size, timing | unavoidable metadata |

The AEAD context binds owner, record id, revision and purpose, so the server cannot move a
ciphertext to another record or relabel its revision.

**API**

- `GET /records/changes?purpose=contact&after=SEQ&limit≤500` → `{changes:[{id,revision,seq,deleted,envelope|null,updated_at}], next_cursor, has_more}`. Each record appears once, at its latest revision. Status `410 full_resync_required` means the cursor predates pruned tombstones; `409 cursor_ahead_of_server` means the cursor is invalid.
- `PUT /records/{id}` `{purpose, expected_revision, envelope, write_id?, object_refs?}` → `{revision, seq}`. The response is `409 stale_revision`, `410 record_deleted`, `422 invalid_object_ref` (an object that is not the caller's own live contact object), or a `replayed: true` success for the same `write_id`.
- `DELETE /records/{id}?write_id=` → tombstone; idempotent.
- `GET /records?purpose=` (unchanged contract) lists live records only.

**Client algorithm** (`Client::sync_contacts`):

1. Every local edit (`contact_edit`, `contact_delete`) is written to the encrypted device journal
   *before* any network call. Photos are encrypted locally and the ciphertext is queued in the
   journal too, so offline edits and crashes lose nothing.
2. **Pull** the change feed after the cursor. Each change is decrypted and validated. A revision
   lower than one already seen is a replay or rollback (`rollback_detected`); a ciphertext that
   does not open under its stated revision is an error (`record_integrity_failed`). After a
   `410`, the client restarts from 0 and treats records it no longer sees as deleted.
3. **Push** each queued change: merge the server copy with the local registers, then seal and
   `PUT` with `expected_revision`. The sealed request (with its `write_id`) is persisted before
   it is sent, so a retry is byte-identical. On `409`, the client pulls and retries (up to five
   rounds). A queued photo is uploaded just before the record that references it
   (`POST /attachments` is idempotent per object id and digest).
4. Pull once more and return `{pulled, pushed, pending, conflicts, cursor, contacts}`.

A new device (password login, pairing, recovery) runs a full sync right after provisioning and
restores every contact, including photos (`contacts photo`).

**Photos and garbage collection.** A photo is one encrypted object (`purpose=contact`, no
expiry, counted toward the 50 MiB contact budget). A replaced photo, a deleted contact or a
photo that lost a concurrent merge becomes unreferenced; after a one-day grace period
(upload-before-reference) the worker deletes the object. Contact objects created before
migration 0002 are never collected automatically (`record_gc=false`).

**Tombstone retention.** Tombstones are kept for 180 days
(`records::TOMBSTONE_RETENTION_DAYS`) and then pruned. `record_sync.pruned_seq` makes older
cursors do a full resync, so a device offline for longer still converges.

## CLI

```text
socialhub contacts [list]                      # syncs first unless --offline
socialhub contacts add --name Robin --phone '+49…' --relationship close-friend \
    --account 'https://signal.me/#eu/…' --account-typed telegram:@robin_demo \
    --home-city 'Berlin, Germany@52.52,13.405' --home-address 'Street 1, Berlin' \
    --home-address-coords 52.5,13.4 --met-place 'Makespace' --met-coords 52.51,13.45 \
    --met-date 2026-11-21 --notes-file note.txt --photo us.jpg
socialhub contacts add --json-file robin.json  # same fields as `contacts show`; keeps private data out of argv
socialhub contacts edit ID_PREFIX --met-date 2026-11-20 --remove-account ACCOUNT_ID --remove-photo
socialhub contacts delete ID_PREFIX
socialhub contacts show ID_PREFIX
socialhub contacts photo ID_PREFIX ./out.jpg
socialhub contacts sync
socialhub --offline contacts edit ID --phone …   # queued; later `contacts sync`
socialhub contacts import contacts.vcf | contacts import-signal LINK NAME
```

The flat `add-contact`, `import-contacts` and `import-signal` commands remain aliases. Flags
put private text into process arguments; prefer `--json-file` or `--notes-file` for real data.

## Known limits and open points

- No text merge for concurrent edits of the same note (last writer wins, reported as conflict).
- Each change is one HTTP request; the sync benchmark (docs/reports) measures large books.
- The server learns the number of contacts, their sizes and edit times; padding is not
  implemented.
- The web and Apple clients will use the same core through WASM and native bindings; neither is
  connected yet.
