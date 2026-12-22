# SocialHub release status

Audit of 22 Dec 2026, 02:00 UTC. `origin/main` = 4879de0e9 (20 Dec, TestFlight build 13);
`origin/dev` = 6947a0e58 (50 commits ahead). Codex is out of weekly usage until 27 Dec, so its
chats are taken over by Claude chats (one each).

Release blockers found: Tier 1 web lane overran its 30-minute limit on shared frontend changes
(all ~290 specs in one sandbox); Tier 1 failed on test failures that also fail on main; Tier 2
could not start Apple (`apple-daily.yml` was disabled, now active) and has 3 new web failures plus
1 flake on dev. Fixes: web sharding and baseline gate (a75a9f587), Apple baseline gate (cd05bbbdc).

| Feature | Chat | Where it is | Blocker | Action |
|---|---|---|---|---|
| Three-tier CI | b8b40b78 | dev; composer fixture fix (3 commits) only in `work/ci-apple-composer-fixture` | Codex out; Tier 1 timeout and strict baseline | Taken over by the release chat; gates submitted |
| Multi-account | 1431bfa2 | 24 commits only in `.local/wt-multi-account` (one marked WIP) | Tier 1 web timeout (exit 124, 465162a40) | Check the WIP commit, rebase, resubmit on the sharded gate |
| Offline QR | a677f35c | main (build 13) | none | none |
| Composer and keyboard | 79384128 | dev (9967e98b4, 3c89a2f15) | waits for promotion | promote |
| Space page | bd886af7 | dev (3bc454047) | waits for promotion | promote |
| Profile redesign | 4f89e5d6 | main (build 13) | none | none |
| Profile paging and tabs | 84affe45 | rebased candidate 72cdb7d06 in Tier 1 | Apple Tier 1 failures; 18:36 run errored | Takeover running (Claude) |
| Tab state | 8ea03109 | dev (f4b985c40) | waits for promotion | promote; takeover idle |
| Spaces and events redesign | dba6fb2f | dev (de8859bc5); follow-up d74425978 in progress | Apple EventsUITests failures | Takeover fixing its own tests |
| Cropper | cfd89440 | candidate 160a48ee9 left `pending` since 21 Dec 00:18 | Tier 1 never finished | Resubmit after rebase |
| Where we met | 3a376819 | `work/met-card` (3 commits) | Tier 1 errored 18:31 (infra) | Rebase and resubmit |
| Privacy at rest | 5e8f6d8a | main (build 13) | none | none |
| Dummy data | 74e30eb9 | main | none | none |
| Live Activity and reminders | d2d68626 | `.local/wt-liveact` (5 commits); partly on dev (d7767edc7) | Apple Tier 1 "Run affected tests" on all 3 platforms (da9eb4343) | Resubmit on the Apple baseline gate; fix any new failure |
| Spotlight | c86cea9a | rebased `spotlight-profile-rebased` (df0f9d213) in Tier 1 | 18:27 run errored (infra) | Takeover running (Claude) |
| Watch | 7004c470 | main, one follow-up on dev | waits for promotion | promote |
| Speech | 38b79067 | main plus 7 build fixes on dev; `speech-apple` has 1 superseded commit | waits for promotion | promote; drop the superseded commit |
| Posts controls | de589bc6 | no unshipped commits found | none known | confirm with its chat |
| Posts UI checks | 14f1dea8 | candidate 87f199338 | Tier 1 errored 18:15 (infra) after failures | Resubmit on the new gates |
| Filter tip | 1d170775 | main | none | none |
| Orphaned commit 99b750865 | c7ed623c | same change already on dev | none | none |
| Post composer: simpler audio clip | queue 6a7369e6b1 | rebased dcbd79f72 (11 commits) in Tier 1 | Apple workflows were disabled when it finished | Takeover running (Claude) |
| Responsive layout | 43959dfd | main; one follow-up on dev | waits for promotion | promote |
| Hetzner production move | 420bd2e5 | `work/hetzner-production` (6 commits) | Codex out; production steps need Marco's consent | Takeover running (Claude) |

Tier 2 blockers on dev 75933f6a8 (21 Dec 18:00), compared with the main run on 4879de0e9:
- also fail on main, now in `scripts/ci/web-baseline.json`: chat-scroll [phone], real calls
  (met in person), real connected (two browser users).
- new on dev: chat-scroll [laptop], telegram-import [laptop], real met-connection, and the
  chat-files voice message flake. Reruns on dev and main decide whether they are flakes or regressions.

A daily check (`scripts/ci/release-watch.mjs`) flags finished work that has waited more than 12 h.
