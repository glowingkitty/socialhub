# Fediverse (ActivityPub) as the outermost Posts circle: decision report

**Status:** research and planning only, 28 Nov 2026. Nothing here is implemented or approved.
Federation is outside the confirmed v1 ([product.md](../specs/product.md#posts-feeds-and-communities),
[architecture.md](../specs/architecture.md#selected-technology-roles-and-remaining-design-work)).
Prices and third-party facts were checked on 28 Nov 2026 where a source is linked. Everything else
is an estimate, marked "est.". The companion report on post search is [search.md](search.md).

## 1. Short answer

- **Recommendation: option C (read-only by default, Fediverse identity on demand), built in two
  phases.** Phase 1 is the read-only part (A) done through one SocialHub *service actor*, so
  remote servers see one SocialHub follower and never learn which SocialHub user follows whom.
  Phase 2 adds the personal identity a user creates the first time they reply, like, boost or
  follow back. Nobody gets an actor automatically.
- **Show the interaction buttons from day one**, so read-only never looks broken. In phase 1 they
  open a short sheet ("Replying to the Fediverse needs a Fediverse identity, coming soon"); in
  phase 2 the same buttons open the consent sheet. Marco's worry about read-only being confusing
  comes from hidden or dead buttons, not from read-only itself.
- **Only public posts federate, ever.** Met and close-friends posts, their replies and their
  thread notices never leave SocialHub. A public reply under a private parent does not federate
  either (its `inReplyTo` would reveal the private thread).
- **Do not create personal Fediverse identities before the project's final name and domain are
  fixed.** A handle like `marco@socialhub.example` is very hard to move later (section 6.5).
  The read-only service actor is easy to move, so phase 1 can start earlier.
- **Cost is small up to 10,000 users and moderate at 100,000** (about €0–25, €60–150 and
  €450–1,000 a month on top of today's hosting, est., section 9), *if* we only moderate posts
  that are actually shown, proxy media on demand with a short cache, cap follows per tier and
  keep Sightengine for reported or flagged remote media only.
- **Effort (web + Apple, one developer, est.):** A 6–9 weeks, B 14–21 weeks, C 16–24 weeks (of
  which the first 6–9 are A). Interoperability testing and moderation tooling are a large share.

## 2. Where it sits in Posts

The widening circles ([product.md](../specs/product.md#people-and-posts-in-widening-circles-owner-decision-2026-11-27))
become six for Posts:

1. Close friends nearby
2. People you've met nearby
3. Close friends in other cities
4. People you've met in other cities
5. Everyone you haven't met (followed and discovered SocialHub people)
6. **Fediverse**: one section, newest first, each post marked with its server
   (`@anna@mastodon.example`, instance name in the kicker). No cities: remote accounts have no
   SocialHub home city, and we must not guess one.

Rules that keep circle 6 calm and cheap:

- It loads only when the user scrolls past circle 5 (the feed already windows long lists,
  `frontend/src/lib/windowing.ts`). The server does not fetch, moderate or cache anything for a
  user who never reaches it.
- A daily soft stop fits the anti-doomscrolling goal: after, say, 50 Fediverse posts a day, show
  "That's today's Fediverse" with a "Show more" button. Owner decision.
- Boosts show the original post once ("Boosted by …"), deduplicated by the original's URI.
- Content warnings (`summary`) and `sensitive` media are honoured: collapsed text, blurred media.
- Remote HTML is reduced on the server to plain paragraphs, line breaks, links, mentions and
  hashtags (the `ammonia` crate), so web and Apple render the same and windowing heights stay
  stable. Media reserve their box from the `width`/`height` and `blurhash` Mastodon sends, so
  nothing jumps when they load.
- Sorting stays on the device as today; the server returns circle-6 pages with a cursor, the
  client appends them after circle 5.

## 3. The three options

| | A. Read-only | B. Full federation | C. Read-only by default, identity on demand |
|---|---|---|---|
| Who has an ActivityPub actor | One SocialHub service actor | Every opted-in account | The service actor, plus users who asked for one when they first interacted |
| Read remote public posts | Yes | Yes | Yes, everyone |
| Reply, like, boost remote posts | No | Yes | Yes, after creating the identity |
| Remote people follow SocialHub users | No | Yes | Only users with an identity |
| SocialHub public posts federate | No | Yes, opted-in accounts | Only for users with an identity, from that moment on (earlier posts only if they choose) |
| Incoming replies, likes, boosts on SocialHub posts | No | Yes, moderated | Yes for identity holders, moderated |
| What remote servers learn about SocialHub users | Nothing (one shared follower) | Every opted-in profile and its public activity | Only identity holders |
| Confusion risk | Medium: buttons that can't work | Low for the user, high for privacy expectations | Low, if the consent moment is clear |
| Privacy risk | Lowest | Highest | Low by default, chosen per user |
| Moderation load | Incoming only | Incoming + outgoing + remote reports | Like B but only for the minority with identities |
| Effort (est.) | 6–9 weeks | 14–21 weeks | 16–24 weeks (A first) |

### 3.1 Option A in detail: read-only

- The user types a handle (`anna@mastodon.example`) or pastes a profile link. The server resolves
  it with WebFinger, fetches the actor and shows the profile with its recent public posts.
- **Follow through a service actor.** The SocialHub service actor (type `Service`, e.g.
  `@feed@socialhub.example`, profile text explaining what it is) sends one `Follow` per remote
  account that at least one SocialHub user follows. Posts arrive by push to our shared inbox;
  the server keeps a local list of which SocialHub users want which remote account (that list is
  never federated). When the last SocialHub follower unfollows, the service actor sends
  `Undo Follow`.
- Accounts that approve followers by hand (`manuallyApprovesFollowers`) are skipped: their posts
  are mostly followers-only, which we do not ingest (section 7.1).
- Alternative without any actor: poll the public outbox or the RSS feed Mastodon provides. Cheap
  to build, but it fails on servers with "authorized fetch" (signed requests required), is slow
  and polls constantly. Not recommended except as fallback.
- **Remote author's view:** "SocialHub feed followed you". They can block the service actor;
  Mastodon federates `Block`, and we then stop showing that author to everyone.
- **Why Marco's worry is fair:** a like button that does nothing, or a reply field that never
  arrives, feels broken. Mitigation in A: keep the buttons but make them explain ("Fediverse
  replies aren't available yet" / "Save" works privately). Threads ran with one-way interaction
  for a long time and users accepted it once it was labelled
  ([Engadget](https://www.engadget.com/threads-can-now-show-replies-from-mastodon-and-other-fediverse-apps-224127213.html),
  [TechCrunch](https://techcrunch.com/2024/08/28/threads-deepens-its-ties-to-the-open-social-web-aka-the-fediverse)).

### 3.2 Option B in detail: full federation

- Each opted-in SocialHub account becomes an actor (`Person`) with inbox, outbox, followers and
  following collections, a public key, and its **public** profile only: username, display name,
  public photo, public bio. Never the private profile, contacts, cities, met connections, close
  friends or chats.
- **Outgoing:** public posts (roots, and replies whose whole ancestor chain is public) become
  `Create(Note)`; edits `Update`; deletes `Delete` (with a `Tombstone`); likes `Like`, boosts
  `Announce`, and `Undo` for each. Media are served from public URLs on our domain (public post
  media are already plaintext; see [posting.md](../specs/posting.md#audiences-and-keys)).
- **Signed delivery queue:** each activity is signed (HTTP Signatures) and posted to each target
  server's shared inbox once, not once per follower. Durable queue in Postgres (section 5.4).
- **Incoming:** replies, likes, boosts, follows, mentions, edits and deletes. Replies are
  moderated before anyone else sees them (section 7). Likes and boosts are counted and shown
  ("12 likes, 3 from the Fediverse").
- **Follows both ways:** remote people follow SocialHub users (auto-accept by default, or "approve
  followers" switch); SocialHub users follow remote people from their own actor.
- **Blocks:** user-level blocks (`Block` sent to the remote server, which hides our user from
  them) and instance-level blocks by our admins.
- **Edits and deletes:** remote `Update` replaces the stored copy and re-runs moderation; remote
  `Delete` removes the copy, its media cache and its likes at once. Our `Delete` goes to every
  server that received the post or interacted with it. **Limit:** we cannot force a remote server
  to delete; well-behaved software (Mastodon, Misskey, GoToSocial, Pixelfed, Threads) does, but
  copies, screenshots, archives and scrapers stay out of reach. The UI must say so.

### 3.3 Option C in detail: read-only by default, identity on demand

Everyone can read circle 6 and follow remote accounts privately through the service actor
(exactly A). The first time a user does something that must be visible on the Fediverse, the app
stops and asks.

**Triggers** (each opens the same sheet once):

- opens the reply field under a Fediverse post, or a Fediverse reply on their own post;
- taps Like or Boost on a Fediverse post;
- taps "Follow back" on a remote follower notice (only possible once an identity exists, so in
  practice: "Let Fediverse people follow you");
- turns on "Share my public posts to the Fediverse" in Settings.

Actions that never need an identity: reading, following privately (via the service actor),
saving a post on the device, hiding, muting a server or account, reporting to SocialHub.

**The consent sheet** (plain words, one screen, no dark patterns):

> **Create your Fediverse identity?**
> To reply, like or boost, you need an identity that other servers like Mastodon can see.
>
> Your identity: **@marco@socialhub.example** (your SocialHub username)
>
> **Visible to anyone on the Fediverse:** your username, display name, public photo and public
> bio; what you reply, like and boost there; and your public SocialHub posts **from now on**
> [ ] also my earlier public posts.
>
> **Never shared:** posts for people you've met or close friends, your private profile, who
> you've met, your contacts, your cities and your chats.
>
> Other servers keep copies of what you share. If you delete your identity we ask them to delete
> everything, and most do, but we can't force them.
>
> [Create identity and like] [Not now]

The button names the action that started it ("…and reply", "…and like"), and the original
action completes right after, so the user isn't sent back to square one. "Not now" leaves the
reply text as a draft. The sheet records the consent version and time (`local_actors.consent_*`),
like the existing legal consent record.

**Existing interactions.** Before the identity exists there are none on the Fediverse, so nothing
needs migrating. Private saves stay private. Public SocialHub posts made before do not federate
unless the user ticks "also my earlier public posts"; then the server sends them in the
background, oldest first, rate-limited. Replies and likes from SocialHub users *without* an
identity on Fediverse posts don't exist (the buttons trigger the sheet).

**Reversibility.**

- Settings → Fediverse identity → "Delete my Fediverse identity". The server sends `Delete` for
  every federated post, `Undo` for every like, boost and follow, and finally `Delete(Person)` to
  every server it ever delivered to or received from for this actor (stored per actor, section 5).
- The user stays a normal SocialHub user; their public posts stay on SocialHub.
- The actor URL then answers `410 Gone` with a tombstone. **The handle is never given to someone
  else**: remote servers cache handle → key, and a reused handle confuses or misattributes. We
  keep only the handle and the deletion date, which needs a line in the privacy policy.
- Deleting the SocialHub account deletes the identity the same way (`privacy::erase` gains a
  step that queues these activities before the rows go).
- Re-creating an identity later is allowed with a *new* handle only, or the same one if the
  remote side accepted the deletion (owner decision; simpler: new handle).

**Handle choice and uniqueness.** Default and recommended: the SocialHub username, which is
already unique and fits the Fediverse character set (3–40 characters, a–z, 0–9, `_`;
[rate-limits.md](../specs/rate-limits.md#peer-cards-names-without-a-server-username)). Reserve
system names (`feed`, `admin`, `support`, `abuse`, `security`, `postmaster`, `www`, `relay`).
Guests have no server username and cannot create an identity (they also can't post publicly).
The actor's id is an opaque URL (`https://socialhub.example/ap/users/<uuid>`), the handle is only
`preferredUsername` + WebFinger. Username changes after federation: remote servers often keep the
old handle, so treat the Fediverse handle as fixed once created (show that in the sheet's
"Change" link, or simply don't offer a change).

**The project rename.** See section 6.5. In short: build phase 1 under any domain (the service
actor can move), but create personal identities only on the final domain.

## 4. What a user sees, side by side

| Moment | A | B | C |
|---|---|---|---|
| Opens circle 6 | Posts with server badge | Same | Same |
| Taps Like on a remote post | "Not available" note | Like is sent | Consent sheet the first time, then the like is sent |
| Their own public post | Stays on SocialHub | Federates (if opted in) | Stays on SocialHub until they create an identity |
| Remote reply to their post | Not possible | Appears after moderation | Possible only for identity holders |
| Profile seen from Mastodon | Doesn't exist | Exists | Exists only for identity holders |
| Leaving | Unfollow | Delete identity (copies may remain) | Same as B, only if they created one |

## 5. Rust implementation

### 5.1 Library

| Option | Notes | Verdict |
|---|---|---|
| [`activitypub_federation`](https://docs.rs/activitypub_federation) (Lemmy) | Rust, AGPL-3.0 (compatible with our planned licence). 0.6.x releases (0.6.5 seen); Axum integration, ActivityStreams types, WebFinger, draft-cavage HTTP signatures, signed fetch with recursion limits, object verification helpers, an activity queue with retries. Its queue is in memory, so unsent activities are lost on restart; it can also prepare and sign an activity for our own queue. Its RSA dependency has a known timing advisory (RUSTSEC-2023-0071, Marvin attack) that mainly affects RSA decryption; [deps.rs](https://deps.rs/crate/activitypub_federation/0.5.10) flags it. Check the newest release before use. | **Recommended** for types, signatures, WebFinger and fetching, with our own durable delivery queue. |
| Own thin layer (`serde` types, `rsa`/`aws-lc-rs` signing, `reqwest`) | Full control; we already have Axum, reqwest and a Postgres outbox. More code to get the many interop details right. | Fallback if the crate's API or pace doesn't fit. |
| `actpub-httpsig` | Small crate with draft-cavage and RFC 9421 signatures ([docs.rs](https://docs.rs/crate/actpub-httpsig/0.2.3/source/src/rfc9421/mod.rs)). | Useful for RFC 9421 later. |
| Fedify (TypeScript), Mastodon or GoToSocial as a sidecar | Mature, but a Node/Ruby/Go application server breaks the "Rust backend, no Node app server" rule; a sidecar also splits moderation and deletion logic. | Not recommended. GoToSocial is a good **test peer** (single binary). |

### 5.2 Protocol pieces

- **WebFinger** `/.well-known/webfinger?resource=acct:user@domain` for the service actor and each
  identity; outbound lookups for handles users type.
- **NodeInfo 2.1** (`/.well-known/nodeinfo`): software name and version, `openRegistrations`,
  protocols. Usage numbers are optional; publish rounded figures or none (owner decision).
- **Actor documents** with `publicKey` (RSA-2048, needed for Mastodon compatibility), `inbox`,
  `endpoints.sharedInbox`, `outbox`, `followers`, `following`, `indexable` and `discoverable`
  (both from the user's search setting, see [search.md](search.md)), `manuallyApprovesFollowers`.
- **HTTP signatures:** sign with draft-cavage RSA-SHA256 (what the network expects today) and
  verify both draft-cavage and, later, RFC 9421. Mastodon added experimental receive-side RFC 9421
  in 4.4 behind a flag and still needs the old scheme for compatibility
  ([Mastodon 4.4 for developers](https://blog.joinmastodon.org/2025/07/mastodon-4-4-for-devs/),
  [Mastodon security spec](https://docs.joinmastodon.org/spec/security/)). Check `Digest` on
  incoming bodies and refuse stale `Date` headers.
- **Signed fetches** (GET with a signature from the service actor) so servers in "authorized
  fetch" mode answer.
- **Inbox:** one shared inbox `/ap/inbox` plus per-actor inboxes; answer `202` fast and process in
  the worker. Deduplicate by activity id.
- **Outbox:** a paged collection of public activities per identity.

### 5.3 Data model (new tables, sketch)

| Table | Contents |
|---|---|
| `fed_instances` | domain, software and version (NodeInfo), status `allowed`/`limited`/`blocked`, reason, first seen, failure count, next retry time |
| `fed_actors` | actor URI (key), domain, handle, display name, sanitized bio, icon URL, public key and key id, inbox, shared inbox, `indexable`, `discoverable`, `manuallyApprovesFollowers`, `movedTo`, fetched at, deleted at |
| `fed_subscriptions` | SocialHub account → remote actor it follows privately (service actor), created at. Never federated. |
| `fed_service_follows` | service actor → remote actor, state `pending`/`accepted`, follow activity id, subscriber count |
| `local_actors` | account id, actor uuid, handle, private key (encrypted at rest with a server key), created at, consent version and time, deleted at |
| `fed_follows` | local actor ↔ remote actor, both directions, state |
| `remote_posts` | object URI (key), actor, `inReplyTo`, local parent post id if it replies to us, sanitized text, language, published, updated, CW, sensitive, tags, mentions, attachment list, moderation status, first shown at, expires at |
| `remote_media` | remote URL, post URI, type, width, height, blurhash, cached object key, cached at, expires at, hash-check result |
| `fed_interactions` | incoming like/boost on local posts: remote actor, local post, kind, activity id |
| `fed_deliveries` | activity id, target inbox, body (signed at send time), attempts, next attempt at, last error, give-up time |
| `fed_reach` | per local actor: every server domain it delivered to or received from (needed for complete `Delete(Person)`) |
| `fed_seen_activities` | activity ids already processed (TTL a few days) |

Remote posts live apart from `posts` (which holds signed SocialHub records with audiences and
keys); the feed projection merges them for circle 6 and for remote replies under our posts.

### 5.4 Delivery queue, retries and backoff

- Same pattern as today's outbox worker (`SELECT … FOR UPDATE SKIP LOCKED`, `worker.rs`), but in
  its own table and worker pool so a slow remote can't delay chat or moderation jobs.
- One row per (activity, target shared inbox). Fan-out is per server, not per follower.
- Retry with exponential backoff and jitter: about 1 min, 5 min, 30 min, 2 h, 6 h, 12 h, then
  daily, give up after about 4 days (Mastodon behaves similarly). `410 Gone` from an actor
  inbox drops that follower; repeated failures mark the server `unreachable` and pause it, with a
  slow probe.
- Per-server concurrency limit (e.g. 2 in flight) and a global limit, so one big post doesn't
  open thousands of connections at once.
- Sign at send time (signatures carry a `Date`), keep the unsigned body in the row.

## 6. Identity, domain and keys

### 6.1 Keys

RSA-2048 per actor, generated on the server. These keys only sign public activities, so they are
**not** end-to-end keys and must stay separate from every device and audience key. Store them
encrypted with a server key (staging: Vault). A leaked actor key lets someone impersonate that
user on the Fediverse, not read private content; rotation is possible (`Update(Person)` with a
new key), though some servers cache keys.

### 6.2 Service actor

One per SocialHub server: `Service` type, honest bio ("Follows public Fediverse accounts on behalf
of SocialHub readers. It never posts."), a contact link for remote admins. It also sends reports
(`Flag`) so reporters stay anonymous.

### 6.3 Moved accounts

Honour `Move` (remote account moved): repoint private subscriptions to the new actor. Support
`alsoKnownAs` so a SocialHub user can move an existing Mastodon account *to* SocialHub later
(not needed at launch).

### 6.4 What the identity reveals

Public profile and public activity only. It also reveals, by its existence, that this person
uses SocialHub, which the sheet says.

### 6.5 The rename

- Actor ids are URLs on our domain and handles end in our domain. Changing the domain later means
  every remote follower must move to a new actor. Mastodon's move works only while the old
  domain keeps serving the old actors (`movedTo`) and the new ones list the old (`alsoKnownAs`);
  followers on Mastodon re-follow automatically, other software varies, and old post URLs break
  unless the old domain redirects forever.
- Mastodon separates the handle domain from the server domain (`LOCAL_DOMAIN` vs `WEB_DOMAIN`).
  We can do the same, but the **handle** domain is still permanent.
- **Recommendation:** decide the final name and the federation domain first, keep the old domain
  registered forever if anything federated under it, and start personal identities (phase 2)
  only on the final domain. The read-only service actor (phase 1) can move by re-following from
  a new service actor, because no user identity is attached to it.

## 7. Moderation

### 7.1 What we accept

- Only `Public` and unlisted remote posts. **Followers-only and direct messages are dropped**: they
  would need private handling we don't offer, and Fediverse direct messages are not end-to-end
  encrypted, which contradicts SocialHub's promise for chats. A remote mention of a SocialHub user
  arrives as a notification only if it is public.
- `Create` only from actors a SocialHub user (or the service actor) follows, or replies and
  mentions directed at an identity holder's public posts. Everything else unsolicited is ignored.
- Actor types `Person`, `Service`, `Application`, `Group` (Lemmy communities, read-only).

### 7.2 Checks on incoming posts

The pipeline mirrors public SocialHub posts ([posting.md](../specs/posting.md#moderation-of-public-posts)),
with one cost rule: **check what is shown, not what arrives.**

1. **On arrival (cheap, every post):** instance and actor block lists, rate limits, size caps,
   HTML sanitizing, link/spam heuristics (many mentions, new account, repeated text), and the
   remote `sensitive`/CW flags.
2. **On first display (the first time any SocialHub user's page includes it):** Jev on text and up
   to four images per call (thumbnails we fetch for display anyway); CSAM hash matching
   (PhotoDNA, Arachnid Shield, once approved; [moderation-and-csam.md](moderation-and-csam.md#6-recommendation-for-launch))
   on every image we cache, before it is served to anyone. Outcome `shown`, `hidden` (with "Hidden
   by SocialHub moderation") or `held`. Until the check returns, the post shows a placeholder.
   The result is shared by every SocialHub reader (one check per post, not per reader).
3. **On report or a Jev "sexual"/"minor" flag only:** Sightengine (nudity, AI-generated label) and
   Google Content Safety for prioritisation. Running Sightengine on every remote image is what
   makes the cost explode (section 9).
4. **Replies to SocialHub posts** are always checked on arrival (they appear in our users'
   threads and notifications, the most likely harassment path).

AI label: remote images get the "AI-generated" label only when the remote author marked it
(alt text or a future flag) or Sightengine ran because of a report. Readers who hide AI media
should see a note that Fediverse posts are checked less thoroughly (owner decision on wording).

### 7.3 Blocks and lists

- **Instance blocklist** maintained by admins, seeded from widely used community lists (the
  "tier-0" style lists many Mastodon admins share; check who maintains them and their criteria
  before importing). Levels: `blocked` (nothing in or out) and `limited` (only shown to users who
  follow that account directly; never in replies to others).
- **New-server quarantine:** a domain first seen in the last N days is `limited` until it has been
  around a while. This blunts spam waves from freshly created or open-registration servers, like
  the large Mastodon reply-spam wave of February 2024.
- **User blocks and mutes** of remote accounts and whole servers, on the device and on the server
  (server-side so hidden posts aren't even sent).
- Remote `Block` of our service actor or a local identity is honoured.

### 7.4 Reports

- A SocialHub user reports a remote post: it goes into our queue (`reports.rs`), is hidden for the
  reporter at once, and, if the user ticks "Also tell the other server", the service actor sends a
  `Flag` to the remote server with the post URIs and the reason. The reporter is never named.
- A remote server reports one of our users (`Flag` in our inbox): it lands in the same queue as an
  unverified report.
- DSA Art. 16 notices from non-users (web form) cover remote content too.

### 7.5 Strikes for local users

Federated replies and posts of SocialHub users are public posts: they pass the same check before
they are sent, and a rejected one is a strike under the existing rules
([posting.md](../specs/posting.md#strikes-public-posts-only)). Nothing is delivered while it is
pending or held; a post removed later gets a `Delete` to every server that received it.
Repeated remote reports upheld by a person can count as strikes (owner decision).

## 8. Legal (to be checked by counsel)

### 8.1 GDPR: storing third-party posts

- Remote posts and profiles are personal data of people who never signed up with us. Each
  Fediverse server is its own controller; for our stored copies **we** are controller.
- **Legal basis:** legitimate interest (Art. 6(1)(f)): delivering content our users asked to
  follow, which the author published publicly to the network for exactly this distribution. For
  our own users' identities: contract (Art. 6(1)(b)) on their explicit request (C's sheet).
- **Sensitive data (Art. 9):** posts can reveal health, politics or religion. Art. 9(2)(e)
  ("manifestly made public by the data subject") is arguable only for public posts, which is
  another reason to drop followers-only and direct posts.
- **Information duty (Art. 14):** informing every remote author individually is impossible; rely
  on Art. 14(5)(b) with a public explanation (privacy policy section plus a "SocialHub on the
  Fediverse" page linked from the service actor's profile) and a contact address.
- **Storage limitation:** keep remote posts only while useful: e.g. 90 days after arrival unless a
  SocialHub user saved, liked or replied to it; cached media much shorter (section 9.4).
- **Deletes and edits:** honour `Delete` and `Update` immediately (copy, media, likes). Honour
  objections by e-mail or by the remote admin blocking our domain (we then purge their copies).
- **Our users' data leaving the EU:** federation sends public posts to servers anywhere, including
  outside the EU. That's the user's own instruction to publish publicly (like posting on the open
  web), which the consent sheet must make clear; it is not a processor relationship. Counsel to
  confirm.
- **DPIA:** recommended before launch (new technology, large-scale processing of third-party
  public data, automated moderation).

**Privacy policy wording (draft):**

> **Fediverse.** If you follow accounts on Mastodon and other Fediverse servers, our server
> follows them for you through one shared SocialHub account, so those servers don't learn that it
> was you. We store copies of their public posts and pictures to show them to you, keep them for
> up to 90 days (pictures for up to 7 days) and delete them as soon as the author deletes them.
> If you create a Fediverse identity, your username, display name, public photo and bio, the
> public posts you share and what you reply, like and boost there become visible to anyone on
> the Fediverse and are copied to other servers that we don't control. When you delete your
> identity we ask all of them to delete these copies; most do, but we can't guarantee it. Posts
> for people you've met and close friends, your private profile, contacts, cities and chats are
> never shared. People on other servers can ask us to delete our copies of their posts at
> [address].

### 8.2 DSA

We remain a hosting service and small online platform
([moderation-and-csam.md](moderation-and-csam.md#eu-digital-services-act-dsa)). Remote copies we
store and serve are hosted content for this purpose: the Art. 16 notice-and-action path, Art. 18
reporting of threats to life or safety, and terms that explain how Fediverse content is moderated
(Art. 14) apply. Statements of reasons (Art. 17) are owed to our own users; for remote authors a
`Flag` or notice to their server is good practice. Terms of use need a Fediverse section.

### 8.3 Remote media and copyright

| Approach | What it does | Privacy | Copyright | Cost |
|---|---|---|---|---|
| Hotlink | The app loads images straight from the remote server | **Leaks every reader's IP address and viewing to remote servers**; breaks "no third-party requests" in [gdpr-compliance.md](../legal/gdpr-compliance.md) | No copy made | None for us; can overload small remote servers |
| Proxy, no storage | Our server fetches and streams on request | Remote server sees only us | Transient copies; close to the temporary-copy exemption (§ 44a UrhG / Art. 5(1) InfoSoc) | Bandwidth twice per view |
| **Proxy with short cache (recommended)** | Fetch on first display, re-encode, cache 7 days (thumbnails) / 1–2 days (full size) | Same as proxy | Short-lived copies, removed on `Delete`; same practice as every Mastodon server; takedown via Art. 16 | Bounded by TTL and caps |
| Full mirror (Mastodon default) | Download all media on arrival | Same | Long-lived copies | Largest storage |

Never generate link preview cards for remote posts at launch (more fetching, more copyright and
SSRF surface); show the plain link.

### 8.4 SocialHub's own promises

Federation means public posts of identity holders are copied to servers we don't control and
can be crawled there, which weakens "resistance to AI crawling" for those posts. The consent sheet
and the product copy need to say so honestly.

## 9. Server resources and cost

### 9.1 Assumptions (est.)

| Assumption | Value |
|---|---|
| Users who follow at least one Fediverse account | 30 % |
| Remote follows per such user | 50 average (capped per tier, section 9.5) |
| Unique remote accounts (overlap grows with size) | 1k users: 6,000 · 10k: 40,000 · 100k: 150,000 |
| Posts per remote account per day (incl. boosts) | 2 |
| Posts with media | 40 %, 1.5 files each, ~400 KB after re-encoding, thumbnail ~40 KB |
| Share of incoming posts ever shown to anyone | 30 % (circle 6 loads lazily) |
| Identity holders (C) | 10 % of users, 2 public posts a day, followers spread over 15 servers on average |
| Mastodon-scale reference | Media cache dominates storage on small servers; operators report 50–100 MB per followed account without cache limits ([fedihost](https://fedihost.co/blog/slug/managing-mastodon-storage), [masto.host](https://masto.host/help/why-does-my-small-mastodon-server-use-so-much-database-or-media-storage/)) |

### 9.2 Load

| | 1,000 users | 10,000 users | 100,000 users |
|---|---|---|---|
| Incoming remote posts / day | 12,000 | 80,000 | 300,000 |
| Inbox requests / s (average, peaks ~10×) | 0.15 | 1 | 3.5 |
| Shown and moderated / month | ~110,000 | ~720,000 | ~2.7 M |
| Database growth, 90-day TTL (≈4 KB per post with indexes) | ~4 GB | ~30 GB | ~110 GB |
| Media cache, lazy + TTL (thumbs 7 d, full 2 d, only shown posts) | ~5–10 GB | ~30–60 GB | ~120–250 GB |
| Same without caps (full mirror, 30 d) | ~110 GB | ~720 GB | ~2.7 TB |
| Outgoing deliveries / day (C, identity holders) | ~3,000 | ~30,000 | ~400,000 |
| Proxy bandwidth out to our users / month | ~50–100 GB | ~0.5–1 TB | ~4–8 TB |
| Remote servers fetching our public media (C) | small | ~50–200 GB | ~1–3 TB; one popular post can cause thousands of fetches within minutes |

CPU: signature verification (one RSA verify ≈ tens of microseconds), JSON parsing, HTML
sanitizing and image re-encoding. Image re-encoding is the only heavy part and runs only for
shown media. RAM: the queue and caches are small; Postgres wants the hot part of `remote_posts`
in memory.

### 9.3 Monthly cost in euros (on top of today's hosting, est.)

Hetzner raised cloud prices in April and June 2026 and reports disagree on current figures
([heise](https://heise.de/-11333037), [Hetzner notice](https://docs.hetzner.com/general/infrastructure-and-availability/price-adjustment/));
object storage was €4.99–6.49 base for 1 TB + 1 TB egress, then about €1 per extra TB of egress
([Hetzner object storage](https://www.hetzner.com/storage/object-storage/pricing/)). **Check live
prices before ordering.** Jev costs USD 0.042 per million input tokens
([moderation-and-csam.md](moderation-and-csam.md#openmates-moderation-model-terms)); Sightengine
USD 0.002 per operation above its plans ([encrypted-posts-moderation.md](encrypted-posts-moderation.md#8-costs-estimates)).

| | 1,000 users | 10,000 users | 100,000 users |
|---|---|---|---|
| Compute | €0–10 (fits the existing VM, maybe one size up) | €30–60 (a separate 4 vCPU / 8 GB federation worker) | €120–250 (2–3 workers, one for media) |
| Database | €0–5 (extra volume) | €5–15 | €80–200 (dedicated DB server or bigger managed one) |
| Object storage + egress | €0–7 | €7–15 | €20–60 |
| Jev (text + shown images) | < €1 | €2–5 | €10–40 |
| CSAM hashing | €0 (free tiers, after approval) | €0 | €0–? (PhotoDNA's free monthly cap may be exceeded; ask) |
| Sightengine (reported/flagged only) | €0 (free tier) | €0–30 | €50–150 |
| Human moderation time | 1–3 h | 4–10 h | 20–60 h (needs a paid moderator, not in this table) |
| **Total (est.)** | **€0–25** | **€60–150** | **€450–1,000** |

**The expensive mistake:** Sightengine on every incoming remote image at 100,000 users is about
2.7 M posts × 0.6 images × 2–5 ops × USD 0.002 ≈ **USD 6,500–16,000 a month**. Full media mirroring
adds terabytes. Both are avoidable.

### 9.4 Cost caps

1. **Moderate only what is shown**, once per post for all readers.
2. **Lazy fetching:** circle 6 and its media load only when scrolled to; full-size media only on tap.
3. **Media TTL:** thumbnails 7 days, full size 2 days, a hard total cache size (e.g. 50 GB at 10k
   users) with least-recently-used eviction; expired media are fetched again if someone looks.
4. **Post TTL:** 90 days unless saved, liked or replied to.
5. **Follow limits per tier** (owner decision; suggestion): guests can't follow remote accounts,
   free accounts 50, paid 500. The server stops service-actor follows that no one needs any more.
6. **Daily soft stop** in circle 6 (section 2) also caps moderation volume.
7. **Video:** poster frame only; play by proxying the remote stream without caching, or open the
   original post (owner decision).
8. **Outgoing media** behind a CDN or cache in front of object storage, so the thundering herd after
   a popular post hits the cache.
9. **Per-server inbox rate limits** (reusing `limits.rs` counters in Dragonfly).

## 10. Security

- **SSRF:** every URL we fetch (actors, objects, media, WebFinger) comes from strangers. One
  hardened fetcher for all of it: HTTPS only (HTTP only for `localhost` test peers in development),
  resolve DNS ourselves and refuse loopback, private, link-local, CGNAT, unique-local and metadata
  addresses (the same ranges `limits::ClientIp` already classifies), connect to the checked
  address (no DNS rebinding), re-check every redirect (max 3), size caps (1 MiB JSON, 40 MiB
  media), timeouts, content-type checks. Run it in a worker that cannot reach Postgres, Dragonfly
  or Garage ports directly, or through an egress proxy.
- **Signature verification:** fetch the key by `keyId`; the key owner, the activity's `actor` and
  the object's id must share a domain; never trust an embedded copy of another server's object
  (re-fetch the original for `Announce`); refuse unsigned POSTs; check `Digest` and `Date`.
- **Spam floods:** accept only solicited content (section 7.1), quarantine new servers, per-server
  and per-actor rate limits, caps on mentions per post, drop activities from blocked domains
  before parsing bodies.
- **Media:** decode and re-encode every remote image in a sandboxed worker (strip metadata, fixed
  output formats); never serve remote SVG or HTML from our domain; serve proxied media from a
  separate cookieless subdomain.
- **HTML:** strict allow-list sanitizing on the server; links `rel="nofollow noopener ugc"`; the
  client never renders remote HTML directly.
- **Resource abuse:** recursion limits on fetching reply chains (the crate has one), max thread
  depth fetched, deduplicating activity ids.
- **Keys:** actor private keys encrypted at rest, never in logs, never next to E2E material.

## 11. Effort (est., one developer, includes web + Apple parity)

| Work | A | B | C |
|---|---|---|---|
| Server: fetcher, WebFinger, NodeInfo, service actor, inbox, remote posts, media proxy, TTL jobs | 3–4 wk | 3–4 wk | 3–4 wk |
| Server: local actors, outbox, delivery queue, follows both ways, incoming interactions, edits/deletes, blocks, `Flag`, account deletion | — | 5–7 wk | 5–7 wk |
| Server: identity on demand, consent record, back-fill, identity deletion | — | — | 1–2 wk |
| Moderation: on-display checks, instance lists, quarantine, review tools | 1 wk | 2 wk | 2 wk |
| Web UI (circle 6, remote profile, follow by handle, reports, settings; B/C: compose replies, counts, followers) | 1–2 wk | 2–3 wk | 2–3 wk |
| Apple UI (same) | 1–2 wk | 2–3 wk | 2–3 wk |
| Interop testing (GoToSocial in E2B; Mastodon, Misskey, Pixelfed, Lemmy, Threads by hand) | 0.5 wk | 2 wk | 2 wk |
| **Total** | **6–9 wk** | **14–21 wk** | **16–24 wk** |

Ongoing: blocklist and report handling (hours per month at first, a part-time moderator at
100,000 users), following protocol changes (RFC 9421, quote posts with consent from Mastodon 4.5,
FEPs).

## 12. Risks

| Risk | Option | Mitigation |
|---|---|---|
| Harassment and spam through replies | B, C | Replies checked before showing, new-server quarantine, "only people I follow can reply" setting |
| Users think a deleted post is gone everywhere | B, C | Clear wording in the sheet and on delete |
| Rename breaks identities | B, C | Final domain before phase 2 |
| Cost blow-up from media and per-image APIs | all | Section 9.4 caps |
| CSAM in remote media | all | Hash before serving, blocked instances, runbook in [moderation-and-csam.md](moderation-and-csam.md#reporting-runbook-outline) |
| Weakens the product focus (in-person relationships) | all | Last circle, lazy, daily soft stop, no "trending" |
| Defederation of SocialHub by others (for weak moderation) | B, C | Publish moderation policy, act on `Flag`s fast |
| Library pace or security advisories | all | Pin, audit, keep the own-layer fallback |
| Remote content shown to minors | all | Sensitive media blurred by default, block lists |

## 13. Decisions for Marco

1. **Option:** C in two phases (recommended), A only, B, or none for now.
2. **Timing:** after v1 (recommended) and phase 2 only after the final name and domain.
3. **Who can follow Fediverse accounts:** everyone with an account, or paid only; follow limits
   per tier (suggestion: free 50, paid 500, guests none).
4. **Identity for whom:** paid accounts only (same gate as public posting, recommended) or all
   accounts.
5. **Earlier public posts:** off by default in the consent sheet (recommended) or on.
6. **Remote followers:** auto-accept (recommended) or approve by default.
7. **Followers-only and direct messages from the Fediverse:** drop (recommended) or accept later.
8. **Media:** proxy with short cache (recommended), hotlink or full mirror; videos poster-only or
   streamed.
9. **Sightengine on remote media:** only on reports/flags (recommended) or always (cost).
10. **Daily soft stop** for circle 6 and its number.
11. **Handle reuse after deletion:** never (recommended).
12. **NodeInfo usage numbers:** publish rounded, or none.
13. **Instance blocklist source** to start from, and who reviews it.

## Sources

- [activitypub_federation on docs.rs](https://docs.rs/activitypub_federation), [0.4 announcement](https://socialhub.activitypub.rocks/t/announcing-activitypub-federation-0-4-0-major-rewrite-with-improvements-to-usability-and-documentation/3027), [deps.rs advisory view](https://deps.rs/crate/activitypub_federation/0.5.10)
- [Mastodon ActivityPub spec](https://docs.joinmastodon.org/spec/activitypub/), [Mastodon security spec](https://docs.joinmastodon.org/spec/security/), [Mastodon 4.4 for developers](https://blog.joinmastodon.org/2025/07/mastodon-4-4-for-devs/), [RFC 9421](https://rfc-editor.org/rfc/rfc9421)
- [FEP-5feb: search indexing consent](https://helge.codeberg.page/fep/draft/fep-5feb/)
- Threads and the Fediverse: [Engadget 2024](https://www.engadget.com/threads-can-now-show-replies-from-mastodon-and-other-fediverse-apps-224127213.html), [TechCrunch Aug 2024](https://techcrunch.com/2024/08/28/threads-deepens-its-ties-to-the-open-social-web-aka-the-fediverse), [TechCrunch Jun 2025](https://techcrunch.com/2025/06/17/threads-expands-open-social-web-integrations-with-fediverse-feed-user-profile-search)
- Mastodon storage experience: [fedihost](https://fedihost.co/blog/slug/managing-mastodon-storage), [masto.host](https://masto.host/help/why-does-my-small-mastodon-server-use-so-much-database-or-media-storage/), [Mastodon object storage docs](https://docs.joinmastodon.org/admin/optional/object-storage/)
- Hetzner prices: [price adjustment](https://docs.hetzner.com/general/infrastructure-and-availability/price-adjustment/), [heise](https://heise.de/-11333037), [object storage pricing](https://www.hetzner.com/storage/object-storage/pricing/)
- Project documents: [posting.md](../specs/posting.md), [rate-limits.md](../specs/rate-limits.md), [privacy.md](../specs/privacy.md), [moderation-and-csam.md](moderation-and-csam.md), [encrypted-posts-moderation.md](encrypted-posts-moderation.md), [privacy policy draft](../legal/privacy-policy.md), [trust-moderation.md](../specs/trust-moderation.md)
