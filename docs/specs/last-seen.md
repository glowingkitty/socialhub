# Rough last seen for people met in person

Owner decision, 14 Dec 2026. The purpose: judge whether to wait patiently for a reply. Builds on
[chat receipts](chat-receipts.md).

## What people see

Under the name in a **one-to-one chat's header** and on the person's **profile**:

- **Active today**: the person used the app today (on your calendar).
- **Active this week**: on one of the last 7 days (today and the 6 days before it), whatever the
  weekday.
- **Active over a week ago**: older than that.
- Nothing: not met in person, either of you has it off, nothing known yet, or an older app.

"Active over a week ago" is shown rather than nothing: it is the line that answers "should I
wait?" best, and it keeps "nothing" meaning "not shared". Never an exact time, never a clock
time, never in groups, communities or message requests, never on your own profile.

## Who sees it

- Only people **met in person**: a connection made by scanning a QR or NFC code, or a confirmed
  "We've met in person" from a profile-link chat (`calls::met_in_person`, the same rule as direct
  calls). Never remote connections, strangers, groups or communities.
- **Mutual**: Settings → Privacy and security → Last active → "Show when I was last active". On
  by default. Off: your contacts see nothing at once (`00000` goes out immediately) and you see
  nobody's. The switch is in the account's end-to-end encrypted `preferences` record
  (`last_seen`), synced across its devices. Guests have nobody met in person and never show it.

## How it works

It rides in the per-chat **receipt record** each device already keeps
([chat-receipts.md](chat-receipts.md)): signed with the account key, sealed with the chat's epoch
key (AES-GCM, purpose `chat-receipt`), overwritten in place. Every one-to-one record now carries
two more fields:

```json
{"active":"20436","last_seen":1}
```

- `active`: the sender's latest **local** calendar day with activity, as five digits (days since
  1970-01-01 on the sender's clock and time zone); `00000` when hidden: switched off, not met in
  person, or the other person has it off.
- `last_seen`: `1` while this account shows it to this person, `0` otherwise.
- Both fields have a fixed length in every one-to-one record (met or not, on or off), so the
  sealed record's size doesn't tell on from off.

Sender (`crates/socialhub-client-core/src/last_seen.rs`):

- The app reports use (`last_seen_activity`, with the device's time-zone offset) when it opens
  and at most every 5 minutes while in the foreground. Only the **first use of a new local day**
  changes anything: the device fetches the chat list once and gives every one-to-one chat with
  someone met in person its own **random delay of 1 to 10 minutes**
  (short on purpose: a delay that outlasts the visit leaves contacts on yesterday's label). When a chat's delay is
  over, its record is rewritten with the new day. The update time then says little about when
  the person picked up their phone, and the chats don't all change at the same moment.
- So a record changes at most once a day per chat for this feature, plus at once when the switch
  changes or a peer turns theirs off. A device that never reports use (the CLI) keeps what it
  announced.
- The day the record shows is the one it last announced, also when the record is rewritten for
  another reason (a new Delivered position): Delivered never carries a fresher day than the delay
  allows.

Receiver:

- After syncing a one-to-one chat with someone met in person, the core opens their records and
  keeps, per person, the newest announced day and when it learned it (device state,
  `last_seen.people`). Their newest record saying `0` removes it.
- It **decays locally** at display time against the receiver's own calendar (`last_seen` op with
  the time-zone offset): the same day (or a sender ahead in time zone) is today, the
  6 days before today are this week, older is "over a week ago". The most specific label wins: the day
  also counts from moments the receiver already has, converted to its own calendar (the signed
  time of the record that first showed the day, and the person's newest message in the chat). "Today" becomes "this week" after the receiver's midnight
  without any new data.
- The profile shows the kept value without opening the chat.

### Why not a chat message

An MLS control message in the chat was the other option. The server orders the chat list by the
newest application message, ends "waiting for your reply" with any message from you, and brings a
deleted chat back when someone writes; a presence message would do all three, and a server-side
"quiet" flag would mark exactly those messages as presence. The receipt record already exists in
every chat, is never a message, never notifies and is rewritten for many reasons.

## What the server knows (and what this adds)

Nothing new. The server **stores no new column, table or row** for this feature and exposes no
new last-activity data.

What it already had before this feature, from message delivery and sync:

- Every request a device makes, with its time: when each device is online, syncs, sends or
  fetches messages (needed to deliver them).
- Who is connected with whom, and how the connection was made (code scan, confirmed meeting,
  remote request), so it already knows who met whom in person (it uses this to route calls).
- Conversations, their members and when each message was stored (`chat_send_log`), and for each
  receipt record its `updated_at`.

What this feature adds: a sealed field inside an existing record, and at most one extra rewrite
of that record per one-to-one chat with someone met in person per day, at a random time after the
device was already online. The server can't read the day or the switch, can't tell a last-seen
rewrite from a Delivered/Read/choice rewrite, and can't tell who has it on or off (the same
fields, the same size, and the same daily rewrite pattern whether it shows a day or `00000`), so
it can't tell who can see whose status. It learns nothing about activity it didn't already see
from the device's own requests.

`GET /chats` and `GET /chats/{id}` now also return `met_in_person` for one-to-one chats: a fact the
server already holds, told only to that account, so its devices know where to send a day.

Known limits: the person you met can read your announced **day** (not a time), and, like
Delivered, the record's signed `at` and the time it changed tell them roughly when your device was
last online. The random delay keeps last seen itself from adding a finer time.

## Code

- Server: `crates/socialhub-server/src/chat.rs` (`met_in_person` in `chats` and `chat_get`).
- Core: `crates/socialhub-client-core/src/last_seen.rs`; fields in `receipts.rs`
  (`publish_receipt`, `note_receipts`); setting `last_seen` in `preferences.rs`. Ops (`socialhub-web-core`):
  `last_seen {offset}`, `last_seen_activity {offset}`, `last_seen_set {on}`.
- Web: `lib/last-seen.ts`, `components/LastSeenSettings.tsx`, `pages/ChatsPage.tsx`
  (`headerLastSeen`), `components/ProfileHeader.tsx` (`lastSeen`), `backend/real.ts`
  (`refreshLastSeen`, `lastSeenActivity`, `setLastSeen`). Demo: fixture people carry `lastSeen`.
- Apple: kit `LastSeen.swift`; app chat header (`ChatScreen`), `ProfileHeaderView`,
  `Privacy/LastSeenSettingsView.swift`.

## Tests

- Server and core: `crates/socialhub-server/tests/last_seen.rs` (met only, sealed and not a chat
  message, random delay, local decay today → week → older, same size on and off, off at once,
  mutual both ways, never for a remote connection); unit tests in `last_seen.rs` (local days,
  buckets, wire format, delay range).
- Web demo: `frontend/tests/flows/last-seen.spec.ts`; real backend:
  `frontend/tests/real/last-seen.spec.ts` (two accounts connected by QR).
- Apple kit: `LastSeenTests`; UI: see `apple/README.md`.
