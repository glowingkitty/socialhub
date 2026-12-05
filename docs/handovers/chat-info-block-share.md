# Handover: chat header, chat info, Block, profile Share (5 Dec 2026)

Spec: [docs/specs/chat-info.md](../specs/chat-info.md) (all of Marco's decisions).

## Landed (origin/main)
- `4b19f035` one call button (tap voice, hold/right-click video) + "…"; call lines say voice/video
  (core `call_line`, web `callLabel`, Apple `CallText.line`).
- `7447b757` web chat info, Block + Settings → Blocked people, profile Share + `/u/` links, chat
  viewer swipes through every photo/video and closes like the post viewer.
- `ccf82d31`, `59534491`, `d21bd4ca` server/core Block enforcement (docs/specs/message-requests.md
  "Block"); `193881a6` header width fix; `a525029c`, `fe0f9157` Apple parity.
- Staging: live since 8ec4891f (deployed by the group-invite chat). Checked live with the
  device-check test account: Blocked people, Share link `/u/<account id>`, the link signed out.

## Open
- **TestFlight not built**: the dev server's Tailscale is logged out (`tailscale status`), so the
  Mac is unreachable. After Marco logs it in, run `scripts/apple-remote-release.sh` from
  origin/main; it also covers the voice and group-invite chats' Apple work (tell them the build).
  The Apple app target was only syntax-checked on Linux; the Mac build is its first compile.
- The Apple `/u/*` universal link needs the site-association change in `infra/staging/Dockerfile`
  (included in 8ec4891f) to be served; check `/.well-known/apple-app-site-association` once.
- Pre-existing E2B failures on main before this work (b05c4bdc): typeface, add-contact, circles,
  section-search, post-views, map-detail-corrections, contact-photo, posts-place,
  floating-controls, pinch-navigation, scroll-state, connect-flow, profile-feed,
  artboard-responsive, view-controls, navigation-filters, media-artboards, wireframe-geometry,
  post-sheet, posts-local-media, profile-unified (saved-contact widths). rust-test fails on
  `tests/privacy.rs` (crossposts.author_id from migration 0044 not in `IDENTITY_COLUMNS`).
