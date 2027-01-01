# Generated default avatars

**Version 2** (1 January 2027): the picture is one of the fifty drawn animals and things on one of
its five backgrounds, picked from the same key (`docs/specs/drawn-pictures.md`, vectors in
`generated-avatars-v2.vectors.json`). The pattern of version 1 below is no longer shown; the
`generated_avatar` op still returns it for builds that draw it. Everything about the key still holds.

Owner request, 30 Nov 2026. Every identity without a photo (a guest, or an account that has not
set a profile picture) shows a deterministic avatar drawn from its public identity key: a colour
from the app palettes and a mirrored grid pattern (identicon, not emoji). Nothing is stored,
uploaded or transferred, so there is nothing to moderate; any device that knows the key draws
the same picture. Real photos always win: once someone sets a private profile picture, their
connections see that photo (end-to-end encrypted, `docs/specs/profile-images.md`) instead.

## The key

The account's Ed25519 **signing public key** (`signing_public_key`, the 32 decoded bytes):

- A guest creates it with its device identity; an account upgrade keeps it (the core refuses a
  login whose identity changed), so the avatar stays the same from guest to account.
- The server publishes it with every person view (`state::public`: connections, requests,
  following, chat senders, post authors, public preview), connections pin it, and readable post
  views from the core carry it as `author_key` (also shared post links).
- Surfaces that know no public key (demo fixtures, mocked previews) use the UTF-8 bytes of
  `socialhub-person/<app person id>` instead. The own profile before the device has an identity
  shows the person glyph (there is no key yet).

Saved contacts are address-book entries, not identities: without a photo they keep their
initials. Groups keep their group picture.

## Algorithm (version 1)

1. `d = SHA-256("socialhub/generated-avatar/v1" ‖ 0x00 ‖ key)`.
2. Background: palette entry `d[0] mod 8` of `#AE5136`, `#167B80`, `#8858A8`, `#3F7D4E`,
   `#B4476E`, `#8A6A3B`, `#3B72A6`, `#197B68` (terracotta, lagoon and orchid accents plus the
   placeholder palette). Pattern colour `#FFFFFF`.
3. Pattern: a 5 × 5 grid mirrored left to right, 15 free cells (rows 0–4, columns 0–2, cell
   `i = row × 3 + column`). For attempt `t = 0 … 14`, the cells are bits 0–14 of
   `d[1 + 2t] | d[2 + 2t] << 8`; the first attempt with 4 to 11 cells set wins, else
   `0b010101010101010`. Column `c` of a full row shows free column `min(c, 4 − c)`.
4. Drawing on a 160 × 160 tile: the background square, then every set cell as a 20 × 20 square at
   `(30 + 20 × column, 30 + 20 × row)`, all in one path (no seams; the grid stays inside the
   round mask). The web SVG is
   `<svg … viewBox="0 0 160 160" data-avatar="generated-v1"><rect … fill="<bg>"/><path fill="#FFFFFF" d="M30 30h20v20h-20z…"/></svg>`.

A new look needs a new version (domain string and `data-avatar`) so old and new clients never
disagree silently.

## Contrast and accessibility

The picture is the same in light and dark mode. The white pattern has at least 4.5:1 against
every background colour, and every background colour at least 3:1 against the light and dark
page backgrounds of all palettes (checked in the Rust tests). Names stay the label: avatars sit
next to the visible name or carry it as `alt`/accessibility label, so colour is never the only
cue.

## Implementations

- Reference: `crates/socialhub-client-core/src/avatar.rs`; the shared op `generated_avatar`
  (`{"key":<base64>}` or `{"person_id"}`) in `socialhub-web-core`, which the Apple core bridge
  runs too.
- Web: `frontend/src/lib/generated-avatar.ts`, a synchronous byte-for-byte port (the fixture
  demo has no WASM core, and rendering must not wait for the worker). `media.ts` `avatarSrc`
  returns it for every person whose `avatar` is empty.
- Apple: `SocialHubKit/GeneratedAvatar.swift` (same port) drawn by `GeneratedAvatarView`.
- `docs/specs/generated-avatars.vectors.json` holds the golden vectors (key → palette, cells,
  SVG); the Rust, TypeScript and Swift tests all check them. Regenerate only for a new version:
  `UPDATE_AVATAR_VECTORS=1 cargo test -p socialhub-client-core --lib avatar`.
