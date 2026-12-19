# People: default order and where you are shown

Owner request, 12 Dec 2026. Goal: help people meet new people while staying in touch with the
people they've met.

## Default order (People, sort "Nearby", no search)

1. **In town now**: people you've met who are in your city now but don't live there (visiting you),
   or, while you are visiting another city, everyone you've met who is in that city. Close friends
   first. Kicker: "Visiting Berlin" at home, "People you've met in Hamburg" while away.
2. **New people** you haven't met yet: one section per city, nearby first (circle e of
   `circle-order.ts`, kickers "New people nearby" / "New people"); more interests in common first
   inside each section.
3. **People you've met who live here**: close friends first, then the others; saved contacts whose
   card city is here.
4. People you've met in other cities (circles c and d, one section per city).

The demo filler (placeholder profiles) still follows every real profile in its own groups.
"Nearby" means the same city or within 50 km (`NEARBY_KM`). Your city is the one you are shown
around (below), else your home city. A connection's city now is what they share (below), else
their home city. Saved contacts share no presence and are never "in town now".

Code: web `frontend/src/lib/people-order.ts`, Apple `SocialHubKit/PeopleOrder.swift`; the same
cases in `frontend/tests/unit/people-order.spec.ts` and `PeopleOrderTests.swift`.

## Fresh faces (discovery)

Owner request, 19 Dec 2026. With more users the page must not look the same on every visit. The base
ranking (distance, then shared interests) stays; only **step 2 (new people)** changes, on this device:

- **Seen enough**: someone shown in the top 12 new people on 3 visits without being opened, followed
  or messaged sinks 8 places inside their section per extra visit (at most 32). Interacting once ends
  it for good.
- **Mixed in**: 2–3 (by the visit's seed) never-shown profiles from the 30 places below the top 6 join
  the first new-people section at positions 2, 4 and 6. Nobody is pulled from further down, so
  relevance stays.
- **A visit** is People coming into view after 30 minutes out of sight (or the first time in the
  app session). The order is a pure function of the visit's seed and the impressions as they were
  when the visit began; the mixed-in profiles are remembered for the visit. So nothing reshuffles
  while scrolling, the cache → network update merges in place, and the next visit looks different.
- **Untouched**: In town now, any section above the new people (such as "At <event> now"), people you
  met, the filler. Not applied with a search, a filter or Discover/A–Z.
- **Privacy**: the impressions, the visit count and the tip state are one sealed record on the device
  (web IndexedDB `socialhub-discovery-v1`, AES-GCM non-extractable key; Apple `people-discovery.sealed`,
  key in the Keychain, this device only). They are never sent, never synced, and go with sign-out,
  account deletion, "Remove this device's data" and an account change. At most 500 people, 90 days.
- **Filter tip**: from the third visit that showed a list, once per account, a bubble beside the round
  filter button (bottom left): "Tap here to find people who share your interests", with "Got it".
  Dismissing it, opening the filters at any time or already using a filter ends it; it stays up for
  the rest of that visit, never again after. Not for guests.

Code: web `frontend/src/lib/people-discovery.ts`, `components/PeopleFilterTip.tsx`; Apple
`SocialHubKit/PeopleDiscovery.swift`, `Features/People/PeopleDiscoveryStore.swift`,
`PeopleFilterTipView.swift`; the same cases in `frontend/tests/unit/people-discovery.spec.ts` and
`PeopleDiscoveryTests.swift`.

## Where you are shown (privacy first)

- **Home city**: set once in About me (city level only).
- **Current city**: this device notices when you are somewhere else. Apple: CoreLocation with
  reduced accuracy (about 3 km) when you allow it. Web: browser geolocation, or a city picked by
  hand. The position is rounded on the device to a 0.05° grid (about 5 km) before anything else
  sees it; only that rounded point is turned into a city and area name (Apple: the system's
  geocoder; web: Photon reverse lookup, fixture cities offline). The rounded point stays on the
  device to draw the map circle.
- **Shared**: only the names (`city`, `area`, `country`) plus `source` (`device`/`manual`) and a
  time, in the end-to-end encrypted private profile (core `profile_location_set`). Only people who
  hold your profile key, the people you've met, can open it. The server stores an opaque envelope
  and never gets coordinates; the core refuses any coordinate field in a location
  (`invalid_location`). The location sits beside `shared` in the envelope plaintext, so older
  clients still open the rest of the profile.
- **Manual override**: always possible. A manual pick turns "Update when I travel" off until you
  tap "Use my location" again. "Back in <home city>" clears what you share.
- "Update when I travel" checks at most every 30 minutes when People opens, and only when the
  permission is already granted (never a prompt by itself).

## UI

At the very top of People, above requests and the section captions, in the caption (kicker)
style: "Shown around Berlin Mitte". Tapping it, or pulling the list down past its top (instead of
pull to refresh; on desktop: keep scrolling up at the top), reveals a panel with a map showing the
anonymised circle (about 2.5 km for an area, 9 km for a city), the privacy note, "Use my
location", a city or area search, "Back in <home>", "Update when I travel" and the home city with
a link to change it. "Pull down to change where you're shown" shows under the line on the first
two visits, and not again once the panel was opened.

Web `components/PeopleLocation.tsx`, `lib/own-location.ts`; Apple `PeopleLocationView.swift`,
`OwnLocation.swift`. Tests: `frontend/tests/flows/people-location.spec.ts`,
`PeopleLocationUITests.swift`.
