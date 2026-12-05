# Community spaces in Europe

Built on 5 December 2026 with `scripts/community-catalog/build-spaces.mjs`. The manifest
[`catalog/community-spaces-europe.json`](../../catalog/community-spaces-europe.json) lists
hackerspaces, makerspaces, fab labs and queer community centres in Europe, and includes the 19
hand-checked German spaces from [the December catalog](community-catalog-december-2026.md)
with their IDs and texts unchanged. It has no events.

Each listing holds facts only: name, address, city, country, pin, official website and
category. The description is one sentence we write from a template ("Hackerspace in
Leipzig.", "Queer community centre in Cologne."). Nothing is copied from a source's prose, and
no photos or logos are used.

## Sources, licences and how we comply

| Source | Licence or terms | Used for | How we comply |
| --- | --- | --- | --- |
| [OpenStreetMap](https://www.openstreetmap.org/copyright) through the [Overpass API](https://dev.overpass-api.de/overpass-doc/en/preface/commons.html) | [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/) | Most listings: name, address, pin, website, category tags | The app must show "© OpenStreetMap contributors" on every listing that has an OpenStreetMap source (its `sources` say so), following the [attribution guidelines](https://osmfoundation.org/wiki/Licence/Attribution_Guidelines). The manifest is a derived database: we offer it under ODbL on request, and publish it under ODbL when the project goes public. Nine Europe-wide queries (one per tag filter), one after another, with a generic User-Agent; a second public instance is tried when the main one is at capacity. |
| [Nominatim](https://nominatim.openstreetmap.org/) | OpenStreetMap data, ODbL 1.0; [usage policy](https://operations.osmfoundation.org/policies/nominatim/) | Missing city, postcode or street for some pins; pins for the reviewed supplement | At most one request per second, generic User-Agent, every answer cached. When Nominatim fills a fact, the OpenStreetMap object it came from is added to `sources`. |
| [Wikidata](https://www.wikidata.org/) (SPARQL) | [CC0 1.0](https://www.wikidata.org/wiki/Wikidata:Copyright) for structured data | Hackerspaces, makerspaces, library makerspaces, fab labs and LGBT community centres; closure dates; links to OpenStreetMap | No conditions; we still list the item in `sources`. One query per run. |
| SpaceAPI endpoints from the [SpaceAPI directory](https://github.com/SpaceApi/directory) | The directory repository has no licence file (GitHub reports none) and [spaceapi.io](https://spaceapi.io/) states no terms. Each endpoint is a JSON file a space publishes about itself for machines to read. | Name, pin, address and website of spaces that publish an endpoint | Treated as operator-published facts (`"licence": "operator-published facts"`); only facts are taken. The directory itself is used only as the list of endpoint URLs. An unreachable endpoint never removes a place. |
| Operator websites | Facts the operator publishes | The 19 hand-checked spaces; four Berlin queer centres in the reviewed supplement | Address facts only, linked as the listing source. |
| [hackerspaces.org wiki](https://wiki.hackerspaces.org/) | No licence stated: the site's rights information is empty and its [copyright page](https://wiki.hackerspaces.org/HackerspaceWiki:Copyrights) is an unfinished redirect; the [disclaimer](https://wiki.hackerspaces.org/HackerspaceWiki:General_disclaimer) names no terms | Only to remove places it marks closed, planned or suspended | It never adds a listing or a fact and is not listed as a source. |
| [fablabs.io](https://fablabs.io/) | The [terms](https://fablabs.io/tos) give users a licence to use the platform and give fablabs.io a licence to show contributed content; there is no open data licence | Not used | Fab labs come from OpenStreetMap and Wikidata instead. |

### map.all.space

[Map all spaces](https://mapall.space/) is a hobby map. Its [FAQ](https://mapall.space/faq.php?menu=faq)
says it builds the map from the SpaceAPI directory, the fablabs.io lab list, a Quebec fab lab
list and the hackerspaces.org wiki, and keeps no database of its own. The site states no terms
or data licence ([about page](https://mapall.space/about.php?menu=about)); its source code is
[GPL-3.0](https://github.com/zeno4ever/map-all-spaces), which covers the code, not the data.
Reuse is therefore not clearly allowed, so we did not download or scrape it. We use its
underlying open sources instead: the SpaceAPI endpoints directly, and OpenStreetMap and Wikidata
in place of fablabs.io and the hackerspaces.org wiki, whose terms do not allow reuse either
(see the table). Its duplicate rule (200 m and a similar name) is the same as ours.

## Countries

Geographic Europe: the EU and EEA, the United Kingdom, Switzerland, the Balkans, Ukraine,
Moldova, the microstates and the Crown dependencies (54 areas, see `COUNTRIES` in the script).
Russia, Belarus and Turkey are left out: most of their area or population is outside Europe or
their data could not be checked. Cyprus is included as an EU member. Spain and Portugal include
the Canary Islands, Azores and Madeira; France and the Netherlands are limited to their European
territory, Norway includes Svalbard. Every pin must lie in its country's bounding box; the
OpenStreetMap country comes from the country boundary the object lies in.

## Rules

**Categories.** Exactly one of Hackerspace, Makerspace, Fab lab or Queer centre.

- OpenStreetMap: `leisure=hackerspace` (also `club`, `craft` or `amenity` set to
  hackerspace, makerspace or fablab). `hackerspace=fablab` or "fab lab" in the name gives Fab
  lab; `hackerspace=makerspace` or "maker" in the name gives Makerspace; the rest are
  Hackerspace. Queer centres are `amenity=community_centre` or `social_centre` with
  `community_centre:for` naming LGBTQ people (at most two other groups, such as youth), or
  `lgbtq=primary|only`; offices and social facilities with `lgbtq=primary|only` only when the
  name says centre, house, café or similar. Bars, clubs and counselling-only offices are not
  centres.
- Not listed although tagged: repair-café events, radio studios, kink and fetish venues, a
  residential trailer site, and one centre whose OpenStreetMap address is out of date (the
  operator lists new rooms; the supplement has them).
- Wikidata: instance of hackspace (Q1032372), makerspace (Q45820240), library makerspace
  (Q19893104), fab lab (Q1390062) or LGBT community center (Q2945640).
- SpaceAPI: Fab lab or Makerspace by name, otherwise Hackerspace.
- The 19 hand-checked spaces keep their category.

**Closed and planned places are dropped** when any source says so: OpenStreetMap `end_date`
in the past, `opening_date`/`start_date` in the future, `disused`, `abandoned`, `closed`,
`demolished`, `construction` or `proposed` tags, `opening_hours=closed`, or a name saying
closed/former; Wikidata dissolved (P576), end time (P582), official closure (P3999) or a
closed state of use (P5817); hackerspaces.org status closed, planned or suspended (matched
within 200 m and a similar name, or the same website and a similar name). Wikidata items
without coordinates are skipped.

**Duplicates are merged** when two records are within 200 m and have similar normalised names
(accents, punctuation and words such as "e.V." removed; one name contains the other, half the
words match, or the letter pairs are 60 % alike), have the same website host within 3 km
(host plus path for shared hosts such as GitHub or berlin.de), or are linked by ID (the
OpenStreetMap `wikidata` tag, or Wikidata's OpenStreetMap node, way or relation ID). The
merged listing keeps every contributing source. The primary source is chosen in the order
hand-checked, operator supplement, OpenStreetMap, SpaceAPI, Wikidata; the most complete address
among the merged records is used. A final pass removes any remaining pair with the same
normalised name within 200 m.

**Addresses.** Street, house number, postcode and city when known. When no source has a city
or street, Nominatim's reverse lookup fills them; a street is only taken together with a house
number (otherwise it would be the nearest road), so some listings show only postcode and city.

**IDs.** A v4-format UUID from SHA-256 of the most stable key: the existing ID, else the
OpenStreetMap type and ID, the Wikidata QID, the SpaceAPI URL or the website host. Re-runs
give the same ID while that key stays the same; OpenStreetMap comes first because nearly every
place has an OSM object and gaining a Wikidata link later is common. Saves follow the ID.

**Websites** are kept only when they use https, as the server requires.

## Result (5 December 2026)

1,317 listings in 34 countries; 325 combine more than one source. 15 covered areas have no
listing (AD, AL, BA, CY, FO, GG, GI, IM, JE, LI, MC, MD, ME, SM, VA).

| Country | Hackerspace | Makerspace | Fab lab | Queer centre | Total |
| --- | ---: | ---: | ---: | ---: | ---: |
| AT | 21 | 7 | 2 | 6 | 36 |
| BE | 13 | 17 | 6 | 9 | 45 |
| BG | 2 | 0 | 0 | 0 | 2 |
| CH | 32 | 6 | 12 | 2 | 52 |
| CZ | 6 | 2 | 1 | 0 | 9 |
| DE | 185 | 70 | 27 | 37 | 319 |
| DK | 5 | 6 | 4 | 1 | 16 |
| EE | 4 | 0 | 0 | 0 | 4 |
| ES | 45 | 12 | 15 | 13 | 85 |
| FI | 17 | 1 | 2 | 4 | 24 |
| FR | 233 | 10 | 144 | 35 | 422 |
| GB | 28 | 18 | 10 | 10 | 66 |
| GR | 10 | 2 | 1 | 1 | 14 |
| HR | 5 | 1 | 0 | 0 | 6 |
| HU | 4 | 1 | 1 | 0 | 6 |
| IE | 2 | 1 | 1 | 1 | 5 |
| IS | 1 | 0 | 4 | 0 | 5 |
| IT | 28 | 8 | 20 | 15 | 71 |
| LT | 2 | 0 | 0 | 1 | 3 |
| LU | 3 | 0 | 0 | 1 | 4 |
| LV | 1 | 0 | 0 | 1 | 2 |
| MK | 1 | 0 | 0 | 0 | 1 |
| MT | 1 | 0 | 0 | 0 | 1 |
| NL | 22 | 9 | 3 | 5 | 39 |
| NO | 9 | 4 | 0 | 1 | 14 |
| PL | 11 | 1 | 3 | 4 | 19 |
| PT | 4 | 1 | 2 | 4 | 11 |
| RO | 1 | 0 | 0 | 0 | 1 |
| RS | 3 | 0 | 0 | 0 | 3 |
| SE | 10 | 5 | 0 | 4 | 19 |
| SI | 3 | 0 | 0 | 0 | 3 |
| SK | 1 | 1 | 0 | 1 | 3 |
| UA | 3 | 1 | 0 | 0 | 4 |
| XK | 3 | 0 | 0 | 0 | 3 |
| **All** | 719 | 184 | 258 | 156 | 1317 |

**Berlin: 34 listings** (12 hackerspaces, 12 makerspaces, 10 queer centres, no fab lab), among
them c-base, xHain, CCC Berlin, AFRA, Heart of Code, Spline, IN-Berlin, MotionLab, Happylab,
FabLab Neukölln, TuDo, TüftelLab, the four library makerspaces and Futurium Lab; queer
centres: Sonntags-Club, Mann-O-Meter, Schwulenberatung Berlin, Lesbenberatung, RuT, TrIQ,
Lambda::BB, Casa Kuà, Village.Berlin and the Sprühlinge youth corner. The Schwules Museum is a
museum and not listed.

**Per source** (a listing counts once for each source it has):

| Source | Primary source of | Contributes to |
| --- | ---: | ---: |
| OpenStreetMap (incl. Nominatim) | 1,224 | 1,311 |
| Wikidata | 32 | 278 |
| SpaceAPI | 38 | 187 |
| Operator websites | 23 | 23 |

Raw records: 1,267 OpenStreetMap objects, 282 Wikidata items, 191 SpaceAPI endpoints with a
pin in Europe (45 of 257 directory endpoints did not answer), 19 hand-checked spaces and 4
supplement centres. Dropped: 69 Wikidata items without coordinates, 12 Wikidata items closed
(P576/P582), 12 places hackerspaces.org marks closed, 44 coworking offices or shops without a
workshop, 20 repair cafés, 5 studios, 4 kink venues, 22 general halls tagged LGBTQ by mistake
and 24 reviewed exclusions. One SpaceAPI space (B4CKSP4CE) has no country and is skipped.

## Checks

- `--check` passes: unique v4 IDs, all 19 hand-checked IDs present (a separate comparison shows their original fields unchanged), every
  listing has a primary source, licence and `sources` including the primary, fields within the
  server limits, https URLs only, pins inside their country, and no two listings with the same
  normalised name within 200 m.
- Two offline builds from the same cache give byte-identical files.
- Spot check of 15 random listings (France 7, Germany 4 including one SpaceAPI-only space in
  Berlin, Great Britain 2, Italy 1, Spain 1): each still exists in its source with the same name and pin,
  none carries a closing date or disused tag, and an independent reverse lookup puts every pin
  in the listed city (for one Welsh village Nominatim names only the county). Two are only
  loosely what the category promises, because OpenStreetMap tags them as hackerspaces: a
  company's digital training centre near Paris and an amateur radio club in Wetzlar.

## Known gaps and limits

- Whether a place is still open is only as current as its sources. Nothing checks opening by
  visiting websites; an unreachable SpaceAPI endpoint is not treated as closed.
- Coverage follows OpenStreetMap tagging. France has many tiers-lieux tagged as hackerspaces
  (233 listed as Hackerspace); Great Britain, Ireland, Poland and south-eastern Europe look
  thin compared with the hackerspaces.org wiki, which we may not use to add places. London has 6.
- Category is inferred from tags and names; some makerspaces appear as Hackerspace and vice
  versa. The hand-checked FabLab Neukölln and FabLab München keep their Makerspace category.
- Queer centres depend on `lgbtq`/`community_centre:for` tags, which are used unevenly and
  sometimes wrongly. Youth groups and counselling centres with their own rooms are included;
  bars, clubs, kink venues and offices are not. Outside Berlin, queer centres were not checked
  on their websites.
- 69 Wikidata items have no coordinates and are skipped unless OpenStreetMap has them.
- 291 listings have no website, either none is known or it is http only.
- Some addresses are only postcode and city (no house number in any source).
- City names follow the sources' local spelling ("Köln", "Gent", "Praha").

## Import format

Each space carries `licence`, `sources`, `country` and an optional `website` besides the fields
the December manifest has (migration 0040). The apps show every listing's sources as a data
credit, "Data: © OpenStreetMap contributors (ODbL), Wikidata (CC0)", next to the source link.
The manifest is marked `complete_spaces`: importing it removes community listings (never
member spaces) that are no longer in it, so closed places leave the apps. Overpass requests go
only to overpass-api.de (the public mirror run by VK is not used).

## Refresh

Re-run monthly:

```sh
node scripts/community-catalog/build-spaces.mjs --out catalog/community-spaces-europe.json
node scripts/community-catalog/build-spaces.mjs --check catalog/community-spaces-europe.json
git diff --stat catalog/community-spaces-europe.json   # review added, removed and moved listings
scripts/staging.sh CONFIG catalog-import < catalog/community-spaces-europe.json
```

The build takes about 20 minutes the first time (Nominatim at one request per second) and a
minute when the lookups are cached. `--offline` rebuilds from the cache. Listings that leave
the manifest are deleted by the import (with their saves), so review removed IDs in the diff
first: a listing whose OpenStreetMap object was replaced gets a new ID.
