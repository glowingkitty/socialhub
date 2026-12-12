# Community membership: web and Apple integration

For the UI work on web and Apple. The server and core side is on local branch `work/community-security` (worktree `.local/wt-community-security`). Design: [spec](../specs/community-spaces-and-membership.md#implementation-12-dec-2026). Keep it off `main` until both platforms use it.

## Status (12 Dec 2026)

- Server, core and bridge: done on `work/community-security`. Not on `main`.
- Security review: nine findings fixed (forged handover senders, a lost in-flight commit, a forked group from a welcome, forced membership by ban plus unban, a channel-creation race, oversized handovers, the epoch start time, a deletion deadlock, kept answers).
- E2B on the server and core commit 63ccdc73: `rust-lint` passed. Full `rust-test` failed 3 tests:
  - `message_requests` directory test: already failing on `main`.
  - `profile_links` rate-limit test: failed once, then passed on rerun.
  - The community removal test: fixed afterwards in the test only.
- E2B on c2f4d0f4 (test-only changes since 63ccdc73): `community_membership`, `group_chats` and `privacy` passed.
- E2B `web-core` on c2f4d0f4: 108 passed, 5 failed.
  - `message-requests` and `people-filters` are already failing on `main`.
  - The community-channels spec (phone and chromium) needed a real community. Fixed with the new CLI `community-create` (9db7ef42).
  - The met-connection spec failed once and passed on rerun.
- E2B `web-core` on 9db7ef42 (community-channels, group-chats, met-connection): passed.
- Web and Apple: no screens yet. The existing live code reads only `community_id`/`community_title` from chats, which is unchanged.
- Merge to `main` together with the web and Apple screens, as one change.

## Bridge ops (web worker and Apple `CoreBridge`, same names)

| Op | Arguments | Result |
|---|---|---|
| `community_create` | `title`, `space_id?` | `{id}` |
| `community_channel_create` | `community_id`, `name`, `members?` | `{id}` (owner only; members must already be in the community) |
| `community_get` | `id` | `{id, title, members, capacity, full, join_mode, questions, history_policy, membership?: {state, role, hidden}, request?: {id, state}, admin}` |
| `community_join` | `id`, `answers?` | `{state: "member"}` or `{state: "pending", request_id}` |
| `community_leave` | `id` | `{left: true}` |
| `community_set_hidden` | `id`, `hidden` | `{hidden}` |
| `community_settings` | `id`, `join_mode` (`open`/`approval`), `questions` (≤ 5), `history_policy` (`full`/`from_join`/`none`) | the saved settings and `policy_version` |
| `community_members` | `id` | `{members: [{account, role, state?, hidden?, admitted_at?}]}` (the extra fields for admins) |
| `community_requests` | `id` | `{requests: [{id, account, answers, created_at}], questions, members, capacity}` (admins) |
| `community_approve` / `community_decline` | `id`, `request` | `{id, state}` |
| `community_remove` | `id`, `member`, `ban?` | `{account_id, state: "removed" \| "banned"}` |
| `community_unban` | `id`, `member` | `{account_id, state: "active"}` |
| `community_set_role` | `id`, `member`, `admin` | `{account_id, role}` (owner only) |
| `communities_mine` | — | `{communities: [{id, title, state, role, hidden, admitted_at}], requests: [...]}` |
| `person_communities` | `id` (account) | `{communities: [{id, title}]}` (only memberships the person did not hide) |
| `community_history_sync` | — | `{keys, imported, acknowledged}` |
| `community_history_serve` | — | `{served}` |

## When to call

- `group_maintain` on a community channel now also commits pending adds and the epoch cutover, and serves history handovers. Keep calling it as the chat list already does.
- Call `community_history_sync` on every maintenance pass and after opening a community. It publishes this device's one-time key, imports sealed history, and acknowledges the previous import. Acknowledge only after the journal commit: web `afterCommit`, Apple `LiveSession.call`. History arrives in the normal local history; imported messages carry `handover: true`.
- Call `community_history_serve` on native devices in the background. It is cheap when there is nothing to do.

## Errors to show

| Code | Meaning | Suggested copy key |
|---|---|---|
| `409 community_full` | at capacity (also when approving) | `community.full` ("This community is full. Ask the admins to start another community.") |
| `403 community_banned` | banned | `community.unavailable` (neutral) |
| `422 invalid_answers` | answer count or length wrong (≤ 500 characters each) | `community.answersInvalid` |
| `429 community_join_rate_limited`, `429 community_requests_busy` | too many joins or open requests | existing rate-limit copy |
| `403 admin_required`, `403 owner_required` | not allowed | existing |
| `409 community_channel_link` | invite links are off in community channels | hide the invite-link entry for community channels |
| `403 community_membership_required` | adding someone who isn't a member to a channel | hide "Add people" for community channels and use the community join flow |
| `409 pending_epoch_cutover` | handled inside the core (commit, then resend) | none |

## Screens the spec asks for

- **Join:** open join, or a request with the admin's questions. Show a pending state and the full state.
- **Admin settings:** approval on/off, questions, and the history policy with its help text. The text must explain that with Full history, anyone admitted can read earlier retained messages.
- **Admin lists:** requests with answers, plus approve and decline; members with remove, ban and unban; roles.
- **Privacy settings:** "Show my membership" per community, from `communities_mine` and `community_set_hidden`.
- **Profile:** list `person_communities`.
- The **Spaces** tab label stays as the label chat set it.
