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

- **Counts are plain**: everyone who can see an event sees how many are going and interested.
- **Connections going**: each reader gets only *their own active connections* who answered
  "going" (`rsvp.connections_going`), computed by the server, which already knows the
  connection graph and the RSVPs. Nothing new is revealed to the server, and nobody gets a list
  of strangers.
- **The host** sees everyone who answered going or interested (`GET /events/{id}/attendees`,
  `403 host_only` for anyone else).
- The server knows who answered, also for private events. That metadata is the price of plain
  counts and of connections-going; the content of a private event stays encrypted. Documented in
  the privacy policy ("Answers to events").
- Like posting (owner decision 28 Nov 2026: free for every signed-up account), any signed-up
  account may create events and projects and answer public events; guests cannot
  (`403 account_required`). Private and invited events are among connections. RSVPs end when
  the event is over.

## Notices (in-app banners)

`item_notices`: `invited` (new invitee), `changed` (an edit of an event you answered going or
interested, after a public edit passes its check), `cancelled` (deleted; the title only for a
public event). `GET /items/notices`, `POST /items/notices/seen {ids}`; kept 30 days.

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
| `GET /events/{id}/attendees` | host only |
| `PUT`/`DELETE /events/{id}/rsvp` | answer / leave |
| `GET /people/{id}/events`, `GET /people/{id}/projects` | profile tabs |
| `GET /items/notices`, `POST /items/notices/seen` | banners |

Core ops (web worker and Apple, `socialhub-web-core`): `events`, `events_similar`, `event_get`, `item_get`,
`author_items`, `item_create`, `item_update`, `item_delete`, `event_rsvp`, `event_leave`,
`event_attendees`, `item_notices`, `item_notices_seen`, `event_ics`, `link_host`; media through
`post_media(id, index, part)` and reports through `report {kind: "post"}`.

CLI: `events`, `event-create`, `event-show`, `event-update`, `event-delete`, `event-rsvp`,
`event-join`, `event-leave`, `event-attendees`, `event-ics`, `item-notices`, `project-create`,
`projects`, `project-delete`.

## Not in this increment

External-event search, arrival notifications, recurring events, co-hosts, changing an item's
audience in place, and push notifications for notices (in-app banners only).
