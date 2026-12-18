# Birthdays

Owner request (Marco, 18 Dec 2026): remember the birthdays of the people you've met, without
the server ever seeing one.

## The own birthday

- **About me → Birthday** (met version; accounts and the fixtures demo): month and day, an
  optional year, and **Who can see it**: *Nobody*, *Close friends* (default) or *People I've met*.
  **Show my age / year** is a separate opt-in; without it the year is never sent to anyone.
- Stored in one end-to-end encrypted owner record `birthday` (`{"day","show_year","audience",
  "reminders"}`), synced across the account's devices like the preferences. The server stores an
  envelope only (record purpose allowlisted in `records.rs`).
- **Shared only with the audience, inside the peer card.** Cards are already sealed per
  connection. `publish_peer_card` adds `birthday` (`{"m","d","y"?}`) for a peer only when they are in
  the chosen audience: every active connection for *met*, the cached close-friends list for
  *close*, nobody for *nobody*. Changing the birthday, the audience, or the close-friends list
  (when the audience is *close*) bumps the card version, so the next card sync sends or drops it.
  The receiver validates it again and keeps it on the device (`peer_birthdays`).
- A receiver cannot tell "not shared" from "not in the audience". A card carrying a birthday
  does tell that person that they are a close friend of the sender, as the choice implies.
- Code: `crates/socialhub-client-core/src/birthday.rs`, `peer_cards.rs`; ops `birthday`,
  `birthday_set`, `peer_cards_sync` → `birthdays` in `socialhub-web-core`.

## Imported contacts

- A birthday entered by hand on the contact (form field `birthday`, `{"m","d","y"?}`) is a contact
  field in the contact's own encrypted document: private, synced like the other fields.
- Apple, when Contacts access was granted for the Contacts import: the card's birthday (day and
  month, the year only when real) is read on the device and saved the same way; a hand-entered
  birthday is never overwritten. No new upload.

## The reminder (Apple, on device)

- Local notification at **09:00** local time, "It's Alex's birthday today 🎂", button
  **Message** (the tap too): the SocialHub chat, or for an imported contact their messenger by the
  same rules as the profile icons and Spotlight (`performContactAction(.message)`).
- Booked up to 14 days ahead by `BirthdayScheduler`; a morning that has passed is shown shortly
  after (until 21:00). **29 Feb is celebrated on 28 Feb in a year without a 29 Feb.**
- **One notification per person, across devices**: only the device that holds the catch-up lease
  (`CatchUp.claim`) books; the ids are `birthday.<key>.<year>`, so a re-plan never doubles one.
- **No stacking with catch-up**: the day of a birthday reminder is passed to
  `CatchUp.Input.occasions` (the person's nudge that day is dropped, the next candidate takes the
  slot) and a shown reminder counts as a nudge (`noteNudged`).
- **Settings → Notifications → Birthday reminders**, on by default, synced in the same record.

## Web

The profile field, visibility, the year opt-in, the contact birthday and the reminders switch.
No notification (a browser cannot schedule one); allowed difference "local notifications".

## Not included

The optional "Birthday today" hint in People and Chats; reading birthdays from the Contacts
card on the web (no API).

## Tests

Rust: `birthday.rs` unit tests; `crates/socialhub-server/tests/birthdays.rs` (record
encryption, audience delivery incl. promote/demote, year opt-in, other device). Web:
`tests/unit/birthdays.spec.ts` (rules, 29 Feb, ids, switch, lease, catch-up occasions),
`tests/flows/birthdays.spec.ts`. Kit: `BirthdaysTests` (rules, horizon, leap day, dedup ids,
lease, occasions). UI: `OwnBirthdayUITests` (written, not run).
