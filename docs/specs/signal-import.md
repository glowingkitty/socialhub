# Offline Signal contact import

From People, open **+**, then **Import contacts**. The settings menu also has
**Import from Signal**. In versions of Signal that offer it, use **Settings →
Chats → Export chat history**, then choose the resulting `main.jsonl` or its
containing folder. The web demo offers a bundled file with invented identities
and reserved 555 numbers. Signal keeps message history on the device, and
export and backup options vary by client. [Signal Support](https://support.signal.org/hc/en-us/articles/360007059412-Signal-and-the-General-Data-Protection-Regulation-GDPR)

## Format and projection

The format is UTF-8 JSONL. A `recipient` with a `contact` object identifies a
person. Group, self, release-notes and distribution-list recipients contribute
only to counts. For contacts the parser reads the recipient ID and `e164`,
`aci`, `pni`, `registered`, and the system and profile given and family names.
For a `chat` it reads only `id` and `recipientId`.

For a `chatItem` it projects only `chatId`, `dateSent` (Unix milliseconds), and
the direction key. It stops at the first nested object or array. The key
introducing that value can itself be `incoming`, `outgoing` or `directionless`.
Only incoming and outgoing items contribute a date. The remainder of the line
is skipped by searching for the next newline. Message bodies, attachments,
avatars and other payloads are never decoded or copied into parser state.

## Contact rules

1. Union recipient records sharing an E.164 number, an ACI or a PNI, including
   transitive links between records.
2. Use the first available system-name pair in file order, otherwise the first
   profile-name pair. Ignore nicknames and collapse whitespace within names.
3. Prefer the first phone-bearing registered record, otherwise the first
   phone-bearing record. Normalize common phone punctuation to `+digits`.
   Require 7–15 digits with a nonzero leading digit. Signal URLs use
   `https://signal.me/#p/<phone>`.
4. Exclude merged people missing a name or valid phone, then people without a
   one-to-one chat linked to any of their recipient IDs. Report both categories
   as counts.
5. Merge people with the same complete given and family name using Unicode
   case folding. Keep their numbers in first-seen order. A single name never
   triggers this merge.
6. Use the newest real-message timestamp from any linked chat. Order contacts
   by newest timestamp first, missing dates last, then by case-folded name and
   first phone. Show the date in UTC.
7. In review, matching any existing phone or Signal link marks the whole row
   as already added. Confirmed selections go through the regular local
   contact-create API, with one Signal link per number and the date in Notes.

## Privacy and limits

Never commit, upload, or log a real export or its contents. Use synthetic data
for fixtures, diagnostics and proof. The web import runs in a dedicated Worker
with an inline, import-only WASM module that has no host imports. The Worker
streams the file and sends only byte progress, aggregate counts and the final
contact projection. Apple streams the selected local file URL directly into
the same Rust bridge. Closing or cancelling discards the file handle and
intermediate results. Browsers and operating systems may transiently supply the
raw bytes in their read buffers. The Rust bridge uses a wiped 64 KiB transport
buffer, with the browser wiping each delivered stream chunk after use.

Transport and token memory are constant with respect to line size and message
count. Import memory grows with projected recipient records, distinct chats
and the output. The limits are 512 MiB of input, 100,000 contact recipient
records and 100,000 distinct chat IDs, and 512 bytes per projected JSON scalar (4 KiB for each name part). Names
are decoded after their bytes have been assembled across chunks. Unpaired
Unicode surrogates in names are replaced with U+FFFD; graphemes such as
emoji sequences and combining marks remain intact.
The reader accepts CRLF and a final line without a newline. It counts malformed
record envelopes. Unused payloads are opaque and aren't validated. The demo
stores confirmed contact metadata through the existing browser-local fixture
store (localStorage) and uses IndexedDB for contact photos. Apple uses its
existing local contact repository.

The CLI reads a file or directory and prints counts by default.

```sh
socialhub import-signal-export /path/to/main.jsonl
socialhub import-signal-export /path/to/main.jsonl --show
socialhub import-signal-export /path/to/main.jsonl --export contacts.json
```

Use `--show` only when you want names and numbers on stdout. The explicit
`--export` option creates a new local file and applies mode 0600 on Unix.
Neither option includes source records or message content.

## Local contact recovery

The browser repairs invalid strings and skips unreadable contact records on load.
Contact metadata lives in localStorage. IndexedDB stores photo blobs, and the
photo loader removes unreadable records. The settings menu has **Contact data
recovery**, and the browser's render fallback offers the same repair controls.
Confirming **Reset imported contacts** removes records marked as Signal imports.
An older record is marked when it has the legacy import date note and matching
Signal link. Older imports without that marker are kept because they may be
manually added contacts. Local diagnostics report counts only.

## Adding another importer

Add a source-specific streaming projector next to the Signal module in
`crates/socialhub-client-core/`. Define the source's allowed identity fields
and direct-chat semantics before choosing its merge keys. Reuse the contact
review and local save path where the output matches, and provide a synthetic
fixture with an ignored-content marker, chunk-boundary tests and an offline
browser test. Keep the source adapter free of accounts, storage and transport.
