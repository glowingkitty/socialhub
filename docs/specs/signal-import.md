# Offline contact import

Open **Add your people** from People or as the optional final onboarding step.
Choose Signal, Telegram or a profile screenshot. On iPhone, iPad and Mac the
picker also offers **Contacts**. People can preview the results and select the
records to add. The Signal and Telegram sources offer synthetic sample files.

## Device Contacts

Apple asks for Contacts access when the user chooses **Read contacts**. When
access is limited, only the contacts the user authorized appear. The review
shows the available name, numbers and addresses. It uses the saved thumbnail
when available. Exact phone and email matches can receive missing details
without replacing an existing name or photo.

## Profile screenshots

Choose Instagram or TikTok and select a screenshot of a profile page. The
browser uses Tesseract.js with the English language model shipped on the app's
origin. Apple uses Vision. Both suggest editable profile details, show the
recognized text, and offer matches based on an existing profile link or
matching display name. The user confirms a match before merging.

The browser uses the existing local YuNet detector when available. Apple uses
Vision face detection. The square crop is adjustable and optional. The
original screenshot is discarded after review. Desert Ant Face has an
on-device detection API that can return a crop region. Its detector requires
a separate 7.6 MB Apple or 15 MB web download and separate licence terms. This
flow uses the existing detectors and keeps the original pixels inside the
square crop. [Desert Ant Face](https://desertant.com/models/face/)

## Signal export

In versions of Signal that offer it, use **Settings →
Chats → Export chat history**, then choose the resulting `main.jsonl` or its
containing folder. The web demo offers a bundled file with invented identities
and reserved 555 numbers. Signal keeps message history on the device, and
export and backup options vary by client. [Signal Support](https://support.signal.org/hc/en-us/articles/360007059412-Signal-and-the-General-Data-Protection-Regulation-GDPR)

### Format and projection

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

### Contact rules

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
7. Match by normalized phone across saved contacts. A matching contact can
   receive a missing Signal link. A new Signal contact stores the last-contact
   date in Notes.

## Telegram export

On a computer, open **Telegram Desktop → Settings → Advanced → Export Telegram
data**. Tick only **Contacts list**, choose **JSON** and export. Select or drop
the generated `result.json`. An HTML export needs to be exported again as JSON.

```json
{
  "about": "Example export",
  "contacts": {
    "about": "Example contacts",
    "list": [
      { "first_name": "Juniper", "last_name": "Vale", "phone_number": "12025550101" },
      { "first_name": "👩🏽‍💻 Élodie", "phone_number": "" }
    ]
  }
}
```

1. Read only the `first_name`, `last_name` and `phone_number` values from
   `contacts.list`. Telegram's contacts export provides no usernames or IDs.
   Other sections are skipped with delimiter and string-escape tracking. Chat
   messages and personal information are never decoded or retained.
2. Collapse name whitespace. Exclude entries with no phone, an invalid phone,
   or neither name part, and count those reasons separately. Normalize allowed
   phone punctuation and an optional leading plus to `+digits`. Require 7–15
   digits with a nonzero leading digit.
3. Merge rows that share a phone or both case-folded name parts. These matches
   are transitive. Keep the first name in file order and sort distinct numbers
   lexically. Sort the resulting people by case-folded name, then first phone.
4. Keep each phone and its corresponding `https://t.me/+<digits>` account
   link. The link opens a chat only when the other person uses Telegram and
   allows discovery by phone number.
5. Telegram uses the same phone matching as Signal. There is no last-contact
   date in the Telegram export.

### Matching across messengers

Both importers accept `+` and `00` for international numbers and strip spaces,
dashes, and common punctuation. Leave the optional calling-code field empty
for standard exports, including Telegram's bare international digits. For
national numbers, enter the country calling code. In that mode, the importer
prepends that code to unprefixed numbers and removes one leading trunk zero.
Use `+` or `00` on full international numbers in an export that needs a
calling code.

Review identifies an existing contact by normalized phone, including numbers
from linked accounts. The row remains selectable when the chosen messenger's
phone link is missing. A matching link for that messenger counts as **Already
added** even if it is on another saved record with the same number. Other
messenger links and contact details stay on the existing record when adding
a link. If a row would update more than one possible owner, review flags
the conflict and leaves those records untouched. Review shows new contacts,
existing contacts to update, and entries already added. Confirmation counts the contacts created and the distinct existing
contacts updated.

The Telegram reader uses up to 4 KiB for each projected JSON token and accepts
up to 512 MiB and 100,000 eligible rows. Memory grows with retained contact
rows and the output. The reader distinguishes Telegram JSON, Signal JSONL and
HTML by content, including when a file has been renamed.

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

For Signal, transport and token memory are constant with respect to line size and message
count. Import memory grows with projected recipient records, distinct chats
and the output. The limits are 512 MiB of input, 100,000 contact recipient
records and 100,000 distinct chat IDs, and 512 bytes per projected JSON scalar (4 KiB for each name part). Names
are decoded after their bytes have been assembled across chunks. Unpaired
Unicode surrogates in names are replaced with U+FFFD; graphemes such as
emoji sequences and combining marks remain intact.
The reader accepts CRLF and a final line without a newline. It counts malformed
record envelopes. Unused payloads are opaque and aren't validated. The demo
stores confirmed contact metadata through the existing browser-local fixture
store and uses IndexedDB for contact photos. Live builds save imported
details into a device-only layer in the encrypted Rust journal. That layer
and its photos never enter the contact sync queue. Merging adds a local
overlay to an existing record. Later edits to that record stay on the device.
New imports appear in People as contacts. Recording a meeting makes the
contact eligible for the Connected people filter.

The CLI prints counts by default. Signal also accepts the export directory.

```sh
socialhub import-signal-export /path/to/main.jsonl
socialhub import-signal-export /path/to/main.jsonl --show
socialhub import-signal-export /path/to/main.jsonl --export contacts.json

socialhub import-telegram-export /path/to/result.json
socialhub import-telegram-export /path/to/result.json --show
socialhub import-telegram-export /path/to/result.json --export contacts.json
socialhub import-telegram-export /path/to/result.json --country-code 49
```

Use `--show` only when you want names and numbers on stdout. The explicit
`--export` option creates a new local file and applies mode 0600 on Unix.
Neither option includes source records or message content.

## Local contact recovery

The browser repairs invalid strings and skips unreadable contact records on load.
Contact metadata lives in localStorage. IndexedDB stores photo blobs, and the
photo loader removes unreadable records. The settings menu has **Contact data
recovery**, and the browser's render fallback offers the same repair controls.
Confirming **Reset imported contacts** removes records marked as Signal or Telegram imports.
An older record is marked when it has the legacy import date note and matching
Signal link. Older imports without that marker are kept because they may be
manually added contacts. Local diagnostics report counts only.

## Adding another importer

Add a source-specific streaming projector in `crates/socialhub-client-core/`.
Define the allowed identity fields and merge rules for each format. Reuse the
source picker, review and local save flow, and cover the new projector with
synthetic fixtures, chunk-boundary tests and an offline browser test.

- WhatsApp offers per-chat text exports. A future importer would need the
  user to supply or confirm a phone number for each conversation or
  participant. Display names in a chat are insufficient for phone matching,
  and there is no contacts list export.
- Instagram exports **Followers and following** as JSON through **Accounts
  Center → Download your information**. The export contains usernames
  without names or phone numbers. A future importer could review profile
  links and deduplicate by username using its own account matching rules.
