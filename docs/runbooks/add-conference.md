# Add a conference

A conference is one JSON file. No code changes. Behaviour and API: `docs/specs/conference-schedules.md`.
The worker fetches the feeds (hourly before the event, every 15 minutes from a day before the first day until a day
after the last); nothing here uses a model except the moderation check of the imported text.

## 1. Find the feeds and the rules

For each machine-readable schedule collect:

- the feed URL and format: Frab/Pretalx `schedule.json` (`frab_json`; v1 days/rooms and the flat v2 `events` list both work),
  Frab `schedule.xml` (`frab_xml`) or iCal (`ical`; UTC `DTSTART`/`DTEND`, `UID`, `LOCATION`, `URL`, `STATUS:CANCELLED`);
- the stable item id: `guid` (Frab/Pretalx) or `UID` (iCal). Never the numeric id, slug or time. It is hashed into the event id, so
  stars and Interested marks survive time and room changes;
- the event's OWN page in the source (`page_url` with `{slug}`, `{guid}`, `{id}`; iCal uses the item's `URL` when there is one);
- whether the feed is official or self-organised (`kind`), and whether you reviewed it (`"moderation": "trusted"`, otherwise every changed text is checked);
- the data terms: licence, required attribution, rate-limit advice, whom to ask. Put the licence and the credit line in `source`
  (`licence`, `attribution`). If the source publishes no licence, say so in the pull request and ask the organisers before the launch.
  Poll with the built-in conditional requests; never faster than the config's intervals.

Check the feed for yourself: `curl -sI <url>` (ETag/Last-Modified), then count items and look for items without a room or time.

## 2. Write `catalog/conferences/<id>.json`

Copy `catalog/conferences/40c3.json` (Chaos Communication Congress, the worked example) and change:

| Field | Notes |
| --- | --- |
| `id` | lowercase letters, digits, `-`; part of every event id, so never change it later |
| `name`, `short_name` | the short name is used in "At 40C3 · ticket required" |
| `timezone` | IANA name, informational (feeds carry offsets or UTC) |
| `starts_at`, `ends_at` | RFC 3339 with offset; the parent event spans exactly this (at most 31 days) |
| `ticket_required` | the badge on the parent and on every session |
| `venue` | a real address with coordinates; a **new random UUID** as `id` (`uuidgen`); `map_days_around` days before/after during which it shows on the Spaces map |
| `source` | organiser name, page URL (https), `licence`, `attribution` ("Schedule data: …") |
| `feeds[]` | `id` (never change), `format`, `url`, `kind`, `page_url`, `moderation` |

`socialhub-server conference-sync --config catalog/conferences --force --only <id>` validates the file and runs it (on staging:
`scripts/staging.sh <config> …` as for other server commands, with the folder baked into the image at `/usr/local/share/socialhub/conferences`).

## 3. Verify before merging

1. Unit-test any new parsing quirk next to the parser tests in `crates/socialhub-server/src/conference_feeds.rs`
   (sample entries in the test fixtures; keep real names out of other conferences' tests).
2. `scripts/e2b.sh rust-test -p socialhub-server --test conferences` for the behaviour suite.
3. On staging run `conference-sync --force --only <id>` and check the printed stats: `added` roughly equals the feed size, `held`
   is small, `suspicious` is false, `skipped` only lists entries without id/title.
4. Open the parent event in the web app and the iOS app: dates, venue card, ticket badge, schedule by day and room, "Room to be
   announced" for entries without a room, search for a word from a title, the attribution line and the footer link of one session.
5. Re-run `conference-sync --force`: `unchanged` equals the count (idempotent).

## 4. Operating it

- `conference_feeds` (table) shows each feed's last attempt, success, status (`ok`, `not_modified`, `suspicious`, `error`), error and
  item count. `suspicious` means the feed shrank by more than half or came back empty: nothing was cancelled; look at the source.
- A session that is missing from a healthy feed shows as cancelled (never deleted). A held (moderation) session is invisible until the
  text changes or an operator sets `moderation_state='allowed'`.
- After the event the worker stops fetching; the parent and sessions drop out of the lists when they are over.
- The venue stays a normal space page all year, but is on the map only inside its window.
