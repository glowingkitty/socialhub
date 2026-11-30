# Interests

Status: specified 2026-11-28 (owner voice call). Web, server, shared core and Apple app.

People show what they like as a row of chips on their profile. Interests shared with the viewer
are highlighted. Each interest is either **public** (on the public profile, plaintext, usable for
discovery) or **private** (inside the end-to-end encrypted private profile, visible only to people
the owner has met). Filtering, matching and the "shared with you" comparison run on the viewer's
device; the server never learns private interests.

## Catalog (curated interests)

- One file, `frontend/src/lib/interests/catalog.json`, is the source for every client and the
  server: the web imports it, `frontend/scripts/export-apple-fixtures.mjs` copies it into
  `apple/SocialHub/Resources/Fixtures/demo.json` (`interestCatalog`), and the server embeds it
  (`include_str!`) to check ids on public profiles, events and spaces.
- Shape:
  ```json
  {"version": 1, "locales": ["en"],
   "categories": [{"id": "sports", "label": {"en": "Sports"}}],
   "interests": [{"id": "climbing", "category": "sports", "label": {"en": "Climbing"},
                  "synonyms": {"en": ["bouldering", "rock climbing"]}}]}
  ```
- Ids are `[a-z0-9_]{2,40}`, unique, and **never renamed or removed** (stored on profiles, in
  encrypted private profiles and on events/spaces). A retired entry keeps its id with
  `"retired": true`: it still shows on profiles but is not offered in the picker.
- Localizable: `label` and `synonyms` are keyed by locale; a client falls back to `en`. Adding a
  language adds keys, never ids. Search matches labels and synonyms of the current locale and `en`.
- Several hundred entries in about 14 categories (sports, fitness, outdoors, creative, crafts,
  music, tech, games, food and drink, learning, culture, causes, community, lifestyle and
  wellbeing, family and pets). Curated entries are pre-approved: no moderation check.

## Custom tags

- Up to **5 custom tags per person** (public and private together), 2–40 characters after trimming
  and collapsing whitespace; letters (any script), digits, spaces and `& ' - + . # /`.
- A custom tag whose text equals a curated label or synonym (case- and accent-insensitive) becomes
  that curated interest instead (no check, no slot used).
- Every custom tag, public or private, is checked by the community-guidelines model (Jev) **before
  it is saved**, at entry time, with the stateless check below. A rejected tag is not saved and the
  person sees a friendly reason. Only a tag meant to be **public** can count, and like a rejected
  public post it is a rejected attempt (owner decision, 30 Nov 2026, posting.md "Strikes"): one
  gives no strike, three within 7 days give one, a threat of violence one at once. A rejected
  private tag is just rejected.
- Matching between people compares custom tags by their folded text (lowercase, accents removed).

## Limits

At most 30 curated interests per person and 5 interest tags (curated ids only) per event or space.

## Wire shapes

An interest set is `{"ids": ["climbing", …], "custom": ["Sourdough baking", …]}` (empty arrays may
be omitted). In the UI an interest is a key string: the curated id, or `custom:<text>` for a tag.

### Server

| Endpoint | Who | Body / result |
| --- | --- | --- |
| `POST /interests/check` | signed-in device; `public` needs an account | `{"tag","kind":"public"\|"private"}` → `{"ok":true,"check_id","tag"}` or `{"ok":false,"code":"interest_tag_not_allowed","category","reason","strike":bool,"strikes":{…standing}?}`; 503 `interest_check_unavailable` when no checker is configured or it fails (fail closed) |
| `PUT /me/interests` | account | `{"ids":[…],"custom":[{"tag","check_id"}]}` → `{"interests":{"ids","custom"}}` |
| `public(account)` (people, person, peer, connections, following, `/me`) | — | adds `"interests":{"ids","custom"}` when the account has public interests |
| `GET /public/preview` | anyone | people carry `interests` |
| `POST /spaces` | account | optional `"interests":[ids]` (≤ 5 curated ids); listed back on `GET /spaces` |
| events and projects (`item_create`/`item_update`, docs/specs/events-projects.md) | account | `interests` in the item body (≤ 5 curated ids, checked against the catalog); public items also keep them in `event_index`/`project_index` for `GET /events?interests=`; private items only inside the encrypted body |

- The check keeps only: account, kind, SHA-256 of the normalized tag, outcome, category, time.
  For a **rejected public** tag it also keeps the tag text (like a rejected public post, for
  appeals; deleted with the account). Private tag text is never stored.
- `PUT /me/interests` accepts a custom tag only with a passed `public` check of the same account
  and tag hash from the last 60 minutes, or when the tag is already on the stored public profile.
  Unknown or retired-free ids are refused (`invalid_interest`). Public interests live in
  `accounts.public_profile.interests`.
- Rejected public tags are rejected attempts (`rejected_attempts`); the third within 7 days, or a
  threat, creates a strike (`source: tag`, `strikes.post_id` is null, the reason names the tag;
  the answer's `strike` says whether this check gave one); the 2nd/3rd strike consequences are
  the same as for posts. Suspended accounts cannot check tags;
  accounts in a public-post pause cannot check public tags.
- Rate limit: `interest_checks` per account per hour.

Server details (`crates/socialhub-server/src/interests.rs`, migration 0024):

- Tag rule: NFC, trimmed, whitespace collapsed, 2–40 characters; "letters" are Unicode
  alphabetic characters plus combining marks (for scripts such as Devanagari), digits are
  Unicode numerics. Folding: NFD, combining marks removed, lowercase.
- `POST /interests/check` for a tag equal to a curated label or synonym (any locale) returns
  `{"ok":true,"curated":"<id>","tag"}` without a model call or a stored row (not rate-counted).
  Order of refusals: 422 `invalid_interest_kind`, 403 `account_required` (public, guest), 403
  `account_suspended`, 403 `public_posting_paused` (public), 422 `invalid_interest_tag`, 429
  `interest_check_rate_limited`, 503 `interest_check_unavailable`. A rejected Review gives the
  reason "We couldn't approve this tag. Try different words."; a block gives a tag-specific reason
  ("This tag can't be used on SocialHub: it looks like it promotes violence.").
- `PUT /me/interests`: `check_id` may be omitted for a tag already on the stored public profile.
  Errors: 403 `account_required`, 422 `invalid_interest` (unknown, retired-and-not-stored or
  duplicate id), `too_many_interests` (> 30 ids or > 5 tags), `invalid_interest_tag` (tag rule
  or duplicate by folded text), `interest_check_required` (no matching passed public check). A
  custom tag equal to a curated label/synonym is stored as that id.
- `interest_checks` rows: passed checks are deleted after 1 day, rejected ones after
  `rejected_retention_days` (90). The admin view (`socialhub-server moderation account`) lists
  rejected public tags.
- Categories for tags are the post categories plus `illegal`.
- Mock provider (tests): besides the post phrases, the `interest_tag` context blocks
  "stolen credit cards", "buying cocaine", "fake passports" (`illegal`), "white power" (`hate`)
  and "school shootings" (`violence`); "stupid" etc. are `toxic` → Review.

### Jev policy for tags

Context `interest_tag`. Reject clearly illegal activities and trade (drugs dealing, weapons for
harm, fraud), violence and gore, extreme or explicit sexual content, anything sexualizing
minors, hate and extremism, harassment of people, self-harm and spam/ads. Allow ordinary hobbies
(including combat sports, hunting, shooting sports, wine and beer), identities and communities
(LGBTQ+, faiths, cultures), health topics, politics and activism as topics, and dating. "Uncertain"
or a borderline score rejects without a strike ("couldn't be approved, try other words"); only a
clear block of a public tag counts, as a rejected attempt (three within 7 days are a strike).

### Shared core ops (web worker and Apple bridge)

- `interest_check {"tag","kind"}` → the server result.
- `public_interests_set {"ids","custom":[{"tag","check_id"}]}` → `{"interests"}`.
- Private interests: the private profile's shared field `interests` (`profile_shared_set`), validated
  by `normalize_shared` (ids format, ≤ 30 ids, ≤ 5 tags, tag rule).
- A connection's private interests arrive with `private_profile_refresh {"peer_id"}`.

## On the device

- **Profile chips** (About me): public interests first, then private ones the viewer may see. On
  your own profile private ones carry a lock; the public view of your own profile shows only public
  ones. A chip the viewer also has is highlighted ("You both like this").
- **Edit**: Edit profile has an Interests section; signup offers the same picker as an optional
  step. The picker: search (labels and synonyms), categories, a public/private choice per interest
  (default public for curated, private for custom), and "Add as your own tag" when nothing matches.
- **Filters**: People, Events and Spaces keep their existing filter menus and gain an Interests
  group there; the filter button shows the active-filter count badge like Chats. Matching: any
  selected interest.
- **Sorting**: within each existing circle section (close friends, met, …) people with more
  interests in common come first; ties keep the existing order. It never moves anyone across
  sections and runs only on the device.

The Apple app mirrors the logic in `apple/SocialHubKit/Sources/SocialHubKit/Interests.swift`
(same cases as `frontend/tests/unit/interests.spec.ts`).
