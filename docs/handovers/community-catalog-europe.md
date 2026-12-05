# Handover: community spaces across Europe, upcoming events, honest empty states (5 Dec 2026)

Owner request: far more real spaces, Events empty in the Apple app, confusing empty texts.

## Spaces

1,317 community listings in 34 countries, live on staging. They're labelled as community listings,
with their source and no creator account (decision of 4 Dec kept).

| Category | Count |
|---|---|
| Hackerspace | 719 |
| Fab lab | 258 |
| Makerspace | 184 |
| Queer centre | 156 |

By country: FR 422, DE 319 (185 hackerspaces, 70 makerspaces, 27 fab labs, 37 queer centres),
ES 85, IT 71, GB 66, CH 52, BE 45, NL 39, AT 36, FI 24, PL 19, SE 19, DK 16, GR 14, NO 14, PT 11,
CZ 9, HR 6, HU 6, IE 5, IS 5, EE 4, LU 4, UA 4, LT 3, RS 3, SI 3, SK 3, XK 3, BG 2, LV 2, MK 1,
MT 1, RO 1. Berlin: 34 (12 hackerspaces, 12 makerspaces, 10 queer centres).

- Sources and licences:
  - OpenStreetMap (ODbL, credited in the apps)
  - Wikidata (CC0)
  - SpaceAPI endpoints (facts the spaces publish themselves)
  - operator websites for four Berlin queer centres
  - map.all.space has no data licence, so only the open sources behind it were used
  - the hackerspaces.org wiki has no licence either; it's used only to drop closed places
  - fablabs.io's terms aren't open; not used
- Details: [community-spaces-europe.md](../reports/community-spaces-europe.md).
- Refresh: monthly, with `scripts/community-catalog/build-spaces.mjs`. The manifest is
  `complete_spaces`, so closed places leave on import; review removed ids in the diff first.
- App:
  - Spaces loads the 500 listings nearest to the current city.
  - Each listing shows "Community listing", Website, the source link and a credit line
    ("Data: © OpenStreetMap contributors (ODbL), Wikidata (CC0)").
  - Migration 0040 adds the licence, sources, website and country fields.

## Events

- **Why Events were empty in the Apple app:** TestFlight builds up to 202612040342 (`21912ec`) are
  older than community events. The server and core (`7746e2d`) and the Apple app (`6962d5e`) only
  added them on 4 Dec.
  - The guest path read only `events` from `/public/events`.
  - The core's `events` op didn't include community listings.
  - The old Apple empty text said "No events match your search." for every empty list.
- Builds 202612041311 and later show them.
- Staging, server and web were never the cause: every server image since 4 Dec serves them.
- Simulator, build Mac, 5 Dec (`3ed78d67`):
  - guest Events and Spaces passed on iPhone 17
  - signed-in passed on iPad
  - the other two device runs failed in test steps only; fixed in `f734b120`
- 154 upcoming events (5 Dec 2026 – 24 Feb 2027) from the spaces' own public ICS feeds, with the
  source linked and no creator. Details: [community-events.md](../reports/community-events.md).
- The xHain, CCC Hamburg and Munich Maker Lab feeds are kept although their hosts' robots.txt says
  `Disallow: /`: the spaces advertise these feed URLs in their SpaceAPI. RuT Berlin is excluded
  (its imprint forbids reusing its database).

## Empty states (web and Apple, profile tabs included)

- The map never shows "No matching places".
- "No events/spaces match your search." only shows with a search, an interest or the Interested
  filter.
- Otherwise "There are no events yet." / "There are no spaces yet."; own profile tabs show
  "You haven't added any events yet. Tap + to create one."; the + stays available.

## Tests

- `E2B frontend passed 3d0229b61694 1m37s`, `E2B rust-lint passed 3d0229b61694 1m49s`.
- E2B server tests on `3d0229b`: the new `community_spaces_carry_attribution_sort_by_distance_and_prune`
  passed.
  - `similar_events_suggest_public_events_by_title_date_and_place` failed the same way on the base
    `fe012a2`; fixed on main in `1ea2958` by another chat.
- `E2B playwright failed(1) 3d0229b61694`: only `community.spec` "post and comments survive reload",
  from the Posts change (another chat). The new `gathering-empty-states` spec passed.
- Import checks: `build-spaces.mjs --check` and `build-events.mjs --check` passed (unique ids, the 19
  reviewed listings unchanged, source and licence on every entry).
- Kit: `GatheringEmptyTests` compiled locally. UI: `LiveCatalogUITests` (above).

## Apple

- Parity: same texts, credit line, Website link, nearest-500 spaces and no map message.
  - Allowed differences: Apple Maps tiles, "this device" wording.
- TestFlight 0.2.0 (202612050736), uploaded by another chat from `89e5541`, contains all of this work.

## Tooling found on the way

- `apple/scripts/mac-check.sh` exited silently in step 4 because the build Mac no longer had an
  "iPhone 17" simulator. It now creates the missing device (`3ed78d67`).
- The UI test result bundles hold the test account's environment. They were deleted on the Mac and
  locally after reading.
