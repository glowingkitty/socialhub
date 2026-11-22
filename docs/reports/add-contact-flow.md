# Add-contact flow — 2026-11-21

Implements Marco's add-contact wireframes after the quick-add prototype test
("it works, testing idea done"). Frontend-only UI dummy: browser storage, no
backend, no encryption or sync. The platform-link parser and input classifier are
TypeScript stand-ins that mirror the Rust core's `signal_contact` rule; production
parsing belongs in the shared Rust core (`crates/socialhub-client-core`).

**Try it:** [socialhub-ui-demo.vercel.app/#people](https://socialhub-ui-demo.vercel.app/#people) →
tap **+** (bottom right), or open [/#add_contact](https://socialhub-ui-demo.vercel.app/#add_contact) directly.

## Flow

**Layout.** On viewports ≥900px, **+** on People opens the side-by-side view
("People nearby in Berlin" grid left, add-contact panel right); the **+** is hidden
while it is open and returns via **‹ People** or after saving. Phones get a full-screen
view with **Close**.

**Scan screen** (Figma 13:623 / 189:2787). The coloured top area *is* the camera view:
full width from the top edge down to the wireframe's curved bottom edge, with the square
scan guide centred in it and the heading and Close (desktop: ‹ People) overlaid on a
subtle gradient for contrast. The camera is requested only while this screen shows and
is released when it closes or a code is read. The screen always fits the viewport
without scrolling (`100dvh`, so Safari's toolbars count): it is a flex column whose
camera area takes the remaining height (minimum 200 px, 144 px on very short screens),
while the explanation, search field, "Or" and the bottom sheet keep the wireframe's
spacing — on a 390×812 frame exactly the wireframe positions (camera 0–489, explanation
y507, search y559, "Or" y679, sheet y720). Heading "Tap via NFC or scan QR code" (NFC is
a placeholder). "Scan the QR code from SocialHub or from another social app or" and one
field, **Search SocialHub username**, which:
- searches the demo SocialHub people (selecting one opens the existing "You found …"
  connection-request confirmation; nothing private is shared),
- detects pasted platform links (Instagram, WhatsApp, Signal, Telegram, generic) and
  SocialHub profile links,
- for a bare username or phone number shows round **Signal / Telegram / Instagram /
  WhatsApp** buttons to pick the app.

A scanned code or detected link goes straight to the form with the account linked
and the name focused. The curved bottom sheet reads "Swipe up to enter a contact"
(desktop: "Click to enter a contact") and opens an empty form.

**Contact form** (Figma 14:683), in this order:
1. Round **Capture a photo of you two**: tap the circle to choose a photo (phones offer
   camera or library in the system sheet) or the small camera button to take one
   directly. Optional; becomes the profile image. Photos are downscaled (≤1024 px JPEG)
   and stored in IndexedDB.
2. Row of round platform buttons: linked at full opacity (tap to see or remove the
   account), unlinked at 30% with a plus badge. Tapping an unlinked one reuses the scan
   screen named for that app ("Scan the Instagram QR code or enter the Instagram
   username"); the bottom sheet reads "Back to editing contact". Form state is kept.
3. **Name** (focused after a scan; optional when an account or phone is linked).
4. **Where did you meet?** with an embedded map. Location is requested only when this
   field is tapped (or reused silently if already granted). Nearby named places are
   listed with the closest preselected — the usual case is one tap. Typing searches
   places. Denied or unavailable location falls back to typing; saving is never blocked.
5. **Home cities**: optional, prefilled automatically as a removable chip — from an
   already granted location, otherwise from the chosen meeting place's city — e.g.
   "Berlin, Germany". The user can remove it, type another (suggestions normalised to
   "City, Country") or add more. No extra location prompt is added for this.
6. **Phone number** (optional), then **Save**.

**After saving** the People section opens with the saved contact beside the grid
(phones: full screen): curved header, round photo (or initials), name, home cities,
**You can contact me via** with round icons per linked platform and phone (they open
the native app, website or dialer; Signal usernames without a link are shown on tap),
and **We met here** with a small map, address and date. **Edit contact** reopens the
form; **Delete contact** asks for confirmation. The **+** is visible again.

**People grid.** Saved contacts appear inside the existing square city grids, not in a
separate section: in a city's grid when one of their home cities is that city or they
met there; home-city matches first, then met-there, newest first within each group.
Cities without fixture people get their own grid; contacts with no city at all appear
under "Location not shared". Contacts show for the Nearby and Connected filters and in
search; they have no follow, close-friend or interest data.

## Motion

Built on the existing Web Animations API approach (`src/lib/motion.ts`, no new
dependency). Page transitions take 360 ms with `cubic-bezier(0.65, 0, 0.35, 1)`
(ease-in-out), small elements 220 ms; only `transform` and `opacity` animate.

- **Profiles and other contextual panes** slide in from the right — over the list on
  phones, into the right panel on desktop while the list narrows with the same curve —
  and slide back out to the right on "‹ People". Replacing one pane with another
  crossfades.
- **Add contact:** **+** slides the scan screen in from the right (desktop: only the right
  panel moves while the grids crossfade). A scan, link or app choice slides the form in
  from the right; "Back" sinks it back into the sheet and "Close" leaves the flow. The camera starts only after the scan
  screen has settled. The "Swipe up / Click to enter a contact" sheet follows the finger
  (pointer events, `touch-action: none`); released past 72 px or flicked, the form rises
  from where the sheet is, otherwise the sheet springs back. Save crossfades into the
  saved profile (phones: the form stays underneath until the profile has faded in).
- **Plus button** stays mounted and fades/scales out and in (220 ms) instead of popping.
- Leaving views are frozen non-interactive copies (`aria-hidden`, `inert`, no IDs) that
  animate out above or stay underneath the arriving view, so nothing jumps and no second
  scrollbar appears; fixed overlays animate themselves, never a transformed ancestor.
- **Reduced motion** (`prefers-reduced-motion: reduce`): fades only (200 ms), no sliding
  or scaling.

## Home address and People map

- **Home address** (optional, below Home cities): street-level suggestions from Photon
  (`layer=house` and `layer=street`, biased to the first home city). The chosen address is
  stored structured (street, number, postcode, city, country) with its coordinates; if
  search is unavailable, Enter keeps the typed text without a map point. Choosing an
  address prefills the home city chip when none is set (same rule as the meeting place).
  It can be changed or removed later in Edit contact.
- **Saved profile**: a "Home address" card with a small OSM map and the address. Tapping
  either opens it in a maps app: Apple Maps on iPhone/iPad/Mac, a `geo:` link on Android
  (Google Maps or another maps app), openstreetmap.org elsewhere.
- **Who is on the People map**: only real home addresses, never a guess from the home city.
  Two cases:
  - a contact you created, when you saved an address for it yourself;
  - a SocialHub person who put a home address on their own profile and shares it with
    you as a close friend.

  Everyone else stays in the grid only. Profile home addresses are optional and visible
  to close friends only, never to everyone someone has met.
- **Demo fixtures**: Marco, Lena, Ava and Ravi have profile addresses and are close
  friends, so they appear on the map. Christopher and Karla have addresses but are not
  close friends, so they stay hidden. Everyone else has no address.
- **Close friend marker**: a "Close friend" toggle on connected profiles shows the status.
  Turning it on makes that person's shared address appear on the map. The demo treats
  close friends as mutual; in the real product, close-friend status is per person and
  the address follows *their* close-friends list.
- **Your own address**: "Edit your profile" has an optional "Home address" labelled
  "Visible to close friends only".
- **People map view**: a round map button above the filter button (and Grid/Map tabs in
  the filter panel) switches between grid and map. It shows the same people as the grid,
  with the same filters and search, as round photo or initials pins. Nearby pins merge
  into numbered clusters; tapping a cluster zooms in, and tapping a pin opens the profile
  with the same slide-in as the grid. The first view fits the pins within 80 km of the
  current city. The hint reads "Only friends who shared their address with you, and
  addresses you saved".
- **Title follows the zoom**: "Friends around Berlin" (or Cologne, …) when zoomed into a
  city, then the region/state ("Brandenburg", "North Rhine-Westphalia"), the country,
  the continent ("Europe"), or "the world".
  - **Level (deterministic)**: the larger of two floors, then a step up per crossing.
    - Zoom floor: ≥10 city, 7–9 state, 5–6 country, 3–4 continent, ≤2 the world.
    - Visible-area floor, from the view's shorter side: ≥150 km state, ≥600 km country,
      ≥2,500 km continent, ≥7,000 km (or ≥180° wide) the world.
    - Crossing: the four quadrant centres (halfway to each corner) are looked up; if they
      name more than one place at the level, the title steps up (more than one state →
      country, more than one country → continent, and so on).
    - Geocoding only supplies names: the centre's name at the chosen level, and the
      samples' names for the crossing check. A failed lookup never lowers the level.
  - **City-states** (Berlin, Hamburg, Vienna…): their state is the city itself, and
    Photon returns no state at all for Berlin. The step past such a city names the
    surrounding state from the samples or the view's corners; if those lookups fail, a
    small table names it (Berlin → Brandenburg, Vienna → Lower Austria, Bremen → Lower
    Saxony, Prague → Central Bohemian Region), and never falls back to the city.
  - **Only the latest view counts**: a lookup's answer is shown only if it belongs to
    the newest view, so a slow answer for an older view can never replace it, and a
    fast zoom never leaves a stale title. Older lookups still finish and fill the cache.
  - **Fewer lookups**: Photon refuses bursts, so at most two lookups run at a time
    (newest first). One answer also names every coarser level for the same point, so
    zooming out over the same place needs no new lookup for the centre. Moves are
    debounced by 400 ms; one retry after 1.2 s.
  - **No flicker**: the previous title stays while loading or on errors; a new name
    crossfades in.
  - **Your own city needs no lookup**: its names (Berlin, Germany, DE) are put into the
    cache for the cells around it, so zooming out over your own city steps Berlin →
    Brandenburg → Germany → Europe → the world even with Photon unreachable.
  - **Instant first title**: each view first gets a title from the cache alone (no
    network), then the full answer refines it. Crossing samples get 1.5 s; a sample that
    hasn't answered counts as unknown. Zooming out, the instant title never shows a lower
    level than the one already shown. Cause of the stuck live title: a refused connection
    takes about a second, so each view's samples finished after the next zoom step and
    were dropped.
  - **Wide screens**: a laptop view centred on Berlin already reaches Poland when the
    country level starts, so it goes "Brandenburg" → "Europe". Phone views show "Germany"
    in between.
  - **Tests**: unit tests for both floors, crossing and failed lookups; a browser test
    zooms out one step at a time (every step's title, never down, no level skipped on
    phones) and one zooms out fast with slow answers for the older views.
  - **Privacy**: lookups send the viewed area to Photon, rounded to the level (about 1 km
    for a city, 10 km for a region, 100 km for a country or continent).
- **Implementation**: Leaflet 1.9.4 and supercluster 9.1.0, with OSM raster tiles and
  attribution. The map code is a separate chunk that loads only when a map is first
  shown. Only the grid/map choice is remembered (`socialhub-people-view` in
  `localStorage`); map position is not stored.

### Privacy (the real backend will end-to-end encrypt all of this)

- In the real backend, home addresses are end-to-end encrypted and shared only through
  the close-friends audience key: the server never sees them, and only people on the
  owner's close-friends list can decrypt them.
- **Visiting friends** (People map): someone visiting a city shows as a translucent circle
  over that city, never at a position. One circle per city, with up to three stacked
  photos and then "+N", a count at the bottom left and a travel badge at the bottom right.
  A tap lists them ("Visiting Berlin now", "in Berlin until Tue") instead of zooming.
  - The audience is opt-in. The default is people you've met; it can be narrowed to close
    friends only or set to nobody, and paused ("Hide now", under Edit profile → Visiting /
    travel location, saved in this browser).
  - Followers never see visits. A close-friends-only visitor shows only to their close
    friends.
  - In the real backend this is end-to-end encrypted to the chosen audience (met or
    close-friends key), like the home address is to close friends. The fixtures include
    hidden cases: Rowan (close friends only, not yours), Inês (only followed) and Marco
    (paused). See [security and privacy](../specs/security-privacy.md#home-address-and-visiting-audiences-ui-prototype-2026-11-22).
- Pins carry a status badge at the bottom right: a house for a home address, a suitcase
  for a visit. Cluster counts sit at the bottom left, so both can show at once.
- Reverse geocoding for the map title sends the viewed area (rounded) to Photon.
  Production should self-host it, like the other geocoding.

- Addresses and coordinates are sensitive. They stay in this browser's storage only.
  They are never put into the app's URLs (no address, coordinates or map position in the
  hash or query) and never logged. Tests assert both for the URL and the console.
- **Address search**: typing an address sends that text to the public Photon instance
  (komoot), a third party. That is acceptable for this demo only. Production needs
  self-hosted geocoding (own Photon instance) or on-device geocoding.
- **Map tiles**: every request for an OSM tile reveals the viewed area to the tile
  server. With the map centred on a contact's address, that area is the address.
  Production needs self-hosted tiles (raster or vector, e.g. PMTiles served from our own
  storage).
- **Maps links**: opening an address in a maps app sends it to that provider, but only
  on an explicit tap. Links use `rel="noopener noreferrer"`.

## Navigation rule, tab bar and floating controls

- **Viewing something = top bar + sticky breadcrumb.**
  - **Phones**: a profile, contact, event, space or chat detail is a full page that
    slides in from the right as one piece, its top area included (no separate block at
    the top). The top bar's controls (the more button, share and your profile) float
    above it and stay usable. The content behind is inert and does not scroll.
  - **No top bar background**: the top bar has no bar of its own. When the page scrolls,
    a fade at the very top, behind the controls, makes the content fade out beneath
    them. In a detail page the fade belongs to the page, so it slides with it.
  - **Breadcrumb**: "‹ People", "‹ Events", "‹ Spaces" and so on sit 6 px below the top
    bar's controls (was 28 px), at rest and while stuck during scrolling.
  - **Open chat**: a detail page like the others, with the top bar and "‹ Chats". On
    phones the tab bar stays visible and usable above it; the conversation ends above
    the tab bar, and only the chat scrolls. Desktop keeps the side-by-side panel.
- **Making something = full-screen task mode with Close.**
  - **Scan screen**: hides the top bar, keeps "Close" at the top right and still fits the
    viewport.
  - **Contact form**: a small sticky "Back" at the top left returns to the scanner and
    keeps the form state (the form sinks back into the sheet it rose from); "Close" at
    the top right leaves the flow. Adding a second platform shows "Back" to the form.
  - **Form layout**: the whole page scrolls, not an inner box. The curved top and the
    photo circle move off-screen; Back stays pinned and Save stays reachable (sticky). The
    photo circle is the only photo entry point; it lets you take a photo or choose one.
- **Tab bar**:
  - 59 px tall (was 49), with 28 px icons and 11 px labels.
  - The active pill sits flush inside the bar with the same 4 px inset on every side.
    Its ends are fully rounded, so they follow the bar's curve for the first and last
    tab.
  - Checked on every tab at phone and laptop sizes (`tests/components/bottom-nav.spec.ts`).
  - Touch targets ≥ 44 px; the safe-area inset is unchanged.
- **Floating controls** (filter, map, plus) live in the app shell and stay mounted across
  tab switches, so they never flicker. They fade and scale only when their visibility
  changes; for example, Chats has no map button.
- **Chats plus button**: Chats uses the same plus button (same style, position and
  animation) to start a new chat.
- **Map button per section**: a round, icon-only button (48 px, no text). It shows the map
  icon in the list view and the list icon while the map is expanded, crossfading with a
  small turn. Its accessible names are "Show map" and "Show list". The same in People,
  Posts, Events and Spaces; there is no separate back link on the map.
  - It expands the mini map at the top of the list to full screen with a clip-path
    reveal from its slot (360 ms ease-in-out; a fade under reduced motion), and collapses
    it the same way (also with Escape). It is the same map instance: no reload.
- **Own profile**: on phones, opening your own profile shrinks and fades your photo out of
  the top bar (250 ms ease-in-out) while Share widens into a "Share" pill; leaving
  reverses it. On desktop the photo and Share leave the left column and one "Share"
  button sits at the side panel's top right. Other profiles keep the normal top bar.

## One layout for People, Posts, Events and Spaces

- **Map on top everywhere**: every section opens with a mini map at the top. It has the
  same height, gestures, clustering and dark style in every section (`SectionOverview`,
  `map-mode.ts`).
  - Touch: one finger scrolls the page and two fingers move or zoom the map. Mouse:
    drag pans and the wheel zooms. A tap expands it like the map button.
  - +/- only on the expanded map: on the left, centred in the area between the top bar
    and the tab bar, safe areas included.
  - The expanded People and Posts maps show their title ("Friends around …", "Posts
    around …") over the map, below the top bar.
- **Grouped by place** (sort "Nearby first", the default): the current city first, then
  the next nearby city with items, then further out (Berlin → Potsdam → Leipzig → …),
  with one grouping function for all four sections (`list-groups.ts`). Headings have two
  lines: a small "People nearby" / "People around" (Posts, Events, Spaces likewise)
  above the large city name. People without a shared city and followed-only profiles
  stay in their own groups at the end.
- **Other sorts** (the new Sort row in the filter panel): Newest for posts gives "Today",
  "This week", "Earlier"; Upcoming for events gives "Today", "This week", "This weekend",
  "Next week", "Later"; Name (A–Z) is a flat list without headings. A non-default sort
  counts as an active filter, and Reset returns to "Nearby first".
- **Demo day**: fixture dates are relative to Friday, Oct 23 2026. Events and spaces in
  Potsdam and Leipzig were added so the grouping shows more than one city.
- **Desktop side panel**: opening a place from the expanded map moves the same map into
  the left column at full height, with rounded right corners and a gap to the panel. The
  selected pin stays highlighted and is panned into view. Closing the panel animates the
  map back to full width. With a panel open, the mini map also stops at the left column
  with rounded right corners.
  - Cause of the "thin strip": a rule for the open-panel layout set every map to 249 px,
    including the full-screen one.
- **Detail panel header**: the empty grey band at the top of event and space panels is
  gone. The photo is the cover, from the panel's top edge under the breadcrumb; without a
  photo the header collapses so the title sits right below the breadcrumb.
- **Cards**: event and space titles use the People grid's name style (about 17 px bold)
  and details the 16 px body size.
- **Comments**: opening comments always animates from closed (an explicit animation),
  also when the page is busy loading the mini map.
- **Typeface**: all text uses Lexend Deca (400, 500, 600 and 700 are loaded), including
  maps, the tab bar, dialogs and form fields. The Inter and Arial overrides are gone.

## One profile for SocialHub people and saved contacts

- **One component** (`ProfilePage`; `SocialContactDetail` is a thin wrapper) with the same
  header for both: the top bar and the sticky "‹ People" breadcrumb, the curved header,
  round photo, name, "Lives in …", "You met at …" (scrolls to the We met here card) and,
  for SocialHub people, their own description. The old contact layout is gone.
- **Icon-only actions** with accessible names and tooltips: Follow/Following (pressed
  state), Message and We've met for SocialHub people. Saved contacts get none of those.
  Both can be marked a close friend (star).
- **Close friends**: a gold ring and star badge on the profile photo and in the People
  grid (badge at the card's top left).
- **One tab bar**: saved contacts open on About me (contact via, home cities, home
  address, We met here, phone, notes). Their Posts and Events tabs show "Invite <name> to
  SocialHub to see their posts and the events you both went to" with an Invite button.
- **Invite link** (`lib/invite.ts`), from the contact's first saved messenger: WhatsApp
  with a phone number (`wa.me/<number>?text=`), Telegram (`t.me/share/url`) and SMS
  (`sms:<phone>?&body=`) are prefilled. Signal, Instagram and opaque WhatsApp links copy
  the invite first ("Invite copied, paste it in the chat") and then open the chat. The
  fallback is the share sheet. The demo link is on an example domain.

## Add contact on desktop, places and pins

- **Same transition as a profile**: the People cards move into the narrower column in
  sync with the panel (360 ms, the same easing).
- **Tab bar**: on desktop it stays above everything and clickable while add contact is
  open. Phones keep the full-screen task mode (Close, no tab bar).
- **Close** is a plain text button (44 px target, a soft shadow for contrast), no circle.
- **Camera**: phones and tablets start it automatically. With a fine pointer, hover, no
  touch and a wide screen, the scan area starts minimized ("Click to scan QR code"),
  with no camera request and the username search focused; a click expands it and only
  then starts the camera.
- **Form**: opens at the top with the photo circle in view; the name field is focused
  without scrolling. The "Click/Swipe up to enter a contact" text is centred in the
  visible part of the sheet.
- **Where did you meet**: no illustrative maps anywhere. It starts as an "Add where you
  met" button (Recommended), with no location request. With location: a real OSM map
  with a pin and the closest nearby place preselected. Without location: the place search
  right away ("Search for the place you met") and a real map at the home city where a tap
  or drag sets the pin. Tiles load behind a neutral skeleton.
- **Pins**: one teardrop place pin (anchored at its tip, vector, accent colour) on every
  place map: the place picker, We met here, home address, events and spaces. Profile pins
  stay round photos, now filling the circle completely (the "half moon" came from a
  Leaflet image rule), with a house (home address) or suitcase (visiting) badge at the
  bottom right and cluster counts at the bottom left.
- **Visiting friends**: friends visiting a city show as one translucent circle over the
  city (city level only) with up to three photos and "+N". A tap lists them ("Visiting
  Berlin now") instead of zooming. Audience: people you've met by default, configurable
  in Edit profile → "Visiting / travel location" (Close friends only, People I've met,
  Nobody, or hide now), never followers; it has an end time. Details and the encryption
  rules are in the [security and privacy spec](../specs/security-privacy.md).

## Real OpenStreetMap maps

- **Events and Spaces**: the illustrative drawing is replaced by real OSM maps (Leaflet)
  on both overviews and on the event and space detail pages. Fixture events and spaces
  now have Berlin coordinates; older saved items fall back to their old map position.
- **Overview mini map** (Events and Spaces, at the top): directly interactive, with no
  overlay and no expand button.
  - **Gestures**: drag to pan; the scroll wheel, pinch or +/- (bottom right) to zoom.
  - **Phones**: one finger scrolls the page as usual; two fingers move and zoom the map.
    A short "Use two fingers to move the map" hint appears on a one-finger drag.
  - **Tap**: a tap (not a drag) expands the map exactly like the map button.
  - **Markers**: tapping one opens that event or space.
- **Place maps** (event and space detail pages): a still map with the place's marker.
  Tapping it opens the place in the device's maps app.
- **Dark mode**: every map follows the page background, switching live with the theme:
  - which maps: People, Posts, Events and Spaces, plus the detail and profile maps
  - when: in dark mode, and on dark-background layouts such as the compact watch layout
  - how: the OSM tiles are restyled in CSS (inverted with the hue kept)
  - privacy: no second tile server is involved, so nothing more about the viewed area is
    revealed
- **Map errors**: every map is wrapped in an error boundary, so a map error shows "The
  map couldn't be shown" with "Try again" and never breaks the page.
- **Posts map crash fixed**: with no located posts, the map never got a centre, and
  drawing the pins threw "Set map center and zoom first". Maps now start with the
  current city's centre and zoom before fitting to the pins. A hidden or zero-size map
  waits for its size before fitting.
- **Profile** (saved contact):
  - **"You met at …"**: a second line under "Lives in …", for example "You met at xHain
    Hack & Makespace". Tapping it smooth-scrolls to the "We met here" card (instantly
    with reduced motion).
  - **Small maps**: the home address and "We met here" maps show the neighbourhood
    (zoom 14, was 16).
  - **"We met here"**: shows a real map with a link to the maps app when the place has
    coordinates, and just the place name otherwise (no illustrative map).

## Posts

- **Comments**: expand and collapse with `grid-template-rows` 0fr ↔ 1fr, 300 ms with the
  shared ease-in-out.
- **Like**: the heart turns clearly red and filled with a pop (scale 1 → 1.3 → 0.94 → 1,
  slight overshoot) and a short ring. Unliking returns to the outline without the ring.
  The like count rolls and fades. Reduced motion changes only the colour.
- **Post location**: the composer offers City (default), Country, Specific location
  ("I'm currently here") or None.
  - **City and Country**: store the place's centre from your profile, never your real
    coordinates, and ask for no position.
  - **Specific location**: asks for the position only then, and stores that spot.
  - **None**: stores nothing.
  - **Display and data**: the post shows a small location label. Fixture posts use
    mixed precisions.
- **Posts map**: the map button shows visible posts on a map, pinned at their stored
  precision and clustered. Tapping a pin opens the post. Posts at the very same spot
  (for example several at a city centre) open together in one list.
- **Real backend**: the location is inside the end-to-end encrypted post payload,
  visible only to the post's audience.

## Chats

- **Open chat**: a normal detail page (see the navigation rule above). On phones the tab
  bar stays visible and usable, and only the chat scrolls. On desktop it opens in the
  side-by-side panel.
- **Emoji and stickers**: the button next to the message field ("Show emoji and
  stickers"; "Show keyboard" while open) opens a panel in the keyboard area (region
  "Emoji and stickers").
  - **Emoji tab**: search ("Search emoji"), "Recently used" (kept in this browser
    only), seven categories and arrow-key moves. An emoji goes in at the cursor,
    replacing any selection.
  - **Stickers tab**: three demo packs drawn for this prototype as SVGs (Hello & thanks,
    Garden friends, Maker night). Tapping a sticker ("Send sticker: Hi!") sends it as a
    sticker message: a large image with no bubble.
  - **Keyboard handling**: with a mouse the field keeps focus, so typing continues. On a
    phone the panel takes the keyboard's place, and tapping the field brings the
    keyboard back. Escape closes the panel.
  - **Motion**: the panel slides open with the shared easing; reduced motion turns this
    off.
- **Send button**: hidden while the field is empty or only spaces (an attachment alone
  counts). It appears with a scale and fade (200 ms, slight overshoot) and leaves with a
  fade. The field widens into its place, and the attachment button stays on the left.
- **Message field**: grows with wrapped text up to its maximum height, then scrolls.

## Storage and migration

Contacts stay in `localStorage` (`socialhub-ui-demo-v1` → `contacts`, schema 5; the
optional `homeAddress` and `homeCityPoints` fields need no migration); photos
in IndexedDB (`socialhub-ui-demo-photos`). "Reset example data" clears both. Contacts
from the quick-add prototype keep their accounts; their context/location become a
meeting place. Older manual-form contacts' "Home city:" / "Met at:" note lines become
fields. Nothing is dropped.

## Location and map services (prototype only)

| Purpose | Service | When requests happen |
| --- | --- | --- |
| Nearby places | Overpass API (`overpass-api.de`), named shops/venues within 150 m | After tapping "Where did you meet?" and getting a position |
| Nearby fallback | Photon reverse (`photon.komoot.io/reverse`, `limit=20`) | Only when Overpass fails or takes longer than 7 s (the public instance returned 502/timeouts during this work) |
| Place search | Photon (`photon.komoot.io/api`), biased to the position | While typing ≥3 characters (debounced) |
| City suggestions | Photon with `place:city/town/village` filters | While typing a home city |
| City of a position | Photon reverse | With an already granted location, or for a chosen place without a city |
| Address suggestions | Photon with `layer=house` and `layer=street` | While typing a home address (≥3 characters, debounced) |
| Home city centre | Photon city search | Once for a prefilled or typed home city that isn't a fixture city |
| People map | OSM standard tiles via Leaflet | While the map view is shown |
| Map preview | OSM standard tiles (`tile.openstreetmap.org`) with "© OpenStreetMap contributors" | When a place with coordinates is shown |

Nominatim is not used: its usage policy forbids search-as-you-type. Typed text and
coordinates go to these third-party public services only after the user acts. These
endpoints suit a low-traffic prototype; **production needs self-hosted tiles and
geocoding** (e.g. own Photon/Overpass instances and a tile server or vector tiles), both
for the services' usage policies and for privacy, before any real users.

## What each app's QR code contains

| App | QR / link content | Saved as |
| --- | --- | --- |
| Instagram | Profile QR: `https://www.instagram.com/<username>?igsh=<share id>&utm_source=qr`; older codes `instagram.com/<username>?utm_source=qr` | Username extracted. Also `/_u/<user>`, `stories/<user>/…`, `ig.me/m/<user>`, `instagram://user?username=`. Post, reel and `/share/<code>` links carry no username. |
| WhatsApp | Personal "QR code": `https://wa.me/qr/<code>` — opaque, contains no phone number, and stops working when its owner taps **Reset QR code**. Number links: `wa.me/<digits>`, `api.whatsapp.com/send?phone=` | QR links saved as is with that note; numbers extracted only from number links. Group invites and business links are flagged. |
| Signal | Username QR/link: `https://signal.me/#eu/<encrypted>` — contains neither the username nor the number and can be reset. Phone links: `https://signal.me/#p/+<number>` | Same acceptance rule as the core `import-signal`. `#eu/` stays opaque; a number is taken only from `#p/+digits`. A typed Signal username has no public link and is saved as text. |
| Telegram | Profile QR: `https://t.me/<username>`; accounts without a username get temporary `https://t.me/contact/<token>` links that expire | Username extracted (also `telegram.me`, `<user>.t.me`, `tg://resolve?domain=`). Phone links, invites and temporary tokens are recognised and flagged. |
| SocialHub | This demo's profile links (`?person=<id>`) | Open the profile with an explicit connection request. |
| Anything else | Any URL, `tel:`, `mailto:` or text | Generic link or text; unsafe schemes are never tappable. |

Sources: Signal confirms the username QR/link hides the username and can be reset
([Signal support](https://support.signal.org/hc/en-us/articles/6712070553754),
[Signal blog](https://signal.org/blog/phone-number-privacy-usernames/)); Telegram
documents temporary profile links ([contacts.exportContactToken](https://core.telegram.org/method/contacts.exportContactToken)).
The WhatsApp `wa.me/qr/` format and Instagram's `igsh` parameter are not officially
documented and were not re-checked by scanning real app codes.

Platform icons: Signal, Instagram and phone use the Figma contact-method artwork;
WhatsApp and Telegram glyphs come from `simple-icons@16.36.0` (CC0) in the same grey
circle.

## Verification

Local (Chromium; phone 390×844 and laptop 1440×900 unless noted):

- `pnpm --dir frontend check` and `build` pass. The QR decoder stays a separate on-demand chunk (15 kB gzip JS + 925 kB WASM); the main bundle grew about 10 kB.
- `pnpm --dir frontend test:unit`: 15 test groups — the platform-link parser (real-world link shapes, the Rust core's Signal accept/reject cases) and the add-contact input classifier (links, SocialHub profile links and search, bare usernames, phone numbers), grid placement order, migration and place helpers. Pass.
- `tests/flows/add-contact.spec.ts` (geolocation, Overpass, Photon and tiles mocked; no camera device): manual entry with photo, nearby place preselected, home city prefilled and a second one added, saved view, grid placement and cold-start persistence of contact and IndexedDB photo; location requested only on tap when not yet granted; denied location → typed place search and meeting-place city prefill (removable); Overpass 502 → Photon nearby fallback; adding a second platform by typing with form state kept; unclear-username app buttons; pasted link; SocialHub search → connection request; edit. 12/12 pass.
- `tests/flows/add-contact-camera.spec.ts`: Chromium's fake camera alternates an Instagram and a Telegram QR code, decoded by the WASM path (the iOS Safari path). Scan → form with the account linked and name focused → "Add Telegram/Instagram" reuses the scanner, skips the already-linked code, links the second → save. 2/2 pass.
- `tests/components/add-contact-previews.spec.ts` plus updated geometry/preview/community specs: icons, map preview, saved contact view, form states, home cities, scanner variants in light and dark; Figma geometry kept (scanner circles, search at y559; form photo at y93, platform row y294, name y348, map y447, Save y761). Screenshots reviewed.
- `tests/components/scan-viewport.spec.ts`: the scan screen fits without scrolling and the explanation, search field, "Or" and the bottom sheet are fully visible and not covered at 375×667, 375×553, 390×844, 390×664, 430×932, 430×739 (the shorter heights approximate iPhone Safari with its toolbars) and 390×812, plus the desktop side-by-side panel at 1440×900 and 1280×720, and the "Back to editing contact" sheet at 375×553. The camera area spans the full width from the top. 10/10 pass. The live camera state (Chromium's fake camera) was checked on screenshots at 390×664 and 1440×900.
- `tests/flows/motion.spec.ts` (phone and laptop): frame-sampled transforms and the browser's own animation timings — profile slides in from the right and back out (360 ms, `cubic-bezier(0.65, 0, 0.35, 1)`, monotonic, no horizontal overflow); + slides the scan screen in and the camera is requested only after the slide finished; the desktop plus button fades and scales out and back; the sheet follows a drag, springs back on a short drag and the form rises from the release point; Cancel slides the form out; Save crossfades (opacity only, no slide); reduced motion uses opacity only. 10/10 pass. The list-narrowing checks in `shell-motion.spec.ts` now assert the ease-in-out shape and the 360 ms duration.
- `tests/unit/home-address-map.spec.ts` (6 groups): Photon street-level results kept structured with coordinates (houses and streets, deduplicated, `layer` and bias parameters), home city centres (suggestions, lookup, fixture table without a request), maps links for iPhone/Android/other, map pin placement (address → home city point → fixture city → listed as missing; a meeting place never counts as home), deterministic city-level spread (250 m–1.6 km), first-view fitting around the current city.
- `tests/flows/home-address-map.spec.ts` (phone and laptop, Photon and tiles mocked): address chosen from suggestions → stored structured with coordinates, home city prefilled, saved profile card with map and maps link, change/keep/remove in Edit → stored `null`; typed address kept when search fails; grid ↔ map toggle with OSM attribution and tile requests only in map view, remembered after reload, same choice in the filter panel's View tabs; a cluster tap zooms in; tapping the contact's pin opens the profile with the 360 ms transform slide-in, and Back returns to the map. Every test asserts that neither the URL nor the console contains the address or its coordinates. 8/8 pass.
- Full suites after the home address and map work: `test:unit` 21 passed; `test:e2e` 105 passed, 0 failed; `test:components` 185 passed, 2 failed (only the pre-existing `appearance.spec.ts` bottom-nav icon test on both viewports).
- Navigation, maps, close friends and posts batch (phone 390×844 and laptop 1440×900):
  - `tests/flows/navigation-rule.spec.ts`: the top bar stays visible and tappable on
    profile/event/space details at phone size; the breadcrumb is directly below it, stays
    in view and tappable after scrolling the pane. Add contact is a full-screen task:
    "Close" top right on the scanner, "Back" (sticky) and "Close" on the form, one photo
    input, no inner scroll box (the photo circle scrolls with the page), Back keeps the
    form state. Events/Spaces use real OSM maps that stay still (no drag handler, no zoom
    controls) and open a larger interactive map; the event detail map has its marker and
    "Open in Maps".
  - `tests/components/bottom-nav.spec.ts`: every tab selected, both sizes — 59 px bar,
    the active pill 4 px from the inner edge at top, bottom and the outer ends, fully
    rounded ends, 28 px icons, 11 px labels, targets ≥ 44 px (screenshots attached).
  - `tests/flows/floating-controls.spec.ts`: switching People/Posts/Events/Spaces keeps
    the same filter, map and plus nodes (tagged, never remounted) at opacity 1 on every
    frame; Chats fades the map button out; Chats' plus is the shared button (same box and
    style) and opens the new-chat chooser; Events/Spaces map expands with a clip-path
    ease-in-out reveal to the full viewport, the list hides without moving, and Back, the
    map button or Escape restore it exactly.
  - `tests/flows/posts-motion.spec.ts`: like pop keyframes (1 → 1.3 → 0.94 → 1), ring,
    count roll, red fill; unlike has no ring; reduced motion changes only the colour;
    comments expand and collapse through in-between heights with a 300 ms ease-in-out
    transition; composer stores the city/country centre, the exact spot or nothing, and
    the label shows on the post; the posts map opens a post from its pin and lists two
    posts at the same city centre together.
  - `tests/flows/home-address-map.spec.ts` and `tests/unit/home-address-map.spec.ts`:
    only saved or close-friend addresses are pinned; the close-friend toggle shows a
    shared address; your own address saves; the title steps Berlin → Germany → Europe →
    the world with mocked Photon reverse lookups, stays put offline, never goes blank, and
    sends at most two decimals; unit tests cover the levels, the continent table, region
    crossing, caching and rounding.
  - Full suites, then targeted reruns of the specs this work changed: `test:unit` 22
    passed; `test:e2e` 125 passed with 12 failures, all in older specs still expecting the
    previous behaviour (Cancel → Back/Close, the desktop "People" link → Close, the map
    image → link, map names, zoom steps on wide screens). Those specs were updated and
    pass on rerun: 34 + 2. `test:components` 187 passed with 10 failures; after updating
    the bar height (49 → 59), icon size (→ 28 px, which also fixes the old bottom-nav icon
    failure), the trigger now living in the shell, and the profile origin below the top
    bar, 59/59 pass on rerun (one was a trace-file flake).
  - Proof recordings re-made with the new task-mode navigation (phone 21.6 s, laptop
    29.4 s) and frame-reviewed.
- Compact 162×613: scanner, form and saved view have no horizontal overflow (screenshots reviewed; compact scanner title fixed).
- Full suites after the motion work: `test:e2e` 97 passed, 0 failed (includes the motion spec); `test:unit` 15 passed; `test:components` 184 passed, 3 failed. Two failures are the `appearance.spec.ts` bottom-nav icon test (expected 35 px, actual 24 px), which also fails on an unmodified checkout of `HEAD`. The third (laptop `scroll-edges` right-pane fades) was a real regression from the sliding pane — the fades measured the pane mid-slide; panes now signal `motionend` and the fades re-measure — and passes after the fix together with the motion and list-narrowing specs. (An earlier run also had two preview-readiness timeouts under load that passed on rerun.)
- `scripts/proof.mjs`: the add-contact steps of the historical clips were updated; `contactform-phone`, `desktop-contacts-laptop` and `compact-connections-compact` validate. The historical `community` clip already fails earlier, at a "People nearby in Berlin" heading that the People page no longer shows (unrelated to this work).
- Recordings with WebVTT captions, recorded with motion enabled and frame-reviewed (passed), including 12 fps bursts of the four main transitions (`burst/phone-motion.png`): `frontend/test-results/add-contact-proof/` (`add-contact-phone.mp4` 28.4 s, `add-contact-laptop.mp4` 29.0 s, `.vtt`, `manifest.json`), made with `pnpm --dir frontend proof:add-contact`. These use the real Overpass/Photon/OSM tile services: real nearby places loaded and the closest was preselected.

Deployed one layout for all sections, unified profiles, add contact on desktop, map pins and visiting friends, deterministic map title and typeface (`dpl_ANpnZfm5nf8scV5Rphj7t7x4ZNoG`): smoke passed at 162/390/768/1512 px; all 609 files of the local build are byte-identical on the live site; 98 of the new and changed specs passed against the live HTTPS site (98/98). Local before deploying: `pnpm check` and `pnpm build` clean; full run 520 passed, 1 failed (the laptop dark "no flash" check, which passed 6/6 on its own and only failed under the 40-minute run's load); targeted reruns after the last fixes passed. Proof clips re-recorded (phone 24.2 s, laptop 25.6 s, compact 16.4 s) and frame-reviewed. Real zoom-out on the live site with real Photon answers: phone Berlin (12–10) → Brandenburg (9–7) → Germany (6–5) → Europe (4–3) → the world (2–0); laptop one zoom level earlier for Germany and the levels after it. With Photon refusing every connection (as it did for this machine for a while), the same steps appeared on the local build, from the seeded names of your own city.

Deployed navigation rule, tab bar, real maps, close friends, map title and posts batch (`dpl_GeV5EtsmFSEuSwhiDDkFYkmtee57`): smoke passed; 593/593 files byte-identical; the new and changed specs passed against the live HTTPS site (72/72).

Deployed home address and People map (`dpl_HLqRPWWVhxywNHWyFzyxZVYxQiBP`): the deployment smoke passed; all 588 files of the local build are byte-identical on the live site; the home address/map, motion, add-contact and viewport-fit specs passed against the live HTTPS site (40/40).

Previously deployed (`dpl_5BR6aTR6ogrhRYWkreyRgLXW7mQM`, see the [deployment setup](../ui/vercel-setup.md)): the deployment smoke passed at 162/390/768/1512 px; 49 deployed app files are byte-identical to the local build; the motion, viewport-fit, add-contact, camera, preview and community checks passed against the live HTTPS site (66/66).

## Real devices

Marco tested the earlier quick-add prototype on his phone ("it works"; same QR decoding module, `qr-scanner.ts`). He then tested the first deployment of this flow on his iPhone (Safari): the camera was an inset box instead of filling the coloured area, and the bottom sheet was pushed below Safari's toolbar. Both are fixed in `dpl_7deKL8TJURj5XN16XuXgyc9LGmhH` (full-area camera, `100dvh` flex layout, no scrolling), verified in Chromium at iPhone sizes including toolbar heights — **the fix and the new transitions have not yet been re-checked on his iPhone** (smoothness at 60 fps on iPhone Safari in particular). Still to verify on real devices: the new layout and gestures (swipe up), camera start on opening the scanner, the photo picker and direct camera capture, the location prompt on tapping "Where did you meet?", real Overpass/Photon latency on mobile networks, and links opening the native apps; the home address link opening Apple Maps (iPhone) or a maps app via `geo:` (Android), and pinch-zoom and pin taps on the People map. Expected platform limits to check:

- **iOS Safari keyboard:** the name field receives focus after a scan, but iOS only raises the keyboard for focus inside a tap.
- **Camera and location prompts:** Safari may ask again per visit unless the site is allowed in Settings → Safari. Denied camera shows search/typing; denied location falls back to typing.
- **The photo circle** opens the system picker: iOS and Android offer the camera or the library; desktop browsers open a file picker.
- **Overpass** public instances are often overloaded; the 7-second fallback to Photon keeps one-tap nearby places usable, but the list may differ.
- **NFC** is a placeholder (the heading only).

## Scope notes

- The quick-add sheet from the first prototype was removed; its parser, scanner module and stored contacts are kept and migrated.
- The demo's own "Try example QR" and sample social-contact import buttons were removed from the scanner. SocialHub people are reached through the search field or a SocialHub profile QR.
- Platform-link parsing, the input classifier and grid placement are UI-prototype TypeScript; move them into the Rust core before production.
