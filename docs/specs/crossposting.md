# Cross-posting to connected channels

Status: Buffer from 5 December 2026. Multiple Buffer accounts and direct managed channels from 11 December 2026, shared by web and Apple.

A signed-in person can connect up to five Buffer accounts or managed channels and also publish
a **public** SocialHub post to the channels they choose. Buffer covers Instagram, Mastodon,
Bluesky, LinkedIn, X, Threads and Facebook. Discord and Telegram use their own APIs. SocialHub is not made or endorsed by Buffer and never uses "Buffer" in its name
(Buffer API terms).

## Why Buffer, and which API

- Buffer's current API is GraphQL at `https://api.buffer.com` with `Authorization: Bearer <key>`.
  Every Buffer user can create a **personal API key** in Buffer → Settings → API
  (`https://publish.buffer.com/settings/api`) and pick its permissions (posts, assets, account).
- OAuth for third-party apps needs a registered app client; it is not used yet. The pasted key is
  the supported way to connect. OAuth can be added later without changing the storage or ops.
- Media goes through Buffer's upload service (`https://uploads.buffer.com/uploads`, tus 1.0.0:
  one request up to 100 MB, larger files in parts), then `createPost` references the asset ids.
- Limits on the free plan: 150 requests per 15 minutes, 600 per day, 1,000 posts per channel per
  30 days; uploads 30 per minute. SocialHub sends at most 10 channels per post.

## Managed Discord and Telegram channels

- The person supplies a Discord incoming webhook URL for a channel they manage, or a Telegram bot
  token and a channel where the bot has permission to post. A successful connection lists the
  destination in the public audience sheet. It starts unselected.
- Direct channels require **Post immediately**. Discord posts suppress automatic mentions.
  Telegram posts can carry an album, with the caption on its first attachment.
- The encrypted preferences record holds each credential. The shared core sends each request
  with only its destination's credential. Direct delivery uses separate server routes and only
  the provider's fixed API origin. The server discards credentials after the request.
- A shared Buffer channel appears once. Its key ending distinguishes channels when several
  Buffer accounts are connected. Refreshing or disconnecting an account affects that account.
- If a direct API loses a response after receiving a post, check the destination before retrying.
  The service may already have published it.

See the [BARQ coverage report](../reports/barq-crossposting-coverage.md) for publishing options that
need separate integration work.

## Decision: where the key lives and who calls Buffer

**The key is stored end-to-end encrypted in the person's synced settings; the server forwards each
Buffer request with the key the client sends for that request, and never stores or logs it.**

- `api.buffer.com` sends no CORS headers (checked with a preflight on 5 December 2026) and Buffer
  says to call it from a server, so a browser cannot call it directly. The Apple app could, but both
  apps share one core and one path, so the server forwards for both.
- The key is part of the `buffer` entry of the encrypted `preferences` record
  (`crates/socialhub-client-core/src/crosspost.rs`, `preferences.rs`). The server only ever sees the
  ciphertext at rest. Other devices get it through the normal settings sync.
- Per request, the core sends the key **in the JSON body** (`buffer_key`), not a header, because the
  host proxy logs request lines and headers can end up in logs; bodies are never logged.
- `crates/socialhub-server/src/crosspost.rs` has no logging at all (a test greps for it), replaces
  the key with `•••` in any Buffer message it passes back, and its database table has no key column.
- The UI only gets `key_hint` (the last four characters).

## What is sent and when

- Only public, top-level posts (`visibility = public`, `kind = post`); met and close-friends posts
  are refused by the server (`409 crosspost_public_only`). The composer shows destinations under
  Everyone. Usable Buffer channels start on until the author saves a selection.
- The post's text, and its media in full quality as stored for the public post (already stripped
  of metadata on the device by `socialhub-media-meta`), read by the server from its own storage.
- Sending happens only once the SocialHub post is **published** (passed moderation). The composer
  stores the choice first (`PUT /posts/{id}/crossposts`, no key); `POST …/send` sends only a
  published post and otherwise answers `waiting`. Held posts and posts waiting for the paid
  partnership answer are sent later: the client calls `crosspost_resume` after sign-in, when the
  app comes back to the foreground, periodically while it stays visible, and after the paid answer. Rows are claimed atomically, so two
  devices never send the same post twice.
- **Send to Buffer** in Connected accounts controls every post. **Post immediately** (`shareNow`)
  is the default. **Add to Buffer queue** (`addToQueue`) uses the account’s schedule. Instagram personal profiles and Facebook groups get Buffer's reminder
  ("notification") scheduling.

## Platform limits in the composer

`crosspost_check` checks each selected channel. A media incompatibility switches that channel off
for the draft and explains how to restore it. Text must fit all channels that can take the attached
media. The author can turn off a platform to use another platform’s larger allowance.

| Network | Text | Images | Videos | Notes |
|---|---|---|---|---|
| Bluesky | 300 graphemes, links count host + 16 | 4 | 1 | |
| Facebook | 5,000 | 10 | 1 | |
| Instagram | 2,196 (line break counts 2) | 10 | 1 | needs a photo or video |
| LinkedIn | 3,000, links count 24 | 9 | 1 | |
| Mastodon | 500 or the server's limit, links count 23 | 4 | 1 | |
| Threads | 500 | 10 | 1 | |
| X | 280, links count 23 | 4 | 1 | standard account limit |
| Discord | 2,000 | Up to 10 total attachments | Up to 10 total attachments | 10 MiB per file |
| Telegram | 4,096 for text, 1,024 with attachments | Up to 10 total attachments | Up to 10 total attachments | Photos up to 10 MiB, videos up to 50 MiB |

Instagram, Threads, Discord and Telegram accept mixed images and videos. Disconnected or locked channels
are blocked; a paused queue warns. The prepared files are also checked for size and format. The
composer enforces platform duration limits, including a three-second minimum for Instagram Reels
and LinkedIn and a conservative 140-second maximum for X. Buffer recommends H.264 video and AAC
audio in MP4 and creates single-video Instagram posts as Reels.

## Results

`crossposts` rows (migration `0044_crossposts.sql`): per post and channel the status (`pending`,
`sending`, `sent`, `queued`, `failed`), Buffer's message for failures, the Buffer post id and link,
the due time and attempts. When Buffer accepts a job, the device refreshes its status after the
due time so later destination errors appear on the post. They are shown only on the author's own post view ("Also posted through
Buffer · only you see this") with Retry for failures, and deleted with the post or the account.
Published public posts expose the service and permalink of each successful cross-post under
“Also posted on.” Channel identities, scheduling, and delivery details stay with the author.

## Ops (shared core, web and Apple)

`buffer`, `buffer_connect{key, provider?, target?}`, `buffer_refresh{id?}`, `buffer_choose{defaults?, mode?}`,
`buffer_disconnect{id?}`, `crosspost_check{channels, text, media}`, `crosspost{post_id, channels, mode}`,
`crosspost_retry{post_id, channels}`, `crosspost_resume`, `crossposts{post_id}`.

Server routes include `POST /crosspost/buffer/channels`, `POST /crosspost/direct/channels`,
`GET|PUT /posts/{id}/crossposts`, `POST /posts/{id}/crossposts/send` for Buffer and
`POST /posts/{id}/crossposts/send-direct` for managed channels. `GET /crossposts/pending` is shared. Buffer URLs are configurable for
tests (`SOCIALHUB_BUFFER_API_URL`, `SOCIALHUB_BUFFER_UPLOAD_URL`).

## Connecting (for people)

1. In Buffer, open Settings → API and create a key with the permissions for posts, assets and account.
2. In SocialHub, open Settings → Connected accounts → Buffer, paste the key (or press "Paste from
   clipboard": the system PasteButton on iPhone, iPad and Mac, `navigator.clipboard.readText` on the
   web with a note to paste into the field when the browser refuses) and press Connect. The key is
   cleaned (surrounding spaces, line breaks and quotes) and its format checked at once with the
   core's rule (8–512 visible characters, no spaces), so a wrong paste is explained before anything
   is sent.
3. Under **Send to Buffer**, choose **Post immediately** or **Add to Buffer queue**.
4. In the composer, open the audience sheet, choose **Everyone**, and use the toggles under
   **Also post to your connected accounts**.

Use **Add another Buffer account** for additional API keys. For Discord or Telegram, choose the
corresponding connection action and enter the managed destination’s credential. Choose the
corresponding toggle under **Everyone** when posting.

## Unclear results (24 Dec 2026)

A large video took longer than the native apps' 30 s request limit. The dropped connection cancelled
the server's job, the rows stayed on `sending`, and the app's resume sent the post again after ten
minutes, several times. Since then:

- The job runs on its own task and saves each channel's result at once. The request answers after at
  most 20 s with the rows as they are; the app reads the result later.
- Only a definite answer counts as failed. A timeout, a broken connection, a 5xx or an incomplete
  answer keeps the row on `sending` with the reason (`checking: true`); there is no retry meanwhile.
- `crosspost/lookup.rs` looks such rows, and rows of an interrupted job, up in Buffer by channel, text
  and creation time (Buffer has no idempotency key): found means sent or queued, a complete listing
  without it means failed, anything else stays unclear. Nothing is ever sent again automatically.
- Every second attempt looks the post up first, so a wrong "failed" can't post twice.
- A Buffer status the server doesn't know counts as queued and keeps Buffer's post id.

## Tests

- `crates/socialhub-server/tests/crosspost.rs`: a mocked Buffer API covers key validation, channel
  listing, defaults, a public post with a photo sent now and queued, a failure with retry, private
  posts refused, a held post sent after publishing, the key never in the database or the stored
  rows, disconnect and guests; and that the module has no logging.
- `crates/socialhub-client-core/src/crosspost.rs`: limits and settings validation unit tests.
- `crates/socialhub-server/src/crosspost/direct.rs`: credential parsing and the direct HTTP requests through a loopback API.
- `frontend/tests/components/crosspost.spec.ts`: settings, mixed accounts in the audience, immediate delivery limits and status.

Live-provider publishing confirmation remains open. Browser proof used synthetic accounts and the
server used controlled protocol responses.

## Connect card (Posts)

A small card at the top of Posts: "Post once, share everywhere", the Buffer networks as icons,
"Connect accounts" (opens Settings → Connected accounts) and a close button. Only a signed-in
account with no Buffer account connected sees it (Discord and Telegram alone don't count). Closing
it or connecting Buffer hides it for good on all the account's devices: the encrypted preference
`buffer_connect_card_dismissed`, with a copy on each device. It stays hidden while the connection or
the choice is still loading. Free accounts see it too; the posting upsell applies after connecting.
Web: `lib/connect-accounts-card.ts`, `ConnectAccountsCard.tsx`. Native: `ConnectAccountsCard` in
SocialHubKit and the app.
