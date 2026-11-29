# Real posting, private close friends, moderation and reports

Status: implemented 27 Nov 2026 (server, shared Rust core, web; Apple written, unrun).
It builds on the selected envelope design in [architecture.md](architecture.md#b-one-post-key-and-one-audience-wrapper--selected):
one random content key per post, wrapped once with the author's audience key.

## Audiences and keys

| Post | Body | Key |
| --- | --- | --- |
| Public | Plaintext, signed by the author | none; media keys are in the plaintext payload |
| Met | Encrypted with a per-post key | wrapped with the author's **met** audience key |
| Close friends | Encrypted with a per-post key | wrapped with the author's **close-friends** audience key |

Media: every photo and video has its own file key and is encrypted in 1 MiB chunks
(`media.rs`, chunked for seeking). Its manifest (with the key) sits inside the post body.
A video carries a poster frame and four keyframes (still images) so a public video can be
checked without decoding video. The client takes them from frames decoded with WebCodecs (rotation
applied), else through a `<video>` element; when this browser can read the file but decode it
neither way (e.g. HEVC where nothing decodes it), the poster is a plain generated placeholder and
there are no keyframes, and the original MP4/MOV is still uploaded (within the original-size cap).
"Couldn’t be played on this device" is shown only when not even the container can be read.

Audience keys are independently random and versioned (`audience_epochs`). Each recipient
gets one packet per version (`audience_grants`: an HPKE grant signed by the author).
Publishing creates no per-recipient data.

### Connecting

A QR scan or request plus acceptance creates the connection, as before. The chat keys are
exchanged by MLS key packages, and both people's clients grant their met key to the other
(`share_audiences`). With "share earlier posts" on (the default), the newcomer also gets the
earlier met versions.

### Close friends are private

- The close-friends list is an end-to-end encrypted owner record (`close_friends`, padded to
  4 KiB buckets so its size does not reveal the count). The server's `close` column is retired
  and `PUT /connections/{id}/close` answers 410.
- **Every** met connection gets a packet for every close-friends version: close friends get
  the real key, everyone else a random 32-byte decoy. Both are HPKE grants of the same size
  and context. The signed epoch manifest carries `key_check` (SHA-256 commitment to the key),
  so a recipient can tell which one it holds; the server cannot.
- A close-friends post is delivered to all met connections. Clients that hold a decoy cannot
  open the post key and hide the post (`body_access: "hidden"`).
- Promotion or demotion rotates the close-friends key for every met connection at once (one
  packet each). A promoted friend can read earlier close-friends posts made since they
  connected through `previous`: the previous version's key sealed under the new one (history
  chain, on unless the promotion was made without history). A demoted friend never receives
  the new key.

### Removal and rotation

Ending a connection raises both minimum versions on the server. The next key share (eager, in
`disconnect`) creates a fresh met **and** close-friends version for the remaining people:
about 1,000 small packets for 1,000 contacts. Rotating close friends on every removal hides
whether the removed person was one. Nobody else's keys change. Old posts stay readable for
everyone who already had their key (a removed person may have kept old keys and copies).

### What the server can still infer

- Who is connected to whom, and how many met contacts an author has.
- That a post is public, met or close friends, its author, time and size, and which audience
  version it uses.
- When an author changes their close-friends list (a close-friends rotation without a
  removal), but not who changed or how many close friends there are.
- **Activity on close-friends posts.** Only people who can read a post like it, reply to it or
  download its media. A like, a reply or a media download on a close-friends post therefore
  reveals that this person is a close friend. Possible mitigations, not implemented:
  cover downloads of close-post previews by every recipient, and anonymous likes.
- Report metadata (who reported what, when) and the content of reported posts.

## Server API

| Route | Purpose |
| --- | --- |
| `POST /posts` | Create a post or reply (`media_refs` for public and private media). Rate limited per account (`limits.account.posts`). Public posts are checked before anyone else sees them. |
| `GET /feed?before&limit` | Root posts of connections, followees and oneself, newest first. Own posts include `status` and `moderation`. Hidden (reported) posts are left out. |
| `GET /people/{id}/posts?before&limit` | One person's posts as the reader may see them (profile Posts tab). |
| `GET /posts/{id}`, `DELETE /posts/{id}` | Read one post; the author deletes it (body, key wrapper, likes and media references at once; media chunks by maintenance). |
| `GET /audiences/of/{author}?kind=close` | The author's versions the caller holds packets for, with signed manifests (key check, chain). |
| `POST /reports` | Report a post, profile or chat message (see below). Rate limited (`limits.account.reports`). |
| `PUT /posts/{id}/audience` | The author changes who can see a root post (see "Changing the audience"). Rate limited like item edits. |
| `POST /posts/{id}/share-link`, `DELETE …` | The author makes a share link for a met or close-friends post (`{token}`), or stops every link of it. |
| `GET /shared/{token}`, `GET /shared/{token}/media/{object}/chunks/{n}` | No account: the signed ciphertext of a shared post and its media chunks (see "Share links"). Rate limited per client address. |

Limits live in the same `Limits` configuration as before (`SOCIALHUB_LIMITS` JSON, `limits.rs`):
`posts` (default 10/min, 120/h, 500/day per account) and `reports` (5/min, 30/h, 100/day).
On top of them, each plan has monthly and daily posting quotas (`quotas`, `GET /me/quota`, errors
`quota_*`; see [subscriptions.md](subscriptions.md)).

## Moderation of public posts

`moderation.rs` (providers) and `moderation_flow.rs` (posts). Configuration:
`SOCIALHUB_MODERATION` JSON, keys in `SOCIALHUB_TYPESAFE_API_KEY` / `SOCIALHUB_OPENROUTER_API_KEY`.

- `none` (default): nothing leaves the server; every public post is **held** for a person.
- `mock`: a deterministic keyword and marker-image test double (development and tests only;
  refused outside development).
- `jev`: TypeSafe's Jev 1.14 decision model, called the way OpenMates calls it: `POST
  https://api.typesafe.ai/v1/systemone` with `{model, state, questions}`, `choice` questions
  with `criteria`, images as a top-level `assets` map referenced from `state` (at most four per
  call, PNG/JPEG ≤ 1 MiB, ≤ 1568 px), the `TypeSafe-Danger-Zone-Images` header for images,
  OpenRouter `typesafe/jev-1.14` as text-only fallback.

Flow: the post is stored as `pending_moderation`, then checked right away (text, every photo
decrypted with its plaintext key and re-encoded at most 1568 px, video poster and keyframes).
Outcomes: `published`, `blocked` (the author sees the reason) or `held` (a person reviews it).
A provider error leaves the post pending; maintenance retries it. Nothing pending, held or
blocked is shown to others. Thresholds: block when p(block) ≥ 0.8 with a named category,
review from 0.4 or when the model is uncertain; anything touching child safety from 0.4 is
blocked.

Private (met, close-friends) posts are never scanned.

## AI labels

Public photos and videos are checked for AI generation or modification (Sightengine `genai`;
`ai_detect.rs`): one image per photo (the feed variant), a video's poster plus its keyframes.
Media scoring at or above the threshold (0.8) get the "AI generated" label on the post, in the
grid and in the viewer. Met and close-friends media are end-to-end encrypted and never sent.

**At upload, not only at Post** (owner decision, 29 Nov 2026): while a draft is public, the
composer asks for each item's check as soon as its upload is complete
(`POST /media/ai-check` with the item's manifest; web-core and Apple op `media_ai_check`). The tile
shows a quiet "checking" dot, then, for AI media, the same AI label as published posts with the
hint "This looks AI-generated. It will be labelled as AI on your post." Typing and adding media
go on meanwhile.

- **Only public drafts.** The server sees public media anyway; the manifest (with its key) is
  sent for this check only while the audience is Everyone. A Met or close-friends draft is never
  checked; switching to them drops the label, switching to Everyone starts the check then.
- **Checked once.** The server keeps only the verdict per media object (`media_ai_checks`:
  object, owner, the objects it looked at, score, label, calls), never the media or the key, and
  the row goes with the object (unattached uploads expire after a day as before). Posting reuses
  the verdict when the post's manifest has exactly the same objects, so nothing is checked or
  paid for twice; media without an upload-time verdict are checked at Post as before.
- **Owner only, rate limited:** the caller must own every object (uploaded, post media);
  20/min, 200/h, 600/day per account (`ai_check_rate_limited`).
- **Failures show nothing.** A provider error or a check slower than 30 s leaves the tile as it
  is (`{ai: null}`); the check runs again at Post and posting applies its result.
- **Removing** an item drops its pending result (the provider call itself may still finish).

## Strikes (public posts only)

A public post the automatic check rejects is **never published**, not even to its author's own
feed. It leaves the feed tables and goes to an admin-only `rejected_posts` record (content, media
references, category, the model's verdict and score, timestamps, account) so people can review
false positives. The author keeps the draft in the composer, sees the category and reason, and
can edit and try again or discard it. Records are kept 90 days
(`moderation.rejected_retention_days`), or longer while a strike or suspension they caused is
active.

Each rejected public post is a strike that counts for 30 days (`strike_days`, rolling). A public
interest tag the check clearly blocks is a strike too (`strikes.post_id` is null, the reason names
the tag; docs/specs/interests.md); a rejected private tag or an uncertain answer is not:

| Active strikes | Consequence |
| --- | --- |
| 1 | Warning: the rule and what further violations lead to. |
| 2 | No public posts for 7 days (`public_block_days`); the composer shows the end date and warns that one more strike suspends the account. |
| 3 | Suspension for 30 days (`suspension_days`): no posts or replies of any audience, no new connection requests; reading and chats continue. The admin is emailed (`SOCIALHUB_ADMIN_EMAIL`, staging: Vault) with the account, the strike history and the review commands. |

`GET /me/moderation` returns the standing. Admin commands:

```sh
socialhub-server moderation suspended                      # suspended or paused accounts
socialhub-server moderation account <id|username>          # strikes, restrictions, rejected posts and tags
socialhub-server moderation rejected-media <post id> <dir> # decrypt a rejected post's media for review
socialhub-server moderation strike-remove <strike id> --note "…"   # false positive; recomputes restrictions
socialhub-server moderation lift <account> | extend <account> --days N
```

Met and close-friends posts are **not** automatically moderated and **never** get strikes; only
the report flow applies. The reasoning is that posting to people you have met in person is a
higher barrier than posting publicly. **This should be reconsidered** once the service grows (for
example strikes from reports that a person upheld).

## Reports

`reports.rs`. Every post has a menu with **Report post** (others) or **Delete post** (own).

- Public post: the server uses its stored plaintext.
- Met or close-friends post: the reporter's client discloses that **one post's content key**.
  The server opens the stored, author-signed ciphertext with it, so the evidence is verified
  (`verified = true`) and no audience key leaves a device. The media manifests inside the body
  let the server decrypt that post's photos for the check.
- Profile or chat message: the reporter's plaintext (unverified; message franking is open).

The reported post is hidden for the reporter at once (`post_hides`). The content is checked by
the model; a `block` restricts the post for everyone but its author until a person decides.
People review with:

```sh
socialhub-server moderation queue                    # held/restricted posts and open reports (JSON)
socialhub-server moderation decide <post|report id> allow|remove|dismiss [--note "…"]
```

Evidence is erased 90 days after a decision (maintenance).

## Changing the audience

The author can change who sees a post at any time, in every direction (owner decision, 28 Nov
2026). The post keeps its id, so replies and likes stay; the core signs a new version of it
(`change_post_audience`, op `post_audience`, `PUT /posts/{id}/audience`):

- **To public**: the body goes in the clear through the full public check (text and every
  media variant, as for a new public post). Until the check passes nobody else sees the post.
  A blocked change brings the private version back and counts a strike; a held change waits
  for review; when the check cannot run, nothing changes (`503 moderation_unavailable`).
  Moving to public counts against the public quotas like a new public post.
- **Public to met or close friends**: the plaintext copy is replaced by a body sealed with a
  new content key, and every media file gets new keys (the core downloads, decrypts and uploads
  it again; the server knew the old keys, so it refuses reused objects with
  `media_must_be_rekeyed`). The old objects are purged at once.
- **Between met and close friends**: the body is sealed for the other audience's current key.
  The media keep their keys (they never left the encrypted body).

Replies keep their own audience (`reply_audience_fixed`). The apps say before every change that
people who could see the post before may already have seen it or kept a copy.

## Share links

A single post can be shared by link (owner decision, 28 Nov 2026):

- **Public posts**: anyone can share `/p/<id>` (and its QR code); no key is involved.
- **Met and close-friends posts**: only the author can. The server issues a random token and
  stores only its keyed hash (`post_share_links`); the link is `/s/<token>#k=<content key>`.
  The key is in the URL fragment, which browsers and apps never send to a server. The media
  keys are inside the encrypted body, so the content key opens the text and every file.
- **Viewing**: `GET /shared/{token}` returns the signed header, the ciphertext body and the
  author's username and signing key, never the audience or the key wrapper; media chunks come
  from the same route and only for objects the post references. The viewer's device checks the
  signature and decrypts. The page says only "Shared with you via link" and works without an
  account (read-only, with an invitation to join).
- **Stop sharing**: one button deletes every link of the post, then the author's device seals
  the post again for the same audience with a new content key and new media keys (the old
  objects are purged), so a key from an old link opens nothing. Audience members read it with
  the new key as before. Any audience change also ends the links.
- **The fragment never leaks**: the web app reads the key before anything else and replaces the
  address with `/s/<token>` (no key in the address bar, history or bookmarks), the page sets
  `no-referrer`, and nothing logs or reports the URL. The author sees "Shared by link" on the
  post and is warned once that anyone with the link can read it, including whoever it is
  forwarded to, until they stop sharing.

## Clients

- Shared core (`audience.rs`, `posting.rs`, `timeline.rs`): close-friends record, decoys, key
  check and chain, delete, report with the post key, author pages; the web/Apple op dispatcher
  adds `media_prepare`/`media_preview`/`media_keyframe`/`media_discard`, `post` with media
  handles, `post_delete`, `report`, `author_page`, and `post_media` bytes (manifests with keys
  stay in the core).
- Web real mode: photo/video posting, decrypted media in feed, profile and viewer, post
  options menu, report dialog (says that an encrypted post's content is sent), own-post status
  notes with the reason, and the Community Guidelines page (`/legal/guidelines`).
- The public fixture demo keeps its dummy posts; real builds show fixture posts only in the
  guest preview (labelled "Dummy"), never mixed into a signed-in feed.

## Tests

- `crates/socialhub-server/tests/posting.rs`: two and three users (met and close-friends
  audiences, server cannot see close friends, equal packet sizes, demotion, removal and
  rotation, newcomer after rotation, history chain for a promoted friend, author pages,
  deletion), public moderation of text and images with review, reports with verified post keys
  and forged-key rejection, post rate limit.
- `crates/socialhub-server/tests/post_sharing.rs`: audience changes in every direction (likes
  stay, re-keyed media, purge of the public objects, a blocked change stays private with a
  strike), share links (author only, the key never in a request, the token stored as a hash,
  viewing without an account with media, no audience in the response, stop sharing breaks old
  links while members keep access, public posts need no key).
- `frontend/tests/flows/posts-sharing.spec.ts`: the dialogs, the one-time warning, the viewer
  page without audience or actions, the key stripped from the address, stop sharing.
- `frontend/tests/real/posting.spec.ts`: three browsers against the real server.
- `crates/socialhub-server/examples/moderation_eval.rs`: the moderation evaluation
  ([report](../reports/moderation-and-csam.md#evaluation)).
