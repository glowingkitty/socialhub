# Communities, 40C3 and project updates

The branch covers the Communities rename and migration, parent events and their schedules, the 40C3 import, staged creation, and project references, mentions and media grids. The database migration keeps existing community IDs and saves. Shared addresses have stable city and street keys.

## Congress schedule

The 40C3 snapshot has 305 entries from the [official Congress iCalendar](https://api.events.ccc.de/congress/2026/ical/events/). It covers both the [curated Fahrplan](https://fahrplan.events.ccc.de/congress/2026/fahrplan/) and the [Congress Hub programme](https://events.ccc.de/congress/2026/hub/en/schedule/). Refresh it with `node scripts/community-catalog/build-40c3.mjs` after room assignments change. The snapshot keeps titles, schedules, room assignments and links to source pages.

| Glowing Kitty meetup | Hamburg local time | Room |
| --- | --- | --- |
| [Social Media Without Enshittification](https://events.ccc.de/congress/2026/hub/en/event/social-media-without-enshittification-meetup/) | 27 December, 15:00–16:00 | TBD |
| [AI and Mental Health](https://events.ccc.de/congress/2026/hub/en/event/ai-and-mental-health-meetup-overload-job-worries-a/) | 28 December, 17:30–18:30 | TBD |
| [Onesie Makers](https://events.ccc.de/congress/2026/hub/en/event/onesie-makers-meetup-sew-your-own-cosy-outfit/) | 29 December, 16:00–17:00 | TBD |
| Gentrification | Unscheduled draft, date and time needed | Venue and room needed |

The gentrification meetup is a catalog draft while a matching entry is absent from the public Hub. It stays out of the public schedule.

## Verification and follow-ups

- The project gallery can page through older posts the reader can already see. Dedicated indexing across the whole public catalogue is still open. Older plain-text project handles resolve against projects already available to the client.
- Community detail pages show each address. Live map pins require coordinates, and new demo communities still use the sample map point. The map follow-up was sent to the map task.
- The web imports the same public Congress snapshot as the native app. The snapshot needs refreshing when the Hub changes.
- The Foundation package built. Native app archive and simulator evidence are pending. Pending parity and allowed differences are recorded in Apple’s README.
- The coordinated chats are Events and Spaces map thumbnails, Signup and Shared Tags, and Space and Event Mentions. Their existing map behavior and mention wire IDs remain compatible.
