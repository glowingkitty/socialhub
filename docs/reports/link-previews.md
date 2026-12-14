# Link previews: research and proposal

Status: proposal, 14 December 2026. Research only; nothing implemented. For discussion with the owner.

## 1. Short answer

- **Today the sender's device builds the preview, and it already travels end-to-end encrypted
  inside the message.** Receivers and our server never fetch anything. This privacy model is right
  and should stay.
- **Previews fail because of how we fetch, not who fetches.** On the web, CORS blocks almost every
  page. On both web and Apple we refuse redirects, so `youtu.be` fails. We also give up when a page
  is larger than 512 KB, and YouTube's title tag sits about 880 KB into a 1.5 MB page. We read
  neither oEmbed nor descriptions, and the card holds only a title and a 160 px, 8 KB thumbnail.
- **Recommendation (option C with a thin relay):**
  - The sender still builds the card.
  - One shared Rust extractor (oEmbed first, then OpenGraph, Twitter cards and JSON-LD) runs in the
    native core and, through WASM, on the web.
  - Fetches go through a small SocialHub **link relay** that keeps no logs, so target sites never
    see the user's IP address.
  - The relay is a blind tunnel for native apps (it learns only the hostname) and a fetch proxy for
    the web (it learns the URL, but no account).
  - The finished card (title, description, site, kind, a larger image of up to ~48 KB) is embedded
    end-to-end encrypted, as today.
- **Do not reuse the OpenMates preview server (A) and do not build a caching preview service
  (B).** Details are in §5.
- **Effort:** phase 1 takes about 8–11 working days, web and Apple together. Phase 2 (anonymous
  relay tokens) adds 3–5 days. The relay can share the staging VM or run on its own €4–6/month VM.

## 2. How previews work today

| | Web (`frontend/src/lib/link-preview.ts`) | Apple (`crates/socialhub-client-core/src/link_preview/native.rs` via `sh_core_link_preview`) |
|---|---|---|
| Trigger | The user taps **Add link preview** under a draft that is only a URL (`MessageComposer.tsx:461`) | Same button (`apple/.../MessageComposer.swift:762`) |
| Who fetches | Sender's browser, `fetch()` with `credentials: "omit"`, `redirect: "error"`, no referrer | Sender's device, Rust `reqwest`, `Policy::none()`, IP checked and pinned (good SSRF protection) |
| Reads | `og:title` / `twitter:title` / `<title>`, `og:image` / `twitter:image` | Same |
| Limits | HTML ≤ 512 KB (bigger means **no preview at all**), image ≤ 1 MB, 7 s overall | HTML ≤ 512 KB, 4 s; image ≤ 1 MB, 3 s; https only, port 443 |
| Output | `{title ≤160 chars, thumbnail: JPEG ≤160×160, ≤8 KB, base64}` | Same |
| Transport | Inside the encrypted chat body (`chat_messages.rs:358`); every receiving client checks it again with `attached_to()` | Same |
| Receiver | Renders the card from the message and never fetches | Same |

Server: none. `crates/socialhub-server` has no link-preview fetcher; the "link previews" in `limits.rs` are group invite links.

### Why it fails (checked with single requests on 14 Dec 2026)

| Cause | Effect | Affects |
|---|---|---|
| **CORS**: pages do not send `Access-Control-Allow-Origin` (YouTube, Spotify, BBC and almost every other site checked) | The browser blocks the read, so "Preview unavailable" | Web, nearly every site |
| **Redirects refused** | `youtu.be/…` answers 303, `lu.ma` answers 301 to `luma.com`, `maps.app.goo.gl` always redirects, and http→https and `www.` hops are common | Web and Apple |
| **Hard 512 KB cap that discards the page** | YouTube watch page 1.5 MB (`og:title` at byte ~878 000), Spiegel 1.9 MB, Instagram 620 KB | Web and Apple |
| **No oEmbed** | We miss the clean, cheap and CORS-enabled endpoints (below) | Both |
| **No user agent / bot walls** | TikTok serves no OpenGraph to a generic client (a 7 KB page with OG tags only to a crawler UA); RA answers 403 to any non-browser client | Both |
| **Consent walls** (EU) | Google, YouTube and many news sites may redirect to a consent page depending on region and cookies. Not reproduced from our host, but known behaviour | Both |
| **Tiny card** | Title and a 160 px thumbnail only; no description, site name, play badge or large image | Both |

### oEmbed endpoints (checked)

| Site | Endpoint | Auth | CORS from a browser |
|---|---|---|---|
| YouTube | `youtube.com/oembed?url=…&format=json` (handles `youtu.be`, Shorts) | none | yes (echoes the origin) |
| Spotify | `open.spotify.com/oembed?url=…` | none | `*` |
| TikTok | `tiktok.com/oembed?url=…` | none | `*` |
| Vimeo | `vimeo.com/api/oembed.json?url=…` | none | `*` |
| X | `publish.twitter.com/oembed?url=…` | none | echoes the origin; the sample returned an empty body, so behaviour is unreliable |
| Instagram / Facebook | `graph.facebook.com/…/instagram_oembed` | **Meta app token** (Meta app review) | `*`, but unusable without a token |

YouTube thumbnails (`i.ytimg.com`) also send `Access-Control-Allow-Origin: *`.

## 3. The OpenMates preview server (read-only survey)

`OpenMates/backend/preview/` is a separate Python 3.12 FastAPI service (httpx, BeautifulSoup and
lxml, Pillow) running on its own small VM behind Caddy. Its README recommends a ~€4/month ARM
VM.

- **Extracts:** OG, Twitter and `<title>` title, description, image, favicon, site name and
  canonical URL. YouTube goes through the official YouTube Data API (10 000 free units a day).
  GitHub repos have a special case. **No oEmbed and no JSON-LD**, and no special cases for Spotify,
  TikTok, Instagram, X or Maps.
- **Fetch:** honest UA, follows up to 5 redirects, 10 s timeout, parses up to 5 MB, no
  consent-wall handling.
- **Images:** resizes on the server (Pillow to WebP) and proxies images.
- **Caching:** SQLite, with metadata for 24 h and images for 7 days, keyed by URL hash. This is
  effectively a 7-day record of which URLs were previewed.
- **Safety and access:**
  - Titles and descriptions pass an LLM prompt-injection check, which costs one model call per new
    URL.
  - SSRF: resolves and blocks private ranges, but redirect hops are not checked again, the IP is
    not pinned (DNS rebinding), and CGNAT and IPv4-mapped addresses are not blocked.
  - Rate limits: per IP, in memory, separate for each worker. The IP is taken from a spoofable
    `X-Forwarded-For`.
  - Logs: URLs (truncated) and titles at INFO, IPs on rate-limit hits, and 7-day Caddy access logs.
  - Access: a Referer allowlist for `*.openmates.org` and an optional shared API key. No user
    auth.

It is a good OpenMates feature, built for OpenMates' needs. Its weak spots are the URL logs and
cache, and the missing oEmbed and redirect checks. Those happen to be exactly what SocialHub needs
most.

## 4. Per-site plan

| Site | Best source | Notes |
|---|---|---|
| **YouTube** (watch, `youtu.be`, Shorts) | oEmbed (title, channel, thumbnail URL) + `i.ytimg.com` `hqdefault.jpg` | No page fetch at all, so no 1.5 MB page and no consent wall. Kind `video` → play badge. Duration needs the Data API (key, quota); skip it. |
| **Spotify** | oEmbed (title, thumbnail) | Kind `audio`. Track, album, playlist and podcast. |
| **TikTok** | oEmbed (title, author, thumbnail) | Thumbnail URLs are signed and expire, so fetch them right away. They end up embedded, so this is fine. |
| **Vimeo** | oEmbed | Kind `video`. |
| **X** | Page OG (`og:title` "name on X", `og:image`) with a crawler-style UA, oEmbed as fallback | Unreliable by nature; fall back to the plain domain card. |
| **Instagram** | Page OG with a crawler UA. It currently returns no OG to anonymous clients, so expect domain-only cards. The official oEmbed needs a Meta app token and app review. | **Open decision 4.** WhatsApp gets rich Instagram cards because it is Meta. |
| **News sites** | OG and Twitter cards; JSON-LD `NewsArticle` (headline, image, date) | Parse the `<head>` as a stream and stop at `</head>` or 2 MB instead of rejecting large pages. Consent redirects: follow, and if we land on a consent host, show the domain card. Never click through or fake consent. |
| **Google Maps** | Follow `maps.app.goo.gl` → `google.com/maps/place/…`; read OG (place name, address) and `og:image` (static map) | Consent wall in the EU is likely. Fallback: parse the place name and coordinates from the final URL's path, then render a **local** map card (kind `place`). Needs a spike. |
| **Luma** | OG on `luma.com/<event>`; JSON-LD `Event` (start, place) | Kind `event`: show date and venue. |
| **Meetup** | OG + JSON-LD `Event` | Pages ~600 KB, handled by the head-stream parse. |
| **RA (ra.co)** | Answers 403 to every non-browser client (bot protection) | Domain card only. We do not evade bot protection. |
| **Anything else** | OG → Twitter → JSON-LD → `<title>` + `meta description` | |

**Rules for every site:**
- Use the oEmbed endpoints only from a fixed allowlist in the core, and only for the providers
  above. Arbitrary oEmbed discovery would let a page send our fetcher to any host.
- Follow at most 5 redirects, and repeat the SSRF check and IP pinning on every hop.
- Send an honest UA. A crawler-style UA is used only for hosts that serve OG to link-preview bots
  (X, TikTok, Instagram), which is how they intend link previews to work.

## 5. Options

### Option A: reuse the OpenMates preview server with a SocialHub exception

- **Boundary conflict:** it needs changes in OpenMates: an exception for our client, its own quotas,
  oEmbed, an end to URL logging and a shorter cache. The owner rule says nothing about SocialHub may
  appear in the OpenMates repo. A "generic API-key tier" might pass that rule, but the motivation
  would still be ours.
- **Privacy:** it logs URLs, titles and IPs, and caches URLs for up to 7 days. That is acceptable
  for an AI assistant, but it breaks our promise that no server records which links are shared.
- **Coupling:** an outage, deploy or LLM-cost change at OpenMates breaks SocialHub, and the two
  products would share one point of legal and abuse exposure.
- **Not a fix anyway:** it has no oEmbed, has SSRF gaps on redirects and needs one LLM call per URL.
- **Verdict:** no.

### Option B: a separate SocialHub preview service (server builds the card)

- Duplicates the OpenMates design in Rust: fetch, extract, resize and a cache. That is about 4–6
  days, plus €4–6/month for a VM.
- The server would hold the URL, the user's IP or session and the result in one place. Caching
  helps speed but builds exactly the log of shared links we want to avoid.
- Receivers would still not fetch, but it centralises trust for no gain over C.
- **Verdict:** no, except as the web half of C (below), without a cache.

### Option C: sender-device-only fetching (recommended), with a link relay

The card is built **only on the sender's device** by one shared Rust extractor:
`socialhub-client-core::link_preview`, compiled natively for Apple and the CLI and to WASM for the
web. That keeps web and Apple at parity by construction. The receiver gets the finished card inside
the encrypted message and never fetches. The relay only moves bytes:

| | Native apps (Apple, CLI) | Web |
|---|---|---|
| Transport | HTTP `CONNECT host:443` through the relay; TLS runs end-to-end from the device to the site (the approach Signal uses for link previews) | `POST /fetch {url, kind}` on the relay; the relay makes the TLS request and returns the capped bytes (HTML head, oEmbed JSON or image) |
| What the target site sees | The relay's IP, our honest UA, no cookies | Same |
| What the relay sees | The client IP, **hostname only**, timing and byte counts. Not the path, not the account | The client IP and the **full URL**. Not the account and not the chat |
| Extraction | In the core on the device | In the WASM core in the browser (the relay returns raw, capped bytes and does not parse) |

Some browser requests could go straight to the site, because YouTube, Spotify, TikTok, Vimeo
oEmbed and `i.ytimg.com` allow CORS. That would show the user's IP to those sites. Recommendation:
send everything through the relay for one consistent rule (open decision 2).

#### What the relay learns, and how to keep it small

- **No accounts:** the relay is a separate binary and process (ideally a separate small VM) with
  no database and no access to the API's database, sessions or logs. Requests carry no SocialHub
  session cookie or token.
- **No storage:** no cache, no request log, and an access log that is off or holds status codes
  only. Panics and errors are reported without URLs. This is a configuration rule, checked by a
  test that greps the relay's log output.
- **Rate limiting without identity:**
  - Phase 1 limits per client IP (in memory, with a short window) and adds a small
    proof-of-relay-use token. The API hands every signed-in device a daily random token. The relay
    checks only that a token is valid for today and rate-limits per token. The API knows which
    device got which token, but the relay holds no mapping, so linking the two needs both logs, and
    the relay keeps none.
  - Phase 2 uses **Privacy Pass-style blind tokens** (RFC 9576–9578, publicly verifiable blind
    RSA, RFC 9474). The API issues, say, 100 blinded tokens a day to each signed-in account, and
    the relay redeems them without anyone being able to link a token to an account, even with both
    logs.
- **The IP still links requests:** the relay sees one IP asking for several URLs (web) or
  hostnames (native). Running the relay on a different host and operator than the API, with no
  logs, keeps that separate from the account. Later option: Oblivious HTTP (RFC 9458) through a
  third-party relay, so no single party sees both IP and URL. That needs a commercial OHTTP relay
  partner (open decision 5).
- **Abuse:** this is an open proxy risk. Limit the relay to ports 443 and 80, use the same
  public-address check and pinning as `native.rs` on every hop, block CONNECT to our own hosts,
  limit bytes per request (2 MB HTML head, 2 MB image) and per token per day, allow only GET, and
  strip cookies and auth headers both ways.

#### Card format v2 (inside the encrypted body; checked again by every receiver)

```json
{"title":"…≤160","description":"…≤240","site":"YouTube","kind":"video|audio|article|place|event|post|link",
 "image":"<base64 JPEG/WebP ≤ 48 KB, ≤ 640 px long side>","image_w":480,"image_h":360,
 "event":{"start":"2026-12-20T19:00Z","place":"…≤80"}}
```

- **No URL inside the card.** The link still comes from the message text, so a card cannot point
  elsewhere (current rule, keep it).
- **Size:** accounts may send 256 KB messages, so a 48 KB image fits. Guests are capped at 16 KB,
  so a guest's card keeps the 8 KB, 160 px thumbnail.
- **Old clients** keep reading `title` and `thumbnail`. Send `thumbnail` alongside `image` until
  every client reads v2.
- **Rendering:**
  - Large-image layout (image on top, title, description, domain) when the image is wide, and the
    compact row for square or small images.
  - Play badge for `video` and `audio`.
  - Date chip for `event`.
  - The domain always comes from the message URL, never from the card.

#### Fetch rules in the core

- Stream the HTML and parse until `</head>` or 2 MB. Decode charsets.
- Follow at most 5 redirects, checking and pinning each hop.
- Use oEmbed first for allowlisted providers, then OG, Twitter cards, JSON-LD (`VideoObject`,
  `NewsArticle`, `Event`, `Place`) and finally `<title>` + description.
- Images: JPEG, PNG or WebP only (no SVG); decode limits as today; re-encode to ≤ 48 KB.
- Strip control and bidi characters (as `clean_title`). Every receiver validates again.

#### UX

- **Automatic:** build the preview when the draft is a single link (WhatsApp behaviour), with an ×
  to remove it, instead of today's button. Add a privacy setting, "Generate link previews", on by
  default (open decision 1).
- **Failure:** keep the plain domain card and drop the "Preview unavailable" line, which reads as
  an error.
- **Links inside longer text:** preview the first link (WhatsApp does). Today only a message that
  is just the URL qualifies (open decision 3).

## 6. Effort (phase 1, web and Apple in the same task per the parity rule)

| Part | Days |
|---|---|
| Core extractor: streaming head parse, redirects, oEmbed allowlist, JSON-LD, card v2 with validation, unit tests with synthetic fixtures | 3 |
| Pluggable fetch transport in the core: native CONNECT client, WASM `fetch`-to-relay client | 1.5 |
| Relay binary (Rust/axum, in the workspace): CONNECT and `/fetch`, SSRF checks, caps, IP and daily-token limits, no-log test; deploy to staging | 2 |
| Web card v2 UI, automatic preview, setting, preview fixtures, proof capture | 1.5 |
| Apple card v2, composer, setting, kit tests, XCUITest stubs, parity pass | 1.5 |
| E2B suites (`rust-test`, `playwright`, `web-core`) and fixes | 1 |
| **Total** | **~10 (8–11)** |

Phase 2 (blind tokens, RFC 9474/9578) takes 3–5 days. A Google Maps spike takes 0.5 days. The
relay itself costs €0 on the staging VM, or ~€4–6/month on its own VM (recommended for
separation).

## 7. Risks

- **Open proxy and abuse:** mitigated by tokens, caps, GET only and the SSRF checks. The relay IP
  may still get blocked by some sites, which then show domain cards.
- **Site changes:** oEmbed and OG behaviour changes without notice (X especially). Cards degrade
  to the domain card and never break sending.
- **Legal:** embedding a small thumbnail of a third-party image is common practice, and WhatsApp
  and Signal do it. It is sent per message and never stored server-side by us. Flag this for the
  licence and AGPL review only if the image size grows beyond thumbnail scale.
- **Hostile pages:** malicious metadata (spoofed titles, injection text) is shown only as plain
  text and never interpreted. Titles can still mislead, so the domain from the real URL is always
  shown.
- **Relay trust:** users must trust that we keep no logs; publish the relay's config and code
  (AGPL). Phase 2 removes the need to trust us for unlinkability from accounts, but not from IPs.

## 8. Open decisions for the owner

1. **Automatic or on tap?** Recommendation: automatic, with a "Generate link previews" setting
   (default on) and an × to remove.
2. **All fetches through the relay, or direct when possible?** Recommendation: always through the
   relay, on web and native alike. Alternatives: let native fetch directly as WhatsApp does, or let
   the web call CORS-enabled oEmbed directly.
3. **Links inside longer messages?** Recommendation: yes, preview the first link.
4. **Instagram:** accept domain-only cards, or apply for a Meta app token for the official
   oEmbed? Recommendation: accept domain-only for now.
5. **Relay hosting:** a separate small VM, or the staging VM for now? Recommendation: the staging
   VM for phase 1, a separate VM before public launch. Consider OHTTP with a third-party relay
   later.
6. **Phase 2 blind tokens before launch?** Recommendation: yes, before public launch, not for
   staging.
