# Check-ins: "I'm here" at events and spaces

Status: owner request (Marco, 19 Dec 2026), needed for 40C3 (27–30 Dec 2026). Server, shared core,
web and Apple (iOS/iPadOS/macOS). Related: [events-projects.md](events-projects.md) (Going and
Interested), [community-spaces-and-membership.md](community-spaces-and-membership.md) (saved
spaces), [push-notifications.md](push-notifications.md) (sealed previews),
[live-activities.md](live-activities.md).

Rule of thumb: **nothing about where you are leaves the device until you tap "I'm here"**, and
the strongest-privacy choice is always the default.

## A. Event check-in

### When it is offered
- For events the account **joined (Going) or marked Interested**, from **15 minutes before the start
  until the end**. A sub-event (a conference talk) checks in to its **parent** event
  (`parentEventId`): you are "at 40C3", not "at a talk".
- Only one event check-in at a time; checking in somewhere else ends the earlier one.
- Once per event: it stays valid until the event ends and then ends by itself, or earlier with
  **I left**. After "I left" the offer comes back (you may return), but nothing nags.
- Settings → Check-ins → off: no offers, banners or Live Activities at all.
- Only the **active account** can be checked in. Switching accounts ends the outgoing account's
  check-ins (event and space) and its Live Activities (`endCheckinsForAccountSwitch`, called from
  the multi-account "leave container" hook).

### Where it is offered
- **iPhone: a Live Activity** (Lock Screen and Dynamic Island) for the upcoming or ongoing event,
  with **I'm here** (an App Intent; it runs without opening the app) and **Not now**. It is the
  primary nudge, so there is no push for this. iOS lets the app start a Live Activity only while
  it is in the foreground, so it starts when the app is opened during the window or up to 2 hours
  before the event starts (the 1-hour reminder notification covers an app that isn't opened). Before
  the window it shows the event, its space (only for public events with a visible address), the
  times and a countdown to the start, with **Navigate** (the default maps app, Settings →
  Appearance); it changes to "on now" with **I'm here** by itself at start − 15 min through the
  activity's stale date. Tapping it opens the event. No title or place while app lock is on. It stays until the event ends. A Live Activity lasts at most 8 hours, so
  for a longer event the app replaces it with a fresh one shortly before that limit while it is in
  the foreground, and the next time the app is opened after it expired a fresh one starts (also on
  each day of a multi-day event). A swiped away activity doesn't return before its planned end; "Not
  now" dismisses it for that day. After a check-in the activity shows "You're checked in"
  with **I left**, until the end of the day's part of the event or the event's end.
- **Everywhere (web, iPad, Mac, and iPhone when the Live Activity was dismissed)**: a banner at the
  very top of People: "Your event is on now – did you arrive?" with **Check in**.
- **Check in** (banner) opens the event in the standard bottom sheet with an "I'm here" button and
  one line: "People at this event can see you're here; people you've met see it first."

### Who sees it
- The server keeps `event_checkins(account_id PK, event_id, ends_at)`. The server learns "this
  account is at this event" only after the tap, and drops the row when the event ends.
- People → at the very top, above the distance-sorted list: **"At 40C3 now"** (the event's name),
  shown only to an account that is **itself checked in** to that event (you see who's here only
  when you're here too):
  1. people you've **met** (active connections) who are checked in, then
  2. other checked-in attendees, **sorted by shared interests** (computed on the device with your
     own public and private interests; the server never sees the private ones).
- **Public profiles only**: an account that is not listed in the People directory is never shown in
  the list, not even to people it met. Entries carry the directory's public fields only, never a
  location: the card says "at the event".

### API
| Request | Answer |
| --- | --- |
| `PUT /events/{id}/checkin {"starts_at"?, "ends_at"?}` | `{"event_id","ends_at"}`; `409 checkin_closed` outside the window |
| `DELETE /events/{id}/checkin` | `{"ok":true}` ("I left") |
| `GET /me/checkin` | `{"checkin": {"event_id","ends_at"} \| null}` |
| `GET /events/{id}/checkins` | `{"people":[directory entry + "met"], "count"}`; `403 not_checked_in` |

The window comes from the server's own record when it has one (a public event's `event_index`, a
community listing's `community_events`, both mapped to their parent); for an event the server can't
read the time of (private events, events bundled in the apps such as 40C3 before the conference
import lands) the client sends `starts_at`/`ends_at`, which must cover now (−15 min) and end within
31 days. Core ops: `event_checkin {id, starts_at?, ends_at?}`, `event_checkout {id}`,
`event_checkin_own`, `event_checkins {id}`. Rate limit: 30 check-ins per account per hour.

## B. Space check-in

### Detection (on the device only)
- **iOS**: region monitoring (geofences, 150 m) for the account's **saved spaces**, at most 20 at a
  time (the system limit; the 20 nearest to the last known position, otherwise the first 20).
  Needs location access **Always**, asked only when the person turns on "Nearby saved spaces" in
  Settings → Check-ins. The regions and the position stay on the device: **the server learns
  nothing until the tap**. Never automatic: always one tap.
- Near a saved space: a Live Activity **"At xHain? I'm here"** when the app is in the foreground.
  When iOS wakes the app in the background for a region entry it may not start a Live Activity,
  so the app shows a local notification "At xHain?" with **I'm here** and **Not now** instead (no
  server, no push).
- **Web, iPad, Mac**: the People banner "You're near xHain – check in?" when the app is opened and
  the device's location (only if the person already allowed it; the web never asks for it here)
  is within 150 m of a saved space. The position is compared on the device and never sent.
- Settings → Check-ins → per space: **Don't suggest here** (no geofence, no banner for that space).

### The tap
- After **I'm here**, the first time only, the app asks **who to tell**, with the strongest-privacy
  option preselected: **Nobody** (no one is told; you only see it yourself) / **People I've met** /
  **Close friends**, plus an opt-in **Also send a notification** toggle (off). The answer becomes the
  default (Settings → Check-ins → Default audience, which can be changed any time; before the first
  check-in it reads People I've met, no notifications, as the owner asked, but the first ask still
  preselects Nobody). Later check-ins use the default without asking.
- It ends after **3 hours**, when the device leaves the geofence (iOS), or with **I left**.
  Whichever comes first.

### Who sees it (without the server learning who saved what)
- Saved spaces are never shown to anyone. The server keeps the saves for the Spaces tab
  (`space_saves`), but check-ins must not use them: routing by them would tell the server who is at
  which space and who belongs to which community. So the check-in travels **only inside the peer card**, which is already sealed per
  connection (like birthdays and event marks): `{"space_checkin": {"s": space id, "u": until ms}}`,
  only for connections in the chosen audience.
- Each recipient's device shows it (People → "At xHain now") **only if it saved that space itself**
  and it hasn't expired. A recipient that didn't save the space never shows it. The space id does
  reach that recipient's device in the sealed card; it is not shown and not kept past the expiry.
- The server sees only that a card changed (as for any card update).

### Notifications (opt-in)
- The sender's device seals a short preview to each audience device
  (`GET /push/recipient-keys?people=<ids>`, active connections only), the same HPKE as message
  previews: `{"v":1,"from":"Anna","checkin":{"s":"<space id>","t":"xHain","u":<until ms>}}`, and
  sends `POST /checkins/notify {"people":[…], "previews":{device_id: sealed}}` (at most 100 devices,
  3 per hour).
- **Apple**: the server sends each device a **background push** (`apns-push-type: background`,
  `content-available`, priority 5) with only the sealed preview. The app wakes, opens it with the
  device's notification key, and raises a **local notification** "Anna is at xHain" only if that
  space is saved and not muted for check-ins. A visible alert can't be used: the Notification
  Service Extension may not drop an alert without Apple's filtering entitlement
  (`com.apple.developer.usernotifications.filtering`, granted on request), so the server would
  show "Someone checked in" to everyone in the audience, including people who never saved the
  space.
- **Limitations (honest)**: iOS delivers background pushes on its own schedule (it may delay or drop
  them, especially in Low Power Mode or when many arrive), and never to an app the person force-quit.
  The check-in itself still shows in People with the next card sync.
- **Web**: no push. A browser must show something for every push (Safari ends the subscription
  after three silent ones), and the service worker can't know whether the space is saved without
  a copy of the private list outside the encrypted store. Web shows space check-ins in People.

### Settings (Settings → Check-ins; web and Apple)
- **Check-ins** on/off (default on).
- **Default audience** for space check-ins: Nobody / People I've met (default) / Close friends;
  **Also send a notification** (default off).
- **Nearby saved spaces** (iOS: geofences, asks for Always location access; web: compare when the
  app opens, only with location already allowed). Default off.
- Per saved space: **Don't suggest here**.
- Stored in the encrypted preferences (`checkin_settings`), synced to the account's devices.

## Data
| What | Where | Who can read it | Kept |
| --- | --- | --- | --- |
| Event check-in (event id, end) | server `event_checkins` | the server; checked-in public attendees see your public card | until the event ends or "I left" |
| Space check-in (space id, until, audience, notify) | encrypted preferences `space_checkin`, peer cards for the audience | own devices; the audience's devices | 3 h at most |
| Check-in settings | encrypted preferences `checkin_settings` | own devices | until changed |
| Geofences, position | iOS Core Location on the device | nobody else | while saved and enabled |
| Check-in notification | sealed preview in a background push | the recipient device | not stored |
