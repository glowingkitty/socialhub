# Short share links and the share sheet

Stable short codes (`/s/<code>`) for sharing a space, event, post or profile. Old long links
(`/?panel=space:<id>#spaces`, `/p/<id>`, `/u/<id>`, and the private post links
`/s/<token>#k=<key>`) keep working unchanged.

## Server contract

| Endpoint | Meaning |
| --- | --- |
| `POST /short-links` | Signed in. Body `{"kind":"space"\|"event"\|"post"\|"profile","id":"<id>"}` gives `{"code":"<code>"}`. The same `(kind,id)` always gets the same code. |
| `GET /short-links/{code}` | No account, rate limited per client address. Gives `{"kind","id"}`. Unknown or malformed codes are all `404 unavailable`. |

Rules:

- A code is 3 to 15 characters of `[a-z0-9-]`. Private-post share tokens (`/s/<token>`) are 16 to 64
  characters, so a client treats 15 or fewer characters as a short code.
- Public spaces and public events get a readable slug of their title (umlauts folded: `ä`→`ae`,
  `ö`→`oe`, `ü`→`ue`, `ß`→`ss`), cut to 15 characters. A clash appends `-2`, `-3`, and so on. Reserved
  words (`api`, `assets`, `pwa`, `s`, ...) and empty slugs fall back to a random code.
- Posts, profiles and non-public events get 10 random characters from a CSPRNG over an alphabet
  without `0`, `o`, `1`, `l`.
- Codes are never reassigned, also not when the title changes (table `short_links`).
- Spaces must exist and not be hidden; events must be catalog events or readable by the caller; a post
  must be public (otherwise `409 not_shareable` for its author, `404 unavailable` for others; private
  posts keep `POST /posts/{id}/share-link`); a profile must be the caller's own or an existing
  account.

Core ops (web-core `Session::call`): `short_link_create` (`kind`, `id` -> `{code}`) and
`short_link_resolve` (`code`).

## Web client

- `lib/short-link.ts`: `shortLinkFor(kind, id)` (remembered per item) and the public lookup.
  Opening `/s/<code>` (3 to 15 characters) replaces the address with the long link of the target
  before the app renders, so the app opens exactly what the long link opens (Space or Event panel,
  post, public profile `/u/<id>`; sample people are `/u/~<id>`). An unknown code lands on the start
  page.
- The demo (no server) derives a deterministic code from the sample data, so it never shows the
  long link. Projects have no short link kind and show their long link.

## The share sheet

One bottom sheet over the blurred page (`ShareSheet`, built on `BottomSheet`), used by spaces,
events, projects, profiles and posts. It holds:

- a QR code of the short link (tap to enlarge),
- the short link in a readable, typeable row without `https://`, with Copy (the full URL is copied)
  and the system share sheet where the browser has one,
- Recent contacts and groups, to send the link in a chat. The message carries the long link so the
  chat shows the card of the space, event or post,
- Repost and Quote, for posts only.

Public posts show the short link (falling back to `/p/<id>` if it cannot be made). Met and
close-friends posts keep their key link (`/s/<token>#k=<key>`) with the one-time warning and Stop
sharing. Private events and projects get no link, only the chats that may receive them.
Apple twin: `ShareSheet.swift`, `ShortLinks.swift` in SocialHubKit.
