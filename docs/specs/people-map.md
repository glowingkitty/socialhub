# People map

Owner request: Marco, 7 Dec 2026. Web first, then Apple (iOS, iPadOS, macOS); parity.

The People map (map button in People) shows people as round photo pins. There are three kinds of
pin, each with its own badge at the pin's bottom right, so a place is never mistaken for another:

| Pin | Badge | Where | Who you see |
| --- | --- | --- | --- |
| Home | house | a home address | contacts you created with an address you saved; people whose profile address they share with you |
| Current city | crosshair | the centre of a shared city | connections who explicitly share their current city and whose city has coordinates in the app |
| Where you met | handshake (dashed ring) | the place you met | everyone you've met, at the saved place with a map point |

Home and meeting pins refer to their saved places. A current-city pin shows the city centre, with no home or meeting fallback.

## Home addresses

- **Contacts you created**: the address you saved on the contact (street search with a map
  point; typed text has no pin). Shown on the contact card and as a house pin.
- **Your own profile** (About me → Home address): optional. When you add it you choose who sees
  it: **Close friends only** (the default) or **Everyone I've met**. It is never public, never in
  the public profile, the share link or the QR-readable private profile. Shown on the map as a
  house for the people allowed.
- **Viewers** see someone's house pin and the address on their About me only if the owner allows
  it: as their close friend, or as anyone they've met when they chose "Everyone I've met". People
  you haven't met never see it.
- **Real accounts**: the address and its visibility are an owner record sealed with the account
  master key (synced to all own devices). The address travels to each allowed person inside the
  end-to-end encrypted peer card, in a field of fixed padded size on every connection's card, so
  the server cannot tell close friends from other connections by card size. A demoted friend's
  next card no longer carries it. It is no longer part of the private profile sealed with the QR
  profile key (anyone with the QR code could read that). See docs/specs/private-profile.md.
- The web demo keeps the address in browser storage and treats close friends as mutual.

## Where you met

- Every person you've met gets a pin at the place you met, when that place has a map point (a
  place picked nearby or from search; a typed name has none). Your linked private record wins
  over the profile's place; contacts you created use their own meeting place.
- One place per person: the first meeting (the place both of you agreed on; "where we met" is
  shared end to end between the two people, last edit wins, docs/specs/chat-where-met.md).
- **Tap** shows a small card: the name, "You met at …" and the date and time when saved, and
  **View profile**, which opens the profile (focus moves to it). Home pins open the profile at
  once, as before.
- Only the two people who met can see it: it comes from your own encrypted contact record or
  the peer card, never from the server in plaintext.

## Legend and filters

- A legend over the map (under the top bar on phones, centred at the top on wide screens) names
  the kinds with their badges and toggles each one (**Home**, **Current city**, **Where we met**, `aria-pressed`).
  Only kinds that exist get a toggle. The choice is remembered on this device
  (`socialhub.peopleMapLayers`, switch states only; nothing when all are on).
- Clusters: nearby pins merge into a numbered cluster as before. The cluster's badges say what
  it holds: a house at the bottom right, a handshake there alone or at the top right next to the
  house. The current-city badge sits at the top left. People sharing a city remain selectable
  from their cluster when zooming cannot separate them.

## Privacy

- Coordinates stay in memory and device storage: never in URLs, logs or the layer preference.
- Location privacy rules are unchanged: no live location, no visiting markers, no inferred home.

## Code and tests

- Web: `frontend/src/lib/people-map.ts` (`mapPins`, `visibleProfileAddress`,
  `sharedProfileAddress`, `meetingPlaceOf`, layers), `components/PeopleMap.tsx` (badges, tap
  card, cluster kinds), `components/PeopleMapLegend.tsx`, `components/OwnAbout.tsx`
  (`HomeAddressSection`, visibility), `components/ProfileCards.tsx`.
- Tests: `frontend/tests/unit/home-address-map.spec.ts`, `frontend/tests/flows/people-map-met.spec.ts`,
  `home-address-map.spec.ts`, `people-map-pins.spec.ts`.
- Apple: SocialHubKit `PeopleMapPins` (`PeopleMap.swift`), the app's People map view and Own
  About home address section; see apple/README.md.
