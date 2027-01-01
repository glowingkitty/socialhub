# Home

Owner request (Marco, 1 January 2027): "it adapts basically during the day … a reason why I should
check out the home screen multiple times a day". Status: the picking logic exists
(`crates/socialhub-home`, tests on a fixed clock). Web (`?home=on`) and Apple (`-SHHome on`) screens are behind a switch.

Home is the first tab: Home, People, Events, Spaces, Chats. Posts keeps its screen and links
(`#posts`, `/profile/own/posts/…`, post pushes, widget) without a tab, reached through "More posts".

## One decision, on the device

`socialhub_home::call("plan" | "visitor" | "catch_up", json)` gets local data and the clock and
returns ids and reasons, never sentences. Web runs it as WASM (`scripts/build-home.sh`), Apple
through `socialhub-apple-core`. The server learns neither the order nor what was shown, tapped or
suggested. `History` (current and previous picks, catch-up days, hidden cards) is private: sealed on
the device, never synced; new storage goes into `docs/legal/data-inventory.md`.

- **States**, first match wins: checked in; nobody yet; the day after an event where you met
  people; a day without plans; else morning (6:00), afternoon (12:00), evening (18:00 to 6:00).
- **Picks** stay for their part of the day. The next part prefers others, if there are others. A
  new post of a close friend, a reply and a check-in count at once; the client waits with redrawing
  while someone scrolls or touches.
- **One card per person** on one Home. Rows in Recent chats are not cards.
- **Top three**: an answer you owe and a birthday are never lower (not while checked in).
- **Catch up**: one order for Home and the reminder: close friends, then people met in person,
  then other contacts; longest quiet first, from 14 days. A reminder booked for today is also Home's
  pick. Home repeats a person after 14 days at the earliest, if others are left.
- **Chat first** outside 9:00 to 21:00 where they are. People share city and country names only, so
  clients pass every offset that is possible there; all must fit, and unknown means chat first.
- **Near you**: at most 7 days ahead and 50 km away; an event without a known place is left out.
- **Hide**: "Not now" until Home's next day (6:00), "Don't suggest again" for good.

## Visitors without an account

Eight pictures, one or several; "Apply filters" sets the app's own interest filter. A pick is a
catalogue category with its interest ids. `/public/events` and the other public lists load whole and
are narrowed on the device, so the picks are never sent: do not use `/public/events?interests=`.

After "Apply filters" the picks are **not** shown at the top of Home (Marco, 1 January 2027, second
correction): no chips and no filter button there. They are seen and changed only in the existing
filter menu, opened by the button at the bottom left, which shows that filters are on and how many,
as in the other sections (web `.filter-fab[data-active]` and `.filter-count`, Apple
`FloatingButtons.swift`). One pick counts as 1, however many interests it stands for; none shows no
mark. Web and Apple alike.

### Finer topics

Marco, 1 January 2027. Tapping a picture opens a row below the grid: "Crafts: what exactly?" and up
to four topics of that picture, those with an event, person or place near the chosen city, most
first; fewer than two, no row. Counted on the device by `visitor` (`topics`), from the lists the page
already has. Rows show for the two pictures tapped last; a chosen topic stays chosen when its row
closes, and goes when its picture is taken back. Optional: a picture alone is everything in it, with
topics only these. Each topic counts as one in the filter's number, and the filter menu shows them.

## Joining an event without an account

Marco, 1 January 2027. The shared first step "Introduce yourself" (built with the scan flow) opens
through `requireLocalProfile("event", { host })`, once; Home and the event page only call it. `host`
stays false until the guest's name and picture reach the host sealed.

- The server takes "going" from a guest on public events: three new ones in seven days
  (`guest_event_limit`), and counts answers per address.
- Others learn only the number. `/events/{id}/attendees` is the host's, `connections_going` is empty,
  and a guest's row has no name. People who have met the guest see them through the encrypted cards.
- A public calendar's entry is remembered on the device only. Both kinds are kept sealed
  (`lib/guest-joins.ts`); calendar entries move into the account's list after signing in.
