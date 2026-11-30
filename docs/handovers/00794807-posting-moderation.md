# Handover: posting, moderation and media chat (30 Nov 2026)

Paused on Marco's request (Claude usage). Main is green for this chat's work; staging was being
deployed by the invite-links chat (socialhub-ff) from main b907f72 when this was written.

## Done and live on staging (web + Apple ported; Apple built only as the kit, tests written/unrun)

- Share links open the author's profile Posts tab with the shared post pinned for the visit;
  guests see the author's public posts (`GET /public/authors/{id}/posts`).
- Names by audience (private name on met/close posts, username on public), own profile shows
  private name + @username; audience/link icons only for the author; one icon set
  (globe/people/star, heart only for likes).
- Composer: shared place picker (same as "Where you met"); attachment preview in the post viewer;
  icon-based photo editor (crop presets, rotate, straighten, adjustments, 6 filters, Reset),
  editing on the device before processing/upload/AI check.
- Full-screen viewer: eased comments drawer, expand caption only when cut, like/comment on the
  right, no swipe flicker, past the end → "Around you", closing lands on the post last viewed.
- Hide AI-generated media filter (synced private setting); post place opens the map of its list.
- Author name/avatar always open the author's profile (regression fixed); plain author row.
- Moderation (server + web + Apple): equal rules for all posts, report sheet with immediate
  answer per post version (hide, block, human review), edit posts ("edited"), comments inherit
  the post's audience (author can delete), statements of reasons + appeal, auto-suspension
  pending human review (no automatic deletion), paid-partnership label/toggle/question,
  ads/spam prompt rules (real eval ≈ $0.05, docs/reports/moderation-ads-spam-eval.md),
  Community Guidelines and Terms in plain language. Blocks sync across devices.

## Also live on staging (web; deployed 54fd890, migrations at 0031)

- Strike rules v2: a single rejected attempt gives no strike (flagged image/text marked in the
  composer, flagged image hash-matched and never re-sent); 3 attempts in 7 days = one strike;
  threats = immediate strike; reported/published violations: strike + email + in-app notice that
  opens the own hidden post with Appeal; strikes only in Settings → Account and profile →
  Moderation status; third strike suspends pending human review (never deletes). Terms/Privacy
  consent version 2026-11-30-draft (users re-accept).
- Re-evaluation applied on staging (`socialhub-server moderation reevaluate-attempt-strikes`):
  1 strike revoked, Marco's "sexual" strike of 29 Nov (a single rejected attempt); nothing else
  changed. glowingkitty has 0 active strikes.
- Media: no originals uploaded (videos that needed no transcoding were uploaded as the original
  file; now remuxed); all photo/video metadata stripped in the core before encryption (EXIF, GPS,
  XMP, ICC, comments, MP4 udta/meta, dates); IPTC DigitalSourceType `trainedAlgorithmicMedia`
  only on AI-flagged public media; "Download" on own posts (same stripped bytes); export wording.
  Verified live: a photo posted with camera/GPS/date/place/comment downloads with none of them.

## Apple: paused until Friday (Marco, 30 Nov). What Apple still needs

Already ported and on main (kit builds; app not compiled, tests written/unrun): everything above
up to and including strike rules v2. Still to port from the web:
1. Media metadata (web commit 54fd890): the shared core already cleans media in the web-core
   dispatcher; check the Apple path (`sh_core_call` media ops, `PostMediaProcessing`) runs the
   same `socialhub-media-meta` cleaning before encryption (photos, videos, posters, chat,
   profile, background, sticker media); write the AI marker for AI-flagged public media
   (re-upload the item like web post-uploads.ts); "Download photo/video" on own posts (share
   sheet / save to Photos); export wording; tests.
2. Verify on the first Mac build: all app-target Swift from this chat (only `swiftc -parse` and
   the kit build ran on Linux), the XCUITests listed in apple/README.md "Written but unrun",
   and the comment menu inside the viewer opened from a map pin's post sheet.

## Decisions for Marco

1. Nudity rule now applies to all posts and comments (guidelines draft says so) — confirm.
2. Per-video allowances (proposed: Free 2/month 1/day; Plus 5 (2); Pro 15 (3); Max 40 (5)).
3. Delete the smoke-test accounts on staging (~42 of the 100 beta slots)?
4. Remove the remaining "checked" notices for events, projects, tags and group names?
5. Apple uses SF Symbols where web uses its own line icons (not on the allowed-differences list).
6. Apple JPEG vs web WebP for edited transparent photos; nearby places as buttons vs radios.

## Known pre-existing failures (also on main before this work)

Playwright: view-controls, posts-discovery, section-search, post-views, media-grid-layout,
artboard-responsive, add-contact-previews scanner, circles, navigation-filters,
map-detail-corrections, posts-local-media, wireframe-geometry, floating-controls, profile-feed.
web-core: connected ×3, guest-preview, tabs, calls (missed/decline), chat-files guests, and others
from the invite-links change — compare against main before blaming new work.
