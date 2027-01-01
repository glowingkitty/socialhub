# Where did you meet: smart default and links

Owner request: Marco, 20 Dec 2026 (Congress and beyond). Web and Apple, same behaviour.

## Default (decided on the device, in this order)
1. Checked in at an event or space now: that event or space.
2. A joined or Interested event that is on now (check-in window: 15 min before the start to the end;
   a talk counts for its conference): that event, with its venue space.
3. The event or space named in the scanned connection code (see "Without an account").
4. A saved space the device is near (150 m, the check-in rule): that space. Location is only read
   when it is already allowed, never asked for here, compared on the device and never sent.
5. Otherwise as before: plain location / map place.

The person can change or remove it before saving. Only new contacts get a default; imports and
edits never do. Code: web `met-default.ts` (pure), `met-context.ts` (reads the app state);
Apple `MetDefault.swift`, `AppModel+MetDefault.swift`.

## Your own choice ("You're meeting here")
The card on the code screen is a button: it opens the "where you met" sheet without a date, with
change and remove; without a suggestion it says "Add where you're meeting". The choice is sealed on
this device and counts until 4 in the morning or until your check-in changes, for everyone who
scans in that time (`OwnPick`, `met-context.ts`).
- A public event or space goes into the code as `m=`; `p=1` says that it was chosen on purpose.
- Any other place is never in the code (`p=1` alone). After connecting, the device that showed the
  code sends it in the sealed peer card, unless the other person already shared a place.
- A scanner that reads `p=1` uses no default of its own. What that person picks themselves counts.
- Removed: the code names nothing, and the scanner's own default applies.

## Picker
SocialHub's own events and spaces come first under "On SocialHub" (near the device, or matching the
search by name, venue or address: exact name, then prefix, then the rest; events on now, then spaces,
then other events; nearer first). Map (OpenStreetMap) results follow under "Other places"; a map place
that is a listed space (same name within 30 m) is not repeated. One within 300 m is preselected when
you let the picker find where you are.

## Links
The meeting record stores `space_id` / `event_id` (core `met` field, shared with the other person like
the rest of the place). A map place that clearly is a space (same name and spot) is stored linked to
it; existing records are linked once per session on accounts (`backfillMetLinks`) and resolved by
name and spot on screen. "Met at 40C3" / "Met at xHain" shows an "Open event page" / "Open space page"
link on the contact and opens the page. Moving the pin away (> 50 m) ends the link.

## Without an account
The code's URL fragment may carry `m=e.<eventId>` or `m=s.<spaceId>`: where the person showing it is
checked in or the public event they joined that is on now. It is a public id in the fragment (never
sent to the server), only for public events and spaces, and only used when the scanner's own
check-in, joined event does not decide. A guest scanning goes name + consent, connects, and the
"Where did you meet?" sheet is already filled. Real test: `tests/real/met-signup-fast.spec.ts`.

## Tests
`tests/unit/met-default.spec.ts` (order, hint, linking, ranking), `tests/flows/met-default.spec.ts`,
updated `add-contact*.spec.ts`; Apple `MetDefaultTests` (written, unrun).
