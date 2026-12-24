# The place picker

Status: in progress (owner, 23 Dec 2026). One picker for posts, chats, projects and events,
replacing the map-first "Where is this post from?" picker in those places (the contact form's
"Where did you meet?" keeps its own picker).

## What people see

- A bottom sheet "Add a place" that looks like the "@" list (docs/specs/chat-mentions.md): a
  search field on top with a map button beside it, then sections with icon and thumbnail:
  **Here now**, **Events**, **Spaces**, **Only the city**, **Other places** (map search) last.
  Before anything is typed each section shows 3 rows, afterwards 6.
- **Nothing is preselected.** One tap on a row chooses it and closes the sheet; there is no
  second confirm button. Enter in the search field takes the first row.
- **Order** (owner, 23 Dec 2026):
  1. Here now: the event that is on now at your position (yours first when several are on, as
     at Congress), then the space you are in (within 120 m). Without your position: events you
     joined (going, interested) that are on now.
  2. Events: on now (yours, then the others), then soon (within 12 h), then later; within each,
     yours first, then by name match, distance and start. Ended events only when searched for.
  3. Spaces: yours (saved, been there), then by name match and distance.
  4. "Only the city: Berlin" — a row of its own, since it reveals less than an exact place.
  5. Other places from the map search.
  6. Projects only: "Use “my kitchen”" takes the typed words as they are, always last. Enter
     picks it only when nothing else matches. Opt-in with the kind `text`.
- The map moves behind the map button, for choosing a point by hand ("Use this point").
- The choice lands as a card with thumbnail and ×, like photos and projects. In a chat it first
  lands as a card in the message field, so nothing is sent by accident.

## Privacy

- Your position is used only as before: after permission, either granted earlier or when you
  tap "Show what's near me". It is compared with the events and spaces on the device; place
  searches go to the same map search as before and reveal no more than before.
- For a project, typing searches only the lists on the device. The words go to the map search
  only after a tap on "Search the map for …", since a project's place is often private.
- The lists are the ones the device already holds (Spaces and Events pages); no new request
  carries the post, chat or query.
- Non-public posts keep the place and the event or space link inside the encrypted body.

## What a post carries

`place_ref`: `{kind: event|space|place|city, id?, name, city?, public}`. The Buffer text rule
(a closing "📍 at <name>" line, the SocialHub link only for public events and spaces) is the
core's `crosspost::buffer_text`; the composer's "Also posting via Buffer" panel shows its result.

## Implementation

- Web: `frontend/src/lib/place-choices.ts` (ranking, `placeRef`), `PlaceChooser.tsx`
  (`open`, `purpose`, `allow`, `onPick(PlaceChoice)`, `onClose`, `city`, `photoPosition`).
- Apple: `SocialHubKit/PlaceChoices.swift` (the same rules), `Features/Common/PlaceChooser.swift`.
- Tests: `frontend/tests/unit/place-choices.spec.ts`, `frontend/tests/components/place-chooser.spec.ts`,
  `PlaceChoicesTests`.
