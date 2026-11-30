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

## On main, deploying now (b907f72 via socialhub-ff): strike rules v2 (migration 0031)

Single rejected attempt = no strike (flagged image/text marked; flagged image hash-matched and
never re-sent); 3 attempts in 7 days = one strike; threats = immediate strike; reported/published
violations: strike + email + in-app notice deep-linking to the own hidden post with Appeal;
strikes only in Settings → Account and profile → Moderation status; third strike suspends
pending review. Terms/Privacy consent version bumped to 2026-11-30-draft (users re-accept).

Next steps (after socialhub-ff reports "done" for b907f72):
1. On the dev server, dry run then apply the re-evaluation of old attempt strikes (Marco's
   "sexual" strike from 29 Nov 13:25 was a rejected pre-publication attempt and should go):
   `docker exec socialhub-staging-server-1 socialhub-server moderation reevaluate-attempt-strikes --dry-run`
   then without `--dry-run`. Report what changed.
2. Live check: composer flagged image/text, Settings → Moderation status, a hidden-post notice.

## Open, not on main

- Branch `media-metadata` (600ac95, untested in E2B): no originals uploaded (videos that
  needed no transcoding were uploaded as the original file; now remuxed), all photo/video
  metadata stripped in the core before encryption, IPTC DigitalSourceType
  `trainedAlgorithmicMedia` marker for AI public media only, "Download" on own posts, export
  wording. Next: rebase on main (one trivial conflict in `crates/socialhub-server/src/
  moderation_flow.rs`: keep both struct fields `items` and `declared`), run
  `scripts/e2b.sh` rust-lint, rust-test, frontend, playwright (post-download, iphone-video,
  unit), web-core `tests/real/media-metadata.spec.ts`; then the Apple port.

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
