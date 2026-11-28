# Post search: should SocialHub have it, and how would it work?

**Status:** research and planning only, 28 Nov 2026. Marco hasn't decided whether post search
should exist. Nothing here is implemented. People search ("Search SocialHub username"), place
search and the Events/Spaces search already exist and are not the subject here. Companion report:
[fediverse.md](fediverse.md). "est." marks estimates.

## 1. Short answer

- **Recommendation: on-device search first ("find it again"), no server-wide post search at
  launch.** The device already holds the posts the user can read, including decrypted met and
  close-friends posts; a local index makes "that post from Lena about the climbing gym" findable
  in milliseconds, with nothing new leaving the device. That matches the product: staying in
  touch with people you know, not exploring strangers' content.
- **Public SocialHub post search later, only if real demand shows up**, with Postgres full-text
  search (no new service), only for authors who opted in, and without logging queries.
- **Fediverse posts:** search only what the user already has (saved, liked, replied to, or in
  their feed for authors who allow indexing). No crawling, no server index of remote posts at
  launch.
- **No "Explore", no trending, no engagement ranking.** Results are ordered by circle and recency.

## 2. Is post search worth having?

### 2.1 Arguments for

- **Finding things again** is the main real need: an address someone posted, a photo from a trip,
  a recommendation. The product already promises "viewed posts would remain findable"
  ([product.md](../specs/product.md#posts-feeds-and-communities)). Today the only way is scrolling.
- People one met long ago fade from the top circles; search by name or place brings back their
  posts, which supports reconnecting.
- Filters (circle, city, date, media) are cheap once an index exists and also help "show me what
  my close friends in Berlin posted this month".

### 2.2 Arguments against

- **Doomscrolling and discovery:** global search of public posts turns the app into a place to
  browse strangers' content, the opposite of the product focus.
- **Encryption:** the server cannot read met and close-friends posts, so server search can only
  ever cover public posts. A search that silently ignores most of what the user cares about would
  feel broken; mixing two sources needs careful UX (section 4).
- **Privacy of queries:** what people search for is sensitive (names, health, places). A server
  search sees every query.
- **Privacy of authors:** search makes old public posts easy to find for harassers. Mastodon made
  full-text search of others' posts opt-in for this reason.
- **Coverage:** public SocialHub posts are searchable only if authors opt in (search-engine
  visibility is opt-in and off by default, [product.md](../specs/product.md#proposed-audiences)),
  so a public index would start nearly empty.
- **Cost and effort:** small for on-device search, moderate for server search, ongoing for
  ranking, languages and deletes.

### 2.3 What comparable apps do

| App | Post search |
|---|---|
| Signal, WhatsApp | Search of messages **only on the device**; the server can't read them. |
| BeReal | People search only; no search of posts. |
| Mastodon | Full-text search of public posts only from accounts that opted in (`indexable`, since 4.2), plus your own posts, mentions, favourites and bookmarks ([Mastodon docs](https://docs.joinmastodon.org/admin/elasticsearch/), [FEP-5feb](https://helge.codeberg.page/fep/draft/fep-5feb/)). Search needs Elasticsearch/OpenSearch, which many servers don't run. |
| Bluesky | Full-text search of all public posts. |
| Threads, Instagram, X | Keyword and topic search across public content, tied to discovery and ranking. |
| Facebook | Search across your friends' posts and public posts. |

Apps closest to SocialHub's focus (private messengers, BeReal) have **no server-side content
search**. Apps built around reach and discovery have global search.

### 2.4 Options

| Option | What users get | Fit with focus | Privacy | Effort (est.) | Running cost |
|---|---|---|---|---|---|
| 1. No post search | Scrolling and filters only | Fine | Best | 0 | 0 |
| **2. Only on-device search (recommended)** | Search across everything the device can read: own, met, close-friends, followed public posts, saved Fediverse posts | Good: "find again", not "explore" | Very good: queries and index stay on the device | 4–6 weeks incl. Apple | ~0 |
| 3. On-device + public SocialHub server search | Option 2 plus public posts of opted-in authors beyond one's feed | Weaker: discovery | Queries reach the server (mitigations in section 5.4) | +2–3 weeks | small (Postgres) |
| 4. Option 3 + Fediverse server index | Plus remote posts from authors with `indexable: true` that reached our server | Weakest | Same as 3, plus third-party data duties | +2 weeks after federation | small to moderate |

## 3. If yes: how it works

### 3.1 (a) On-device index for the user's own decrypted feed

Met and close-friends posts are end-to-end encrypted; only devices can index them. The device
already decrypts every post it shows, so indexing costs one extra step at the same moment.

**Where it lives:** in the shared Rust core (domain logic belongs there,
[architecture.md](../specs/architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24)),
with platform storage underneath:

| Platform | Index | Storage and protection |
|---|---|---|
| Apple (iOS, iPadOS, macOS) | SQLite FTS5 through `rusqlite` in the core | App container with Data Protection (`completeUntilFirstUserAuthentication`); optionally SQLCipher |
| CLI/TUI | SQLite FTS5, same code | Local state directory, encrypted like the rest of the device state |
| Web | Same schema and queries on SQLite compiled to WASM with the OPFS file backend, or, if that is too heavy for the core's WASM build, a small own inverted index in the core (`fst` crate + posting lists) | Index pages encrypted with the device key before they are written to OPFS/IndexedDB, as the encrypted journal already is. A plain FTS file would expose decrypted text to anything reading browser storage. |

A spike should decide the web variant: SQLite-WASM gives identical behaviour on all platforms;
the own index is smaller (est. 200 KB of WASM vs ~1 MB) but needs its own tokenizer and ranking.

**What is indexed per post:** text, author display name and username, circle (public / met /
close friends, kept only on this device), the post's city if it has one, date, media types,
interests/hashtags, AI label, language, and alt text of media. Never media pixels.

**Size (est.):** an average post is ~200 characters. FTS5 needs roughly 1–1.5× the text.

| Posts on the device | Text | Index |
|---|---|---|
| 5,000 (light user, a year) | 1 MB | 1–2 MB |
| 20,000 | 4 MB | 5–6 MB |
| 100,000 (heavy user, years) | 20 MB | 25–30 MB |

**Sync:** none. Each device builds its own index from the posts it decrypts; a new device indexes
in the background after its normal history sync (posts it can't decrypt are simply not
indexed). This avoids putting a searchable copy of private content anywhere else.

**Keeping it right:** delete a post from the index when its author deletes it, when the user
hides or reports it, when the user blocks the author, and when a connection ends *if* the product
decides old posts disappear on removal (today they stay readable,
[posting.md](../specs/posting.md#removal-and-rotation)). A demoted close friend keeps the posts
they could already read, so their index keeps them too; that is consistent with the key model.

**Languages:** FTS5's `unicode61` tokenizer with diacritics removed (matches "Köln" for "koln"),
plus the `trigram` tokenizer for substring matches and for scripts without spaces (Chinese,
Japanese, Thai). No stemming at first (FTS5's Porter stemmer is English-only); prefix search
("climb*") covers most of the need.

**Privacy:** nothing leaves the device. The index is deleted with the device data on logout or
account deletion (add it to the wipe lists in [privacy.md](../specs/privacy.md#device-side)).

### 3.2 (b) Public SocialHub posts through a server index

Only for public posts whose author opted in to search (a setting, off by default, which also sets
`indexable` if they have a Fediverse identity). Public replies under private parents are never
indexed (the thread would leak).

| Engine | Licence | Fit | Cost at 100,000 users (est.) |
|---|---|---|---|
| **PostgreSQL full-text** (`tsvector`, GIN index, `unaccent`, `pg_trgm` for typos) | PostgreSQL licence | Already running; deletes and visibility changes are transactional (no second copy to keep in sync); good enough up to roughly tens of millions of posts | ~1 KB index per post: 20 GB a year at 50,000 public posts a day; fits the database server; €0–20 extra |
| Meilisearch Community Edition | MIT (Enterprise Edition is BUSL, only sharding is exclusive) ([docs](https://meilisearch.com/docs/learn/self_hosted/enterprise_edition)) | Very good relevance and typo tolerance out of the box, Rust; a second copy of the data that must follow every delete; wants RAM close to the index size | a separate 4–8 GB VM, ~€30–80 |
| Tantivy | MIT | Rust library inside our server; fast; we build replication, sharding and the delete pipeline ourselves | runs on existing servers; more engineering |
| OpenSearch | Apache-2.0 | What Mastodon uses; powerful but heavy (Java, several GB of heap) | €60–150 for a small cluster; overkill |

**Recommendation:** PostgreSQL full-text first. Move to Tantivy or Meilisearch only if
measurements show Postgres is too slow or relevance too weak.

**Ranking:** text match (`ts_rank_cd`) combined with recency decay, and the circle order (people
you know first). No likes-based or engagement ranking, no personalised promotion.

**Languages:** store the detected language per post (`whatlang` crate) and build the `tsvector`
with the matching Postgres configuration where one exists (German, English, French, Spanish, …),
`simple` otherwise; search across both the stemmed and the `simple` vector.

**Deletes and changes:** the index is a column on the post row, so a deleted post disappears
from search in the same transaction. Turning the opt-in off clears the vectors of all the
author's posts (one background job).

### 3.3 (c) Fediverse posts

- Respect the author's choice: only remote posts from actors with `indexable: true` go into any
  search beyond the user's own interactions; if a post carries `searchableBy`
  ([FEP-268d](https://amasecocoa.github.io/fep-ja/fep/fep-268d)), that wins.
- For `indexable: false` authors, a user may still find posts they **interacted with** (saved,
  liked, boosted, replied to), which is what FEP-5feb allows.
- On-device first: remote posts already in the user's feed and saved ones are indexed locally under
  the same rules.
- A server index (option 4) would cover only remote posts that already reached our server because
  someone follows the author, never crawled ones, and inherits the 90-day TTL from the Fediverse
  report. Remote `Delete` and `Update` remove or re-index immediately. Remote authors who later
  set `indexable: false` (seen on the next actor refresh) are removed.
- Our own identity holders publish `indexable` from their SocialHub search setting.

## 4. One search, two kinds of results

One search field in Posts (and the profile's Posts tab, scoped to that person).

```
[ Search posts                                 ] [Filters]
Your circles                     — on this device, instant
  Lena · Close friends · Berlin · 3 Oct   "...climbing gym on ..."
  Tom  · Met · Hamburg · 12 Sep           "...the gym near ..."
Public on SocialHub              — only if turned on: "Search public posts too"
  ...
Fediverse                        — your saved and followed posts
  ...
```

- Local results appear as you type (debounced ~150 ms). Server results come only after the user
  stops typing or presses Enter, and only when "Search public posts too" is on (remembered on the
  device; default off). The two lists are never merged into one ranking: they stay in sections
  that follow the circle order, so the user always knows where a result came from.
- Highlights use the same accent-insensitive matching the Events/Spaces search already has.
- An empty state explains what was searched ("Searched 4,213 posts on this device").
- Recent searches stay on the device only.

### Filters

| Filter | On-device | Server (public) |
|---|---|---|
| Author | yes | yes |
| Circle (close friends, met, others, Fediverse) | yes (only the device knows close-friend status) | public only, so not needed |
| Date range | yes | yes |
| City / location | yes, from post and contact cities on the device | public post city only |
| Interests / hashtags | yes | yes |
| Media type (photo, video, text only) | yes | yes |
| AI label (hide AI-generated) | yes | yes |
| Language | yes | yes |

Close-friend status must never be sent to the server as a filter; the circle filter for private
posts runs only on the device.

## 5. Privacy

1. **No query logging.** Search requests carry the query in the POST body, not the URL, so proxy
   access logs (Caddy) don't record it; application logs never include it; error reports strip it.
2. **No link to the user:** the public search endpoint can be **anonymous** (no session token),
   rate-limited per hashed client address like guest limits (`limits.rs`). Blocks and mutes are
   applied by the client to the results, so the server doesn't need to know who is asking.
3. **No search history on the server**, no personalised suggestions, no "people also searched".
4. **Nothing about private posts** ever reaches the server through search: no private tokens, no
   circle filter, no local result counts.
5. Privacy policy: a short paragraph ("Search on your device stays on your device. If you search
   public posts, our server receives your search words to answer and does not store them or link
   them to your account.").

## 6. Performance at scale

- On-device FTS5: a query over 100,000 posts answers in well under 50 ms on a phone (est.);
  indexing a page of 50 posts takes a few milliseconds and runs after decryption, off the main
  thread (the web core already runs in a Worker).
- Initial indexing of a large history on a new device runs in batches in the background and shows
  "Search is getting ready (40 %)".
- Postgres full-text: with a GIN index, typical queries on a few million rows answer in tens of
  milliseconds; at tens of millions, add date partitions (already suggested for posts) and search
  the newest partitions first.

## 7. Costs

| | 1,000 users | 10,000 users | 100,000 users |
|---|---|---|---|
| On-device search | €0 | €0 | €0 |
| Public search (Postgres) | €0 | €0–5 | €10–20 (disk, a bit of CPU) |
| Meilisearch instead | €15–30 | €30–50 | €50–100 |
| Fediverse server index | €0–5 | €5–15 | €20–50 |

Effort (est., one developer, web + Apple): on-device search 4–6 weeks (core index and queries
2 weeks, web UI 1–2, Apple UI 1–2); public server search 2–3 more weeks; Fediverse inclusion about
1 week once federation exists.

## 8. Recommendation

1. **Build on-device search** as the only post search for now, inside the Posts screen and the
   profile Posts tab, with the filters in section 4. It fits the product, keeps the encryption
   promise and costs nothing to run.
2. **Do not build server-wide public post search yet.** Revisit after launch if people ask for it;
   then Postgres full-text, opt-in authors only, anonymous unlogged queries, in a separate section.
3. **Fediverse:** on-device only, following `indexable` / interaction rules. No crawling ever.
4. Keep "no search" as a valid choice if Marco prefers the purest version; scrolling and filters
   would then be the only way back to old posts.

## 9. Decisions for Marco

1. Post search at all: none, **on-device only (recommended)**, or on-device plus public server search.
2. If public search later: author opt-in default off (recommended, matches the existing
   search-engine opt-in) or on.
3. Whether the public search endpoint is anonymous (recommended) or tied to the account.
4. Whether removing a connection should also remove their old posts from the device (and the
   index), or keep them as today.
5. Web index variant after a spike: SQLite-WASM (same everywhere) or a small own index (smaller).

## Sources

- [Mastodon full-text search docs](https://docs.joinmastodon.org/admin/elasticsearch/), [FEP-5feb](https://helge.codeberg.page/fep/draft/fep-5feb/), [FEP-268d](https://amasecocoa.github.io/fep-ja/fep/fep-268d), [Simon Willison on opting in](https://simonwillison.net/2024/Jun/4/how-do-i-opt-into-full-text-search-on-mastodon)
- [Meilisearch Enterprise Edition and licences](https://meilisearch.com/docs/learn/self_hosted/enterprise_edition), [Meilisearch licence announcement](https://www.meilisearch.com/blog/enterprise-license)
- [SQLite FTS5](https://www.sqlite.org/fts5.html), [PostgreSQL full-text search](https://www.postgresql.org/docs/current/textsearch.html)
- Project documents: [product.md](../specs/product.md), [architecture.md](../specs/architecture.md), [posting.md](../specs/posting.md), [privacy.md](../specs/privacy.md), [rate-limits.md](../specs/rate-limits.md)
