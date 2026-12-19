---
name: add-conference
description: Add a conference (venue, parent event, imported schedule feeds) to SocialHub with one config file and deterministic checks. Use when asked to add Congress-like events, a Pretalx/Frab/iCal schedule or a new conference.
---

# Add a conference

Follow `docs/runbooks/add-conference.md` end to end; the model, import rules and API are in
`docs/specs/conference-schedules.md`. Worked example: `catalog/conferences/40c3.json`.

1. Research the feeds with `curl` (formats, stable ids, the event's own page URL pattern, licence/terms). Never guess a licence;
   say what you could not verify. Do not use AI to produce schedule content: the importer is deterministic.
2. Write `catalog/conferences/<id>.json` (new UUID for the venue, `source.licence` and `source.attribution`). Nothing
   conference-specific goes into code; a new feed quirk gets a parser unit test in `crates/socialhub-server/src/conference_feeds.rs`.
3. Use
   `scripts/e2b.sh rust-test -p socialhub-server --test conferences` for behaviour and a staging `conference-sync --force --only <id>`
   for the real feed. Quote the printed stats.
4. Look at the result in the web app and in the Apple app (parent page, schedule, search, ticket badge, footer), capture screenshots
   with the proof tooling, and report which source terms still need the organisers' answer.
