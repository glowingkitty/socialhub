# Upcoming community events (December 2026 – February 2027)

Built on 5 December 2026 by `scripts/community-catalog/build-events.mjs` into
[`catalog/community-events-upcoming.json`](../../catalog/community-events-upcoming.json): 154
events, 5 December 2026 to 24 February 2027. That is the 12 hand-checked events from
[`community-germany-2026-12.json`](../../catalog/community-germany-2026-12.json) (same IDs) plus
142 events from iCalendar feeds that the spaces publish themselves. Each listing has no creator
account and links to its source.

## Rules

- **Facts only.** We copy the event title, start and end time and use the space's own address and
  pin. The `text` is a short neutral sentence the script writes from the title ("Meetup at
  c-base.", "Workshop at Stratum 0."). No descriptions, images, attachments, organiser names or
  contact data are copied. No `media` or `external` keys; `source.url` is the event page given in
  the feed (https only), else the space's public calendar page.
- **Window:** from the run date (00:00 Berlin) to 28 February 2027 (`--from`, `--until`).
- **Recurrence:** RRULE subset (DAILY, WEEKLY, MONTHLY, YEARLY with INTERVAL, COUNT, UNTIL, BYDAY
  with ordinals, BYMONTHDAY, BYMONTH, BYSETPOS), EXDATE and RECURRENCE-ID overrides; anything else
  is skipped. At most **4 occurrences per series or per repeated title**. Per source at most 30
  events for Berlin spaces and 8 elsewhere; first occurrences of every series are taken before
  repeats, so a capped source keeps its variety.
- **Skipped:** all-day entries, `STATUS:CANCELLED`, `CLASS:PRIVATE/CONFIDENTIAL`, titles or notes
  marking cancelled, private, internal, members-only, plenum, board, cleaning, room-booking,
  school-group or tentative events, online-only events, events whose location names another
  postcode or city, and entries longer than 16 hours.
- **Times:** converted from each entry's TZID (floating times use the calendar zone) to ISO-8601
  with the offset of the space's zone (`Europe/Berlin`, `Europe/Vienna`, `Europe/Zurich`).
  Missing end: 2 hours.
- **IDs:** version-5-format UUID from SHA-1 of `ics:<feed URL>#<UID>#<starts_at>`; stable across
  re-runs (checked: an offline re-run produces an identical file).
- **Dedupe:** same title (ignoring punctuation and a trailing note in parentheses), start and
  address; the existing 12 events win.

## Sources

All feeds are the space's own calendar, advertised in its SpaceAPI `feeds.calendar` entry or on its
website. Terms checked on 5 December 2026 (imprint/disclaimer and robots.txt). No checked page
forbids reading or reusing event facts; the conclusions below cover our narrow use (facts plus a
link back).

| Source (city) | Feed | Terms checked | Conclusion | Events |
| --- | --- | --- | --- | --- |
| xHain hack+makespace (Berlin) | `https://files.x-hain.de/remote.php/dav/public-calendars/Yi63cicwgDnjaBHR?export` | [contact/imprint](https://x-hain.de/en/contact) | No reuse terms. Feed host's robots.txt is Nextcloud's default `Disallow: /` (see below). | 30 (+2 existing) |
| c-base (Berlin) | `https://www.c-base.org/calendar/exported/events.ics` | [impressum](https://www.c-base.org/impressum) | No reuse terms; no robots.txt rules. | 26 (+1 existing) |
| Attraktor (Hamburg) | `https://wiki.attraktor.org/Calendar.ics` | [disclaimer](https://wiki.attraktor.org/Attraktor_Wiki:General_disclaimer) | Wiki text is CC BY-NC-SA 3.0; we copy no text, only facts. robots.txt allows the feed. | 2 (+1 existing) |
| CCC Hamburg (Hamburg) | `https://cloud.hamburg.ccc.de/remote.php/dav/public-calendars/QJAdExziSnNJEz5g/?export` | [imprint](https://hamburg.ccc.de/imprint/) | No reuse terms; the site itself offers the feed for subscription. Nextcloud default robots.txt. | 8 |
| MuCCC (München) | `https://api.muc.ccc.de/events/public.ics` | [contact](https://muc.ccc.de/de/contact) | No reuse terms; no robots.txt rules. Entries marked "Access: intern" skipped. | 8 |
| Munich Maker Lab (München) | Google Calendar public `basic.ics` (id `lbd0aa2rlahecp7juvp35hd0k0`) | [imprint](https://munichmakerlab.de/imprint/) | No reuse terms. Google's robots.txt disallows crawling of calendar.google.com (see below). | 6 (+1 existing) |
| C3D2 (Dresden) | `https://c3d2.de/hq.ics` | [impressum](https://c3d2.de/impressum.html) | No reuse terms ("Copyright ist Aberglaube"). | 3 |
| Chaosdorf (Düsseldorf) | `https://chaosdorf.de/~derf/cccd.ics` | [impressum](https://chaosdorf.de/impressum/) | No reuse terms; wiki content is public. | 8 |
| Stratum 0 (Braunschweig) | `https://stratum0.org/kalender/events.ics` | [impressum](https://stratum0.org/wiki/Stratum_0:Impressum) | No reuse terms. | 8 |
| Das Labor (Bochum) | `https://das-labor.org/termine.ics` | [impressum](https://wiki.das-labor.org/w/LaborWiki:Impressum) | Wiki is CC BY 3.0 DE; robots.txt allows the feed. | 8 |
| CCC Darmstadt (Darmstadt) | `https://api.chaos-darmstadt.de/public.ics` | [impressum](https://www.chaos-darmstadt.de/impressum/) (rendered by script) | No reuse terms found. "Vereinsfreitag" is members-only and skipped. | 7 |
| Netz39 (Magdeburg) | `https://www.netz39.de/feed/eo-events/events.ics` | [impressum](https://www.netz39.de/impressum/) | Standard clause: the operators' *works* need consent to copy. Facts (title, time) are not works; we copy no text. | 8 |
| CCC Wien / Metalab (Wien) | `https://c3w.at/calendar/c3w.ics` | [impressum](https://c3w.at/impressum/) | No reuse terms. | 5 |
| realraum (Graz) | `https://status.realraum.at/ics/local_events.ics` | [impressum](https://realraum.at/impressum) | No reuse terms. | 7 |
| CCC Basel (Muttenz) | `https://ccc-basel.ch/feeds/termine.ics` | [kontakt](https://ccc-basel.ch/pages/kontakt.html) | No reuse terms. | 8 |

Per city: Berlin 62, München 16, Hamburg 12, Düsseldorf 8, Magdeburg 8, Braunschweig 8, Bochum 8,
Muttenz (Basel) 8, Graz 7, Darmstadt 7, Wien 5, Dresden 3, Köln 2 (Berlin, Hamburg, München and
Köln include the existing 12).

**robots.txt on calendar hosts.** The Nextcloud hosts (xHain, CCC Hamburg) and
calendar.google.com (Munich Maker Lab) answer `Disallow: /` for all agents. These are generic host
defaults against crawling; the feeds are single URLs the spaces publish for subscription (SpaceAPI
`feeds.calendar`). We fetch each once per run with a generic user agent and follow no links. If
robots.txt should be read strictly, drop these three feeds (−44 events; Berlin falls to 32).

## Spot checks (5 December 2026)

Checked against the spaces' own pages: xHain Open Monday 7 Dec 19:00–22:00 and Neurodivergent
Crafting Night 15 Dec, Jugend Chillt 18 Dec, QubesOS Meetup 25 Dec (x-hain.de calendar); MuCCC
Public Tuesday 8 Dec 19:00 (wiki: second Tuesday, 19:00); CCC Hamburg Selfhosting Usergroup
10 Dec 19:42 and Digitale Selbstverteidigung 8 Dec 19:00 (hamburg.ccc.de); C3D2 QueerFem-Tag
13 Dec 14:00–18:00 and Reticulum meetup 15 Dec 19:00 (c3d2.de); CCC Basel Gesellschaftsspielrunde
16 Dec 18:30 and Chaostreff 22 Dec 18:30 (termine page); realraum Queer Filmabend 6 Dec
17:00–23:59 (event page); Stratum 0 Malkränzchen, Mondays 18:00 until 22 Dec (Termine page);
Chaosdorf Freitagsfoo 11 Dec (event page). All matched.

## Refresh

Re-run weekly (events end and new ones appear; IDs stay stable):

```sh
node scripts/community-catalog/build-events.mjs            # fetch, cache, write the manifest
node scripts/community-catalog/build-events.mjs --check catalog/community-events-upcoming.json
scripts/staging.sh CONFIG catalog-import < catalog/community-events-upcoming.json
```

`--offline` re-uses the raw feeds cached in `.local/community-catalog/sources/events/`. `--check`
validates offline (unique version-5 IDs, the 12 existing IDs present unless ended, required fields,
`ends_at` after `starts_at`, no `media`/`external`, https sources, starts within the window) and
exits non-zero on failure. Review titles in the diff before importing: the skip list is a
heuristic.

## Not used

- **RuT – Rad und Tat (Berlin, queer community centre):** has a working feed
  (`https://rut-berlin.de/events.ics`), but its imprint forbids reproducing information or data,
  storing it in databases or publishing it without consent. Excluded; would need written consent.
- **CCC Berlin, AFRA, Motionlab, Happylab, FabLab Neukölln (Berlin), Sonntags-Club, Schwulenberatung,
  Lesbenberatung:** no public iCalendar feed or machine-readable calendar found (blog posts or
  HTML/JS-only pages). Not scraped.
- **FabLab Karlsruhe:** feed works, but every entry in the window was a members' plenum.
- **Dezentrale (Leipzig), DingFabrik and C4 (Köln):** no feed found; the existing hand-checked
  DingFabrik event stays.
- **Other SpaceAPI feeds** (Bremen, Hannover, Jena, Essen, Halle, Potsdam, Amersfoort and more)
  work but were left out to keep the list focused; add them to `FEEDS` if wanted.
