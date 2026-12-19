# Conferences: venues, parent events and imported schedules

Status: owner request 19 Dec 2026 (first user: 40C3 Chaos Communication Congress, Hamburg,
27–30 Dec 2026). Everything is generic; a conference is one config file.

Code: `crates/socialhub-server/src/conference_feeds.rs` (config, parsers, importer, queries),
migration `0129_conferences.sql`, worker hook in `worker.rs`, CLI `conference-sync`,
configs in `catalog/conferences/*.json`. Runbook: `docs/runbooks/add-conference.md`; skill
`.agents/skills/add-conference/SKILL.md`. Tests: `crates/socialhub-server/tests/conferences.rs`,
unit tests in `conference_feeds.rs`.

## Model

| Thing | Where | Shown |
| --- | --- | --- |
| **Venue space** | `spaces.kind = 'venue'`, `active_from`/`active_until` | On the Spaces map and list only while `now` is inside the window (conference dates ± the config's `map_days_around`). Its page, and the event's space card, work all year. |
| **Parent event** | `community_events` row, `parent_id IS NULL`, `conference_id` set | Like any event: map, lists, search. One per conference, at the venue space. |
| **Sub-event** (talk, workshop, self-organised session) | `community_events` row with `parent_id`, `feed_id`, `external_id` | Only as the schedule on the parent's page and in search. Never a map pin, never in `GET /events`. |
| **Ticket required** | `item.ticket_required: true` (payload key, any event, member or imported) | A "Ticket required" badge on cards and pages. Sub-events inherit it from the config. |

IDs of imported events are UUID v5 (`is_event_id`) over `socialhub:conference:<conference>/<feed>/<external id>`
so the same feed item always has the same id. The external id is the feed's stable id (`guid` in
Frab/Pretalx, `UID` in iCal), never the numeric id, slug or time. **Stars survive time and room changes** because
Interested/Going marks are end-to-end keyed by event id (`event-marks`) and the id does not change.

## Config entry (`catalog/conferences/<id>.json`)

```json
{
  "id": "40c3", "name": "40C3: Chaos Communication Congress", "short_name": "40C3",
  "description": "…", "timezone": "Europe/Berlin",
  "starts_at": "2026-12-27T00:00:00+01:00", "ends_at": "2026-12-31T00:00:00+01:00",
  "ticket_required": true,
  "venue": {"id": "<new UUID>", "title": "Hamburg Messe", "category": "Event venue",
            "address": "Messeplatz 1, 20357 Hamburg", "city": "Hamburg", "country": "DE",
            "lat_e6": 53562300, "lon_e6": 9975600, "website": "https://…", "map_days_around": 1},
  "source": {"name": "…", "url": "https://…", "licence": "… (optional)", "attribution": "Schedule data: …"},
  "feeds": [
    {"id": "official", "format": "frab_json|frab_xml|ical", "url": "https://…", "kind": "official",
     "page_url": "https://…/event/{slug}/", "moderation": "check"}
  ],
  "interval_before_minutes": 60, "interval_during_minutes": 15, "interests": []
}
```

- `page_url` is the event's OWN page in the source. Placeholders: `{slug}`, `{guid}` (external id), `{id}`;
  iCal feeds use the item's `URL` property when it has one.
- `kind`: `official` or `self_organised` (shown as a label; self-organised content is user-generated).
- `moderation`: `check` (default) sends changed title/description text through the existing
  moderation pipeline (`moderation_flow::check`, context `public_post`); anything but "allow" is held
  hidden. `trusted` skips the model for a feed the operator has reviewed. Hold or pending sessions are
  invisible to every endpoint.
- Nothing about a specific conference lives in code.

## Import rules (deterministic, no AI)

Hourly before the event (`interval_before_minutes`), every 15 minutes from one day before the start
until one day after the end (`interval_during_minutes`); the worker asks `due()` every cycle and the
CLI `socialhub-server conference-sync [--force] [--config DIR] [--only ID]` (staging: `scripts/staging.sh CONFIG conference-sync --force`) runs the same code. Conditional requests
(ETag/Last-Modified). A failed or empty fetch changes nothing and is recorded in `conference_feeds`.

- Imported events belong to the feed: read-only in the app, the feed always wins (every field is
  overwritten each run). No claiming.
- Matched by stable id (above): upsert, idempotent; an unchanged item writes nothing (content hash).
- **Changed time or room**: `revision` + 1 and `last_change` = `{kind: "time"|"room"|"time_room", at, previous: {starts_at, ends_at, room}}`.
- **Disappeared from a healthy feed**: marked cancelled (`cancelled_at`), never deleted; reappearing restores it
  (`kind: "restored"`). Safety: if the feed returns no items, or fewer than half of the known ones,
  nothing is cancelled and the feed is flagged `suspicious` (a truncated file must not cancel a conference).
  A feed item with `STATUS:CANCELLED` (iCal) cancels at once.
- **No time at all**: hidden (`scheduled = false`) until the feed gives one. **No room**: shown, "Room to be announced".
- Sessions end at least a minute after they start; maximum 31 days; texts are bounded; URLs https only.

### Who is notified (privacy decision)

Stars are end-to-end encrypted, so the server does not know who starred a session and cannot notify them. The
server instead publishes the change on the session (`imported.revision`, `imported.change`, `cancelled`).
Each device compares it with its own marks (Interested and Going, also joined listings) and tells the
person: an in-app banner on the session and a local notification (Apple) for a starred session that was cancelled, moved or got a new room.
The device remembers the last revision it announced.

## API (public and signed-in variants return the same shape; guests may read)

| Request | Purpose |
| --- | --- |
| `GET /events`, `GET /public/events` | parent events appear in `community_events` with `conference: {…}`; sub-events never |
| `GET /events/{id}` | one event; imported sub-events carry `imported` |
| `GET /events/{id}/schedule`, `GET /public/events/{id}/schedule` | `{conference, sessions: [view…], generated_at}`; the parent's whole programme, cancelled ones included (`cancelled`), unscheduled and held ones left out |
| `GET /events/search?q=&limit=`, `GET /public/events/search` | up to 50 upcoming events whose title, speakers, room, track or text contain every word (min. 2 characters), sub-events included, each with `conference` |
| `GET /spaces`, `GET /public/spaces` | venues only while active; each space has `kind` (`community`\|`venue`) |

`conference` summary: `{id, name, short_name, parent_event_id, ticket_required, timezone, starts_on, ends_on, session_count, source: {name, url, licence?, attribution}}`.

An imported sub-event view (`GET /events/{id}`, schedule, search):

```json
{"id": "…", "kind": "event", "visibility": "public", "body_access": "available",
 "item": {"title": "…", "text": "…", "starts_at": "2026-12-27T10:35:00Z", "ends_at": "…", "timezone": "Europe/Berlin",
          "place": {"space_id": "…", "label": "Hexenhaus", "address": "…"}, "parent_event_id": "…",
          "ticket_required": true, "room": "Hexenhaus", "track": "…", "session_type": "Workshop", "speakers": ["…"],
          "cancelled": false},
 "listing_source": {"name": "…", "url": "<this event's own page in the source>"},
 "imported": {"feed_kind": "official", "revision": 3, "cancelled": false,
              "change": {"kind": "time", "at": "…", "previous": {"starts_at": "…", "ends_at": "…", "room": null}},
              "page_url": "…"},
 "conference": { … }, "space_id": "…"}
```

`room` is `null` when unknown (clients say "Room to be announced").

## Moderation, terms, attribution

Imported text passes the unchanged moderation pipeline when it changes (see `moderation`). Each conference config names
the source, its licence and the attribution line; clients show "Schedule data: …" with the link on the parent's
page and the footer on every imported event:

> Imported automatically. Organising this? Change it at the source, and updates appear here within about 15 minutes.

with a link to the event's own page. 40C3: no explicit data licence has been published for the Hub/Fahrplan
feeds (checked 19 Dec 2026: no licence in the feeds, OpenAPI info, wiki or headers; `robots.txt` allows the 2026
paths; the feeds are public, unauthenticated static files with CORS `*`). The config attributes the CCC Congress
Hub and links the source; before relying on it beyond Congress, ask the Hub team (hub@cccv.de).

## Apps

- Parent page: dates, venue space card, ticket badge, attribution, the schedule (days, rooms, search field), "Add the
  conference as Going/Interested first to star sessions" until the parent is marked.
- Starrable sessions: only when the parent is marked Going or Interested (`event-marks`). Starred sessions show in
  "My upcoming events", get the usual reminders, and the people you met who starred it show as "Alex is interested in this
  talk" (same audience rules as event interest).
- Search finds sessions (marked "At 40C3 · ticket required").
- Watch: joined items.
