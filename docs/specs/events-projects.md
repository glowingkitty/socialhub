# Real events and projects

Status: implemented 28 Nov 2026 (server, shared Rust core, CLI; web and Apple apps in the same
task). Owner decision (voice call, 28 Nov 2026): real events and projects replace the demo state,
with the same media, moderation and encryption as posts.

Code: `crates/socialhub-server/src/gatherings.rs` (events, projects, RSVPs, invites, edits,
notices), hooks in `social.rs`, `moderation_flow.rs`, `strikes.rs`, `reports.rs`;
`crates/socialhub-client-core/src/items.rs` (build, encrypt, sign, read, RSVP, `.ics`);
core ops in `crates/socialhub-web-core/src/lib.rs`; migration `0022_events_projects.sql`.
Tests: `crates/socialhub-server/tests/events_projects.rs`, unit tests in `gatherings.rs` and
`items.rs`.

## One architecture: typed root posts

An event or a project is a root post with `kind` and `revision` in its signed header
(`posts.kind = 'event' | 'project'`). Everything posts have applies unchanged:

| Part | Reused from posts |
| --- | --- |
| Signed header and body binding | `post_create`: header signature, notice signature, payload and key digests |
| Private audiences | met and close-friends audience keys (`audience_epochs`/`audience_grants`), one random content key per item, wrapped once |
| Media | the same on-device processing (three image sizes, video transcode with poster and keyframes), chunked encrypted media, `post_media` |
| Public moderation | `moderate_post`: Jev text check, CSAM hash matching, Sightengine nudity and AI detection, the "AI generated" label, held/blocked outcomes |
| Strikes and limits | `strikes.rs`, `account_restrictions`, `limits.rs` |
| Reports | `POST /reports` with `target_kind: post`; a private item discloses only its own content key |
| Deletion and GDPR | `DELETE /posts/{id}`, export and account deletion |

Feeds and profile Posts tabs keep to `kind = 'post'`; events and projects have their own lists.

## Payloads

Public items are plaintext and validated by the server; private items are encrypted, so the
shared core applies the same rules before encrypting (`items::validate_item`).

Event:

```json
{"title": "Picnic", "text": "Bring food", "starts_at": "2026-12-05T14:00:00+01:00",
 "ends_at": "2026-12-05T17:00:00+01:00", "timezone": "Europe/Berlin",
 "place": {"address": "Tempelhofer Feld, Berlin", "label": "…", "lat_e6": 52473000, "lon_e6": 13401000},
 "external": {"url": "https://lu.ma/abc"}, "media": [manifest], "interests": ["picnics"]}
```

- Times are RFC 3339 with an offset plus the host's IANA zone; the server stores UTC. An event
  lasts at most 31 days, starts at most two years ahead and must not be over.
- **A physical address is mandatory** (`422 address_required`). The alternative is
  `"online": {"url": "https://…"}` instead of `place` (`422 online_link_required`); never both.
  The apps show a gentle note when "Online" is chosen: events work noticeably better in person.
- `external`: the event lives on another platform. The person types title, description, time
  and address themselves and pastes the link. **Nothing fetches the link**: no server request, no
  preview, no scraping (legal caution). The apps show it prominently ("Tickets / details on
  lu.ma"; the host label comes from `link_host`, a local URL parse). The test
  `external_events_keep_the_link_and_nothing_fetches_it` points the link at a local listener and
  asserts that no connection ever arrives.
- Cover: at most one image or video. Interests: at most five curated ids (the interests catalog;
  the server's shape check becomes the catalog check once `interests.rs` is on main).

Project: `{"title", "text", "media": [≤10], "links": [{"url", "label"?}] (≤5), "interests"}`.

All links are `https://` only.

## Visibility

| Audience | Events | Projects | Server sees |
| --- | --- | --- | --- |
| Public (default) | ✓ discoverable by everyone, on the map | ✓ | everything |
| People you've met | ✓ | ✓ | author, time, size, audience version; not the content |
| Close friends | ✓ | ✓ | as above (the close-friends list stays hidden as for posts) |
| Invited | ✓ | — | as above, plus who is invited |

**Invited** (events only): no audience epoch. The content key is sealed (HPKE `grant_wrap`) to
the host's own receiving key (`wrapped_key`) and to each invited connection's receiving key
(`post_invites`, signed by the host over `{post_id, recipient_id, packet_digest}`). Invites go only
to active connections (`403 invite_not_connected`). Editing the list removes access and the RSVP
of anyone no longer invited; every edit uses a new content key.

Only public events get a row in `event_index` (start, end, online, coordinates, interests) for
the list order, the map and the interest filter. Private events have no plaintext time or place
on the server; the core drops those that are over after decrypting.

## Edits

`PUT /items/{id}` takes a new signed header with `revision = old + 1`, the same kind,
visibility and audience (`409 audience_change_not_allowed`; delete and recreate to change it).

- Private edits are visible at once.
- A public edit is checked again. The published version is kept in `posts.previous` while the
  check runs; until it passes, others don't see the item (seconds with the automatic check; a
  held edit waits for a person). **A blocked edit restores the previous version** (with its media,
  labels and invites, and RSVPs untouched), the rejected revision goes to `rejected_posts` under
  its own id, and it counts as a rejected attempt (posting.md "Strikes": three within 7 days, or a
  threat, are a strike).

## RSVPs and who is going (privacy choice)

`PUT /events/{id}/rsvp {status: going | interested | not_going}`, `DELETE` to leave.

- **Counts are plain**: everyone who can see an event sees how many are going. "Interested" is
  private and never counted by the server (see below).
- **Connections going / interested**: not the server's to say. `rsvp.connections_going` is always
  empty; people you met who are going or interested come from their sealed peer cards (below).

### Interested and who sees it (18 Dec 2026)

States: none → **Interested** (star) ↔ **Going** → leave. Switching replaces the other state.

- **Interested is end-to-end only.** It is stored as `i:<event id>` in the encrypted `preferences`
  record (`event_marks`, going is `g:<id>`; the newest 200), synced across the account's devices,
  and never sent to the server. "Going" on a member event still does the server RSVP (the host
  and the join flow need it); "going" on a community listing is only `joined_listings`.
  Consequence: hosts cannot notify interested people of a change or a cancellation.
- **Audience** (`event_audience` in the same record): `met` People I've met (default), `close`
  Close friends, `nobody` Only me. The newest 40 marks (joined listings count as going) travel in the
  sealed peer card (`event_marks: [{i, s: "g"|"i"}]`, like birthdays) to people in the audience only.
  Changing the audience re-issues the cards. Received marks stay on the device; the event page shows
  "Alex and 2 others you met are interested · 1 going" with avatars.
- **Calendar**: Interested also offers the calendar as tentative and free (Apple: editor with
  availability *free*; web: `.ics` with `STATUS:TENTATIVE`, `TRANSP:TRANSPARENT`). Going is busy.
  Apple finds the entry it added (stored identifier, asks for calendar access once) and updates it;
  the `.ics` keeps one UID and a higher `SEQUENCE`, so importing it again updates the entry.
- **Reminders**: Interested gets one softer reminder (the morning one; the hour before when the event
  starts early). "My upcoming events" lists Interested after Going.
- Tests: `crates/socialhub-server/tests/event_marks.rs`, `event_marks` unit tests in the core,
  `joined.spec.ts`, `event-people.spec.ts`, Apple `EventMarksTests`.
- **The host** sees everyone who answered going or interested (`GET /events/{id}/attendees`,
  `403 host_only` for anyone else).
- The server knows who answered, also for private events. That metadata is the price of plain
  counts and of connections-going; the content of a private event stays encrypted. Documented in
  the privacy policy ("Answers to events").
- Like posting (owner decision 28 Nov 2026: free for every signed-up account), any signed-up
  account may create events and projects and answer public events; guests cannot
  (`403 account_required`). Private and invited events are among connections. RSVPs end when
  the event is over.

## Joining, reminders and "My upcoming events"

Owner request (16 Dec 2026). **Join** / **Leave** is a button on the event page and on event cards
(not on your own events or past ones).

- A member's event: Join is `PUT /events/{id}/rsvp going` (above); questions and approval apply.
  Interested and Not going stay behind the round RSVP action.
- A community listing has no RSVP and no counts: joining adds its id to `joined_listings` in the
  account's end-to-end encrypted `preferences` record (core `listing_join`, at most 200, oldest
  dropped). The server cannot tell which events. The core marks `joined: true` on list and event
  views and fetches up to 20 joined listings the list's page doesn't hold.
- Guests cannot join (the button says to create an account). The demo keeps the list locally.
- Joining opens the prefilled calendar entry (Apple: `EKEventEditViewController`; web: the `.ics`
  file). Leaving does not remove a calendar entry.
- Reminders (`Joined.reminders`, web `joined.ts`): 08:00 on the day (left out before a 09:30
  start) and an hour before. The lock screen shows the title, time and the venue name of public
  events only; with the app lock on, neither title nor venue. Apple: local notifications,
  rescheduled when the list changes on launch and every 15 minutes while open. Web: only while
  SocialHub is open. A join or change made on another device reaches a phone's reminders when the
  app is next opened.
- Events tab: "My upcoming events" (the next three, any city, "Show all") tops the unfiltered
  list; in "Events nearby" further joined ones come first, then by date.
- Spaces tab: by distance within a city, saved spaces first; a saved space has its own bookmark
  pin and is never folded into a map cluster.
- `KnownNames.current()` / `knownNames()`: names of saved spaces and joined events, on the
  device only, for on-device summaries.

## Spaces: every event happens at one

An in-person event names an existing, visible space (`place.space_id`); free-text-only places are
refused with `space_required`. The shared core refuses a place without a space id before sending, and
the server checks that the space exists and is not taken down: for public events from the payload
(the id, or a unique match of the place by OSM identity or name and address within 75 m, as for
imported listings), for events whose address is kept for sign-ups from the hidden place. Online events
need no space. Private events (met, close friends, invited) keep their place inside the ciphertext, so
only the clients enforce the rule there.

- Creation (web `EventSpacePicker`, Apple `spacePicker`): search the spaces by name, address or city
  (or see the ones nearby, saved first), or "Add a new space" on the spot. A new space needs an
  address confirmed on the map and goes through the unchanged space creation, with the same
  moderation and verification. The event only stores the space id, address, label and point.
- Event page: the same space card as in the Spaces tab (photo, name, address, type) below the
  description; it opens the space page with its info and its other events. Events without their own
  picture show the space photo. Events whose address is for sign-ups only show no card.
- A community listing's old "Community listing" label became an "Open website" action
  (the event's own page, else the listing's source); the data credit stays below it.
- Existing events: migration 0128 matches them to spaces once more (`refresh_event_spaces()`); the
  view `events_without_space` lists the public events and catalog events that still have none, for review.
- The share extension on Apple hands in-person events to the app's composer (the space is chosen there).

## Address and sign-ups

Owner decision (7 Dec 2026, misuse fix 6, `docs/reports/misuse-threat-assessment.md` 3.5 and
3.15): a public event must not publish a home address next to a username.

### Who sees the address

- **Existing and imported community events keep showing their full address** (their payload has
  no `visibility`; community listings are venues).
- Creating a **public** event, the host chooses *Only people who sign up* (preselected for new
  events) or *Show it to everyone*. Editing keeps the choice and can change it.
- *Only people who sign up*: the core takes the exact place out of the signed payload. The payload
  carries `place: {visibility: "attendees", digest}`, the digest of the exact place plus a random
  32-byte salt (`nonce`, so the digest cannot be matched against the addresses in the area). The
  exact place travels beside the payload as `hidden_place` and is stored in `event_settings`.
  The server checks the digest. The host and **accepted attendees** (answered "going" on an event
  without approval, or accepted by the host) get it in the view (`place`), and the core checks it
  against the signed digest before showing it. "Interested" is not a sign-up.
- Everyone else gets an **area circle** (`area: {lat_e6, lon_e6, radius_m}`): radius **500 m**
  (`AREA_RADIUS_M`; a few city blocks, enough to plan the trip, not enough to find a door), centre
  offset from the real point uniformly within the radius (`area_centre`: `r = R·√u`, random
  angle), so the circle always contains the place. The offset is drawn **once** and kept while the
  point stays the same (an edit that moves the point draws a new one), so repeated requests cannot
  average it out. Without a map point there is no circle, only "The exact address is shown to
  people who sign up".
- Nothing else carries the place: the public index (`event_index`, used by the map and the
  duplicate check's distance filter) holds the circle's centre; the signed-out catalog and the
  duplicate check return the payload and the circle; notices carry the title only; the calendar
  file of a non-attendee has no `LOCATION`; crossposting is for posts only; reports and Jev see
  the exact place (`with_place`). Tested in `tests/event_signups.rs`
  (`an_address_for_attendees_never_reaches_anyone_else`, raw responses of `/events`,
  `/events/{id}`, `/posts/{id}`, `/people/{id}/events`, `/events/similar`, `/public/events`,
  `/public/events/similar`, `/items/notices`).
- **Private events** (met, close friends, invited): the address stays inside the end-to-end
  encrypted payload, readable by exactly the audience the host chose; the choice is not offered
  (`address_choice_public_only`). Hiding it from part of a private audience would need the host's
  device to seal the place to each accepted person later; not done (the audience is already
  people the host knows or picked).
- Maps: OpenStreetMap (web, a dashed Leaflet circle) and MapKit (Apple, `MapCircle`) draw the same
  circle; a hidden place has no "open in Maps" link.

### Who can join, and the rush guard

Owner decisions, 1 Jan 2027. Code: `crates/socialhub-server/src/event_guard.rs`, tests
`tests/event_rush.rs`.

- **Who can join** (`event_joining.who`): `everyone`, guests too (default, also for events from
  before), or `plus`: people with Plus, and guests the host has met (403 `event_plus_only` for
  others). The host sets it with a new event (`event_who` beside the signed post; the core takes
  it from `who_can_join` in the item) and changes it at any time (`PUT /events/{id}/joining {who}`;
  `GET` returns `{who, waiting, rush_until}`). Nobody who is in, or already waits, is removed.
  Every event view carries `who_can_join`.
- **Rush guard**: a *new guest* is a guest whose profile is younger than 24 hours and whom the
  host has not met. Once more than 20 new guests join one event within an hour, further new guests
  wait for the host (the same `approval: pending` as above: not going, no hidden address) until an
  hour has passed since the last join above the number. People with Plus, other accounts, people
  the host has met and older guests never wait because of the guard. Numbers:
  `limits.event_guard` (`new_guest_hours`, `new_guests`, `window_minutes`, `max_new_guests`,
  `notice_minutes`).
- **Parallel requests**: each join takes the lock on the event's `event_joining` row, so joins
  count one after the other. `event_guest_joins` keeps each new guest's join by account when they
  leave; leaving frees no place, coming back counts once, and someone who was let in does not wait
  on coming back. Rows go after about a day.
- **Host**: one in-app notice (`rush`, with the number of people waiting, no names) and one push at
  once, then at most one an hour per event while more people ask (the worker sends it). No
  `signup` notice per person during a rush.
- **Deciding together** (`POST /events/{id}/attendees/decide {accounts, decision, who?}`, at most
  5,000 ids): decides exactly the requests the host saw that still wait; later ones stay. `who`
  changes who can join in the same transaction. After accepting, joins count from zero and the
  event's number doubles (at most `max_new_guests`).
- **Asking again**: people declined together (`declined_in_bulk`) may ask again once the event is
  open again: the host set it back to `everyone`, or, when it stayed open, the rush is over and an
  hour has passed (`rsvp.may_ask_again`). Someone declined alone stays declined.

### Sign-ups: approval and questions

- `signup: {approval?: bool, questions?: [{id, text, required}]}` in the event payload (at most 10
  questions, 200 characters each, ids letters/digits). Public: validated by the server and checked
  by Jev with the rest. Private: inside the ciphertext; the request declares
  `signup: {approval, answers_required}` so the server can enforce them (it learns those two
  flags, never the questions).
- **Approval**: "going" on such an event is a sign-up waiting for the host (`approval: pending`,
  host notice `signup`). It does not count as going and does not reveal the address. The host
  accepts or declines (`PUT /events/{id}/attendees/{account} {decision}`; notices `accepted` /
  `declined`). A declined person cannot sign up again; leaving keeps the decline (as "not going",
  without answers). An accepted person stays accepted while they keep their answer.
- **Questions**: required ones must be answered (the core refuses `answers_required` before
  sending; the server refuses a "going" without answers when the event requires them). Answers
  at most 1,000 characters.
- **Answers are sealed to the host** (preferred option, chosen): the attendee's core seals
  `{question id: text}` with a fresh content key and wraps the key (HPKE, `grant_wrap`, the post-
  quantum hybrid when the host has it) to the host's receiving key, context
  `event-answers {post_id, account_id, host_id}`. The server stores `{envelope, packet}` and cannot
  read them; the host's core opens them in `attendees`. For a stranger's public event the host's
  keys come from the event record (the same public identity `/people/{id}` serves).
- **Retention**: answers are deleted when the person leaves or changes their answer, with the
  event, and **30 days after the event ends** (`answers_expire_at`, maintenance `expire_answers`).
  Public events: from the event's end (moved with edits). Private events: the attendee's device
  sends the time (end + 30 days), since the server cannot read the end. See
  `docs/legal/data-inventory.md` (`event_rsvps`, `event_settings`) and the privacy policy.

### Community-guideline check on edits

Verified 7 Dec 2026: public events and projects go through the same pre-publication check as
posts on creation and on every edit (title, description, address including a hidden one,
sign-up questions, links); until it passes, others see nothing, a blocked edit restores the
previous version (with its place and circle). Private items are end-to-end encrypted and handled
like private posts (reports only). Tests: `jev_checks_events_and_projects_on_creation_and_every_title_or_description_edit`.

## Notices (in-app banners)

`item_notices`: `invited` (new invitee), `changed` (an edit of an event you answered going or
interested, after a public edit passes its check), `cancelled` (deleted; the title only for a
public event), `signup` (to the host: someone asked to join), `accepted` / `declined` (to the
person who signed up). `GET /items/notices`, `POST /items/notices/seen {ids}`; kept 30 days.

## Calendar export

`items::event_ics` (core op `event_ics`) writes RFC 5545: UTC `DTSTART`/`DTEND` (every calendar
shows the reader's own zone), `X-WR-TIMEZONE` with the host's zone, escaped text, lines folded at
75 octets without splitting characters, `SEQUENCE` = revision, `LOCATION`/`GEO`, `URL` for an
external or online link. Generated on the device; no server endpoint.

## Moderation

Public events and projects get the full post pipeline, on create and on each edit. The text
check sees title, description, address and all links (`gatherings::moderation_text`); a link is
checked as text, never opened. End-to-end encrypted items are not scanned and get no strikes;
anyone who can read one can report it, disclosing only that item's content key; the report's
check sees the same fields.

## Duplicate check ("Is it one of these?")

While someone creates an event (web and Apple `EventComposer`, not when editing), the composer
looks for the same event already on SocialHub, 300 ms after the last keystroke once the title
has 3+ characters. It sends the typed title and, once set, the chosen start (after the person
changed the date or time; the default "tomorrow 18:00" does not count) and the map point (after
"Find on the map"). The server (`gatherings::similar_ids`) returns at most five upcoming
published public events whose title shares a word (lowercase letters/digits, 3+ characters,
a short stopword list, up to six words, `ILIKE` substring), overlapping one day around the start
and within 10 km of the point (events without a point stay in, online ones drop out once a point
is chosen), best first: most shared words, closest start, nearest place. Never private events
(they have no plain index), the reader's own or hidden ones; synthetic test accounts' events only
for other synthetic accounts. Nothing beyond what public events already show (title, time,
address/venue, cover, counts). Picking one closes the composer and opens that event's page, where
the person can join; "None of these, create mine" hides the suggestions, and creating stays
possible at any time. Signed out, `/public/events/similar` gives the same (guests cannot create
public events, but the suggestions only show public data). The demo applies the same rules to its
browser-local events (`frontend/src/lib/similar-events.ts`, Apple `SimilarEvents`).

## Limits (`limits.rs`, `docs/specs/rate-limits.md`)

Per account: events 3/min, 10/h, 20/day; projects the same; edits 10/min, 60/h, 200/day; RSVP
changes 30/min, 300/h, 1,000/day. Guests cannot create or edit events or projects.

## API

| Request | Purpose |
| --- | --- |
| `POST /posts` (header `kind`, `revision: 0`, optional `invites`) | create |
| `PUT /items/{id}` | edit (new revision) |
| `DELETE /posts/{id}` | delete (attendees get `cancelled`) |
| `GET /events?limit&interests=a,b` | upcoming events the reader may see, with `rsvp` |
| `GET /events/similar?q&starts_at&lat_e6&lon_e6` | duplicate check while creating (at most 5) |
| `GET /public/events/similar?…` | the same signed out, `/public/events` shape |
| `GET /events/{id}` | one event with `rsvp` |
| `GET /events/{id}/attendees` | host only, with approval states and sealed answers |
| `PUT /events/{id}/attendees/{account}` | host: accept or decline a sign-up |
| `PUT`/`DELETE /events/{id}/rsvp` | answer (`answers`, `answers_expire_at` for a sign-up form) / leave |
| `GET /people/{id}/events`, `GET /people/{id}/projects` | profile tabs |
| `GET /items/notices`, `POST /items/notices/seen` | banners |

Core ops (web worker and Apple, `socialhub-web-core`): `events`, `events_similar`, `event_get`, `item_get`,
`author_items`, `item_create`, `item_update`, `item_delete`, `event_rsvp`, `event_signup`,
`event_leave`, `event_attendees`, `event_decide`, `item_notices`, `item_notices_seen`, `event_ics`, `link_host`; media through
`post_media(id, index, part)` and reports through `report {kind: "post"}`.

CLI: `events`, `event-create` (`--address-for attendees`, `--approval`, `--question`,
`--optional-question`), `event-show`, `event-update`, `event-delete`, `event-rsvp`,
`event-join` (`--answer q1=…`), `event-decide`, `event-leave`, `event-attendees`, `event-ics`, `item-notices`, `project-create`,
`projects`, `project-delete`.

## Not in this increment

External-event search, arrival notifications, recurring events, co-hosts, changing an item's
audience in place, and push notifications for notices (in-app banners only).
