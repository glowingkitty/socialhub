# Catch-up nudges

Owner request (Marco, 18 Dec 2026): people stay in touch with those they met in person. The app
catches forgotten replies and contacts that went quiet, without nagging.

## Rules

- **At most two a week, one person each**, on a local evening: slot 1 on Tuesday 18:30, slot 2 on
  Saturday 17:30. A slot without a candidate stays empty that week. Never at night.
- **Slot 1, a SocialHub contact**: a forgotten reply (a) first, then Home's order (Marco, 1 Jan 2027,
  docs/specs/home.md): close friends, people met in person, other contacts, the longest quiet first.
  Every device gets the same pick.
  a) a 1:1 chat where they wrote last and you never replied, after 3 days;
  b) someone you met in person whose chat has been quiet for 2+ weeks;
  c) any other contact quiet for 2+ weeks.
  Groups, message requests, archived or muted chats and demo filler people are left out.
  Not picked again for 4 weeks after a nudge.
- **Slot 2, an imported contact** (Signal, WhatsApp, Telegram, Instagram … not on SocialHub), not
  nudged for 60 days (never nudged first). We can't see those chats, so the buttons are the feedback.
- **Words** (names the person, never a message): "You met Alex at xHain 2 weeks ago. Want to catch
  up or meet up again?", "Alex wrote to you last week – want to reply?", "You and Alex haven't
  talked for 3 weeks. Want to catch up?", for an imported contact "Haven't talked to Sam in a while?
  They're not on SocialHub yet – message them and send your invite." (`notifications.catchUp*`).
- **Buttons**: *Message* (the tap too) opens the chat; for an imported contact it opens their
  messenger (the profile's order: Signal, WhatsApp, Telegram, Instagram, other link, SMS) and
  copies the invite message with its one-time link. *We're in touch* skips them for 30 days.
  *Not now* skips them for 14 days.
- **Settings**: "Catch-up reminders" switch (on by default) under Notifications, and "Don't
  suggest this person again" on a profile or contact.
- **Not now (parked)**: no LLM analysis of chat content. It may come later as an opt-in,
  on-device feature.

## On device, nothing to the server

Everything is worked out from the local chats, people and contacts and booked as **local
notifications** (Apple). The server learns nothing about who talks to whom.

- The app plans whenever its data changes (a message on any device syncs in) and at least every 15
  minutes while it runs. **Cancel and re-pick**: a person who got or sent a message is no longer a
  candidate, so the next plan drops their booking and the next candidate takes the slot.
- **While the app is closed** (iPhone/iPad): the plan also leaves the next four alternates per slot
  in a queue file in the app group. The notification service extension reads it when a message push
  for a booked person's chat arrives (messages from your other devices and from the contact both
  arrive as pushes), cancels that nudge and books the next alternate (`CatchUp.Queue.chatTouched`).
  On the Mac the app re-plans when it next runs.
- **One device books.** A lease (`booker`, last seen) in the synced record: any device may take over
  when the booker wasn't seen for 7 days; the lease is refreshed at most once a day; ties are
  settled by the smaller device id.
- **Synced state** is one small record in the encrypted settings (`preferences.catch_up`): the
  switch, the lease and a mark per person (nudged, skipped until, never). Marks merge by newest
  write (nudge times keep the later one), old marks are dropped after 120 days.
- **Apple's notification filtering entitlement** (`com.apple.developer.usernotifications.filtering`)
  is not requested yet; nothing depends on it. If granted, a content-free "nudge time" push could
  let the extension pick the person at delivery time.

## Birthdays (interface for the next feature)

`CatchUp.Input.occasions` lists `(key, day)` pairs, where `key` is the person id or
`CatchUp.contactKey(id)`: a nudge for that person on that day is dropped and the next candidate
takes the slot. A birthday reminder that is shown instead of a nudge should call
`State.noteNudged(key, at:, now:)` so it counts toward the two a week.

## Routine photo questions share the cap

The routine peer question "Does this photo look like them?" (server
`photo_confirmation.rs`, kit `PhotoQuestions.swift`, web `frontend/src/lib/photo-questions.ts`)
counts as one of the week's two nudges: it is noted as the mark `photo:<person id>` (Apple: when it
is booked, at its time; web: when its card first shows), never lands on a day with another nudge
or a booked birthday reminder, and never shows 21:00–08:00 local time. Apple books it as a local
notification between 11:00 and 18:00 (minute spread by person and day) without the photo (shown in the sheet it opens; an attachment would leave a clear copy in the system's store)
and Yes / No / Not sure actions; the web shows it as a card above the catch-up card in Chats.

## Web

Local scheduled notifications aren't possible in a browser, so the web gets the settings, "Don't
suggest" and an **in-app suggestion card** on top of the chat list (same logic and synced state,
`frontend/src/lib/catch-up.ts`). Allowed difference: no notification on the web.

## Tests

Kit: `CatchUpTests` (priority and thresholds, the weekly cap, cancel and re-pick incl. the
extension queue, "in touch" and "not now", delivered nudges, lease dedup, merged state, JSON round
trip, words). Web: `frontend/tests/unit/catch-up.spec.ts`. Rust: `preferences.rs` accepts `catch_up`.
