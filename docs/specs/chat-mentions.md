# Space and event mentions in chats

Status: implemented 2026-12-06 (web, core, iOS/iPadOS/macOS, watchOS rendering). Owner request:
"I want to tell someone about a community space and mention it easily."

## What people see

- **Picker.** Typing "@" at the start of a word in a chat's composer (one-to-one and group
  chats; not message requests) opens a list above the composer with two sections, **Spaces**
  (house mark) and **Events** (calendar mark). Typing after "@" filters both. Arrow keys move,
  Enter or Tab picks, Escape closes; tapping a row picks it. An e-mail address (`a@b`) never
  opens it. There are no people mentions yet; if they are added, they get their own section.
- **Order.** In each section: first yours (spaces you saved or have been to, events you are
  going to or interested in, with a "Saved", "Been there", "Going" or "Interested" badge), then
  the rest by how well the name matches (name starts with it, then a word of it, then anywhere in
  it, then the venue, area or category), then by distance from your city, then events by date.
  Events that have ended come last with an "Ended" badge. Before anything is typed each section
  shows 3 rows, afterwards 6. Demo filler entries are never offered.
- **Draft.** Picking replaces "@query" with "@Name " and shows the picked items as small cards
  above the composer. Deleting "@Name" from the text drops that mention.
- **Message.** "@Name" is highlighted in the text, and each mention gets a compact card below it:
  mark, name, and the date and venue (events) or area (spaces). Tapping either opens the space or
  event page. Edited messages keep only the mentions still named in the new text.
- **Not available.** A recipient who can't see the item (a private event they aren't invited
  to, a removed space) gets "This event isn't available" / "This space isn't available" after the
  list has been loaded once; the card still shows the snapshot.
- **Watch.** Received mentions show as tappable chips under the message (mark, name, date or
  area); tapping opens the space or event on the Watch, or "This event isn't available. It may be
  private, or it isn't on this watch." The Watch has no "@" picker: it writes through the system text entry, which hands back finished text.

## Privacy

- The mention is part of the **encrypted message body** only:
  `{"text": "…@Name…", "mentions": [{"kind": "space"|"event", "id", "name", "starts_at"?, "area"?}]}`.
  The server stores and relays the sealed message as before and never learns who mentioned what.
  The ids are the public space and event ids; the name, date and area are a snapshot from the
  sender's device.
- The picker searches only the spaces and events lists the device already holds. If they are not
  loaded yet, it loads them with the same list requests the Spaces and Events pages make (no chat
  id, no query text). There is no server-side mention search.
- Opening a mention requests the item like any space or event page; that request carries no chat
  context.

## Core rules (`crates/socialhub-client-core/src/mentions.rs`)

- `attached_to(text, mentions)` keeps at most 10 mentions whose "@Name" occurs in the text, with
  kind `space` or `event`, an id of 1–128 characters `[A-Za-z0-9:_.-]`, a name of up to 120
  characters (whitespace collapsed, control characters removed), `starts_at` only for events and
  only as an ISO 8601 date or date-time, `area` up to 80 characters. Duplicates (same kind and id)
  and anything malformed are dropped silently: the text always stays readable on its own.
- Sending: the `chat_send` operation takes `mentions` (web and Apple use the same dispatcher);
  `Client::send_chat_text` cleans them and puts them in the body next to `reply_to` and
  `link_preview`. Captions of photos, videos and files don't carry mentions yet.
- Reading: the history projection adds `mentions` (cleaned again against the current, possibly
  edited, text). Forwarded messages keep their mentions.

## Implementation

- Web: `frontend/src/lib/chat-mentions.ts` (query detection, ranking, snapshots, text runs),
  `MentionPicker`, `MentionCard`, `MessageComposer` (`mentions` prop), `MessageBubble`,
  `GatheringUnavailable` (Spaces and Events pages opened by an unknown id).
- Apple: `SocialHubKit/ChatMentions.swift` (the same rules, tested in `ChatMentionsTests`),
  `MentionPicker.swift`, `MentionCard.swift`, the composer and bubble in the app, and
  `MentionChips` on watchOS.
- Tests: `crates/socialhub-client-core/src/mentions.rs` (unit), `crates/socialhub-server/tests/chat_mentions.rs`
  (real server, one-to-one and group, no plaintext stored, edits), `frontend/tests/unit/chat-mentions.spec.ts`,
  `frontend/tests/flows/chat-mentions.spec.ts` (proof steps `frontend/scripts/proof-steps/chat-mentions.mjs`).
