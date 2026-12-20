# Spaces, communities, and chat history

A Space is a physical place. A community is a group of people that can meet at several Spaces. Space details have About, Events, Communities and People met here tabs. About keeps the location and hours, then the map and familiar faces, and ends with a small, quiet Request removal link. Events and Communities each open with an explainer: events can be organised at the Space (check with its organisers first, Create event here preselects the Space) and a community is a group of people around the place who chat and meet regularly (Start a community preselects the Space); the linked events and communities follow. People met here lists everyone you met at this Space, worked out on the device from your own meeting records (the same place link and name-and-spot match as Met at on a profile); only you see it and nothing about it is sent. Communities lists the groups linked to the Space. Links use Space IDs and community IDs so a change of address or title preserves saved places and membership. Existing chat-backed communities retain their IDs and channel relationships. Catalog-only places do not create groups or assign ownership.

## Creating communities and linking places

The Space Communities tab and the Chats creation menu open the same sheet. Starting from a Space selects it. Starting from Chats allows zero or more initial selections, so a group can be created before it finds a place. Submit a name, optional picture and short description, and the admission setting. Creation opens the community and provisions General using the existing MLS group setup.

Only the Space owner can approve or remove an association on the Space. Community admins can request or withdraw a link. When a Space owner creates a community from that Space, the association is immediately approved and marked official. Other associations require owner consent unless the requester is also the Space owner. A pending association is visible to the Space owner and community admins. It stays out of the public Space list and conveys no community permissions.

## Joining and membership

Joining an open community admits an account immediately. An admin can require approval and add questions. A pending request does not reserve a place, confer membership, or expose channels. Approval and open joins use the same transaction and capacity check. The default cap is 500 active accounts per community, configurable server-side. Multiple devices and channels count as one member. A repeated join returns the current membership, even at capacity. The friendly full state tells the user to ask the admins to create another community.

Membership is visible by default. A user can hide their membership in privacy settings. The public listing and profile omit hidden memberships and never expose approval answers. Channel members and community admins still need the membership records necessary for participation, access control, and moderation.

## Chats and history

Every joined community appears once in Chats, including communities without channels. Its avatar, unread total, and latest activity form one row. The community view lists channels and opens each through the existing encrypted group-chat UI. Keep channel membership and key state independent of the public association with Spaces.

Admins select Full history, History from join date, or No history. Full history is the default and makes all retained history available to an admitted member. History from join date permits backfill within that member's admission interval. No history disables join backfill. Normal delivery starts when the device is enrolled. Apply the community's policy consistently to messages, edits, attachments, and restored history. The settings help explains that anyone admitted to a Full history community can read earlier retained messages.

Use device-owned history and existing MLS epochs. An authorized online device can automatically wrap the permitted archive key material to the new member's enrolled device and provide matching encrypted records. Queue and retry from an eligible history holder when none is online. Wrapping a key alone cannot restore ciphertext that no device retained. Bound grants to a channel, membership interval, destination device and policy version. A key that spans a restricted join boundary must not be handed to the new member if it also decrypts earlier history. Use an epoch cutover or scoped encrypted history transfer for that boundary. On removal or ban, rotate keys through the existing MLS removal flow and exclude the removed account from new epoch grants. Earlier plaintext and previously granted keys cannot be recalled. See [device-owned chat history](chat-history.md).

Preserve the deployed community rate limit and reviewer quorum rules. Live silent-ban enforcement remains the separate [moderation work](community-chat-moderation.md). Verify late history handover, disallowed history at join boundaries, removal rotation, and the 500-account cap, including concurrent joins and approvals at the boundary.

## Implementation (12 Dec 2026)

Code: server `crates/socialhub-server/src/community.rs` (routes, admission, removal, handover queue) with hooks in `chat.rs` and `chat/scheduling.rs`, migration `0113_community_membership.sql`; core `crates/socialhub-client-core/src/community.rs` with hooks in `lib.rs` (sync, send, outbox) and `groups.rs` (`maintain_group`); bridge ops `community_*` in `crates/socialhub-web-core/src/lib.rs`, which the Apple core shares. Tests: `crates/socialhub-server/tests/community_membership.rs` with both MLS adapters.

### Admission and capacity

- `community_members` holds one row per account and community (`active`, `left`, `removed` or `banned`; `owner`, `admin` or `member`; `hidden`; the current admission interval). Devices and channels never count separately.
- Open joins, approvals and unbans share one function. It locks the community row, returns an active member unchanged, and otherwise counts active rows against `limits.community_members` (500). A full community answers `409 community_full`. The lock serializes concurrent joins and approvals at the boundary.
- A request (`community_join_requests`) reserves no place, grants no channel and holds the answers. Only admins read the answers. Every decision (approve, decline, withdraw) erases them, and decided requests are deleted after 7 days. They appear in the account export.
- Someone an admin removed must ask again, even in an open community. A banned account cannot join or ask until an admin unbans it. An unban admits again only someone who was a member when banned. For anyone else it just lifts the ban, so an admin can never make a person a member against their will. Joining needs an account, not a guest identity.
- A community channel admits only active members of its community, whoever commits the add, and holds up to the community capacity instead of the 20-person group limit. Invite links are refused on community channels (`409 community_channel_link`), so nothing bypasses admission, the cap or a ban. Invite-link approval in ordinary groups is now also checked when the add is committed, not only at the lease.

### Channels and MLS

- The server never adds anyone to an MLS group. An admission leaves a pending add per channel (`community_channel_adds`). Any member's device leases it for a minute, claims the new member's key packages and commits the add with a fresh archive epoch. `maintain_group` does this, so the add happens whenever any member's device is online.
- Removal, ban and leaving reuse the existing leaver path. The account becomes inactive in every channel at once, with `pending_removal` set. Each channel takes no new message and no other commit (`409 pending_group_removal`) until a remaining member's device commits the MLS removal, whose fresh epoch grants nothing to that account. No add or cutover epoch is made while the removed account still holds the tree. A sending device does that commit before encrypting. If a send races with a removal or a cutover, the device commits what is due, then re-encrypts and sends the held message. Earlier plaintext and keys already granted cannot be recalled.
- Owner deletion hands the community to its first admin, otherwise to the member admitted first.
- A device that was removed and later added again sees a newer `joined_at` for itself in `GET /chats/{id}`, drops its old MLS state and joins from the new welcome. A welcome alone never replaces live group state.
- Creating a channel locks the community row like admissions and removals do, so a concurrent join or ban is never missed.

### History handover

- **Full history** queues a grant per channel, admitted member and enrolled device. The grant is created when the MLS add lands, with the add's sequence as its upper bound.
- **History from join date** also requires an epoch cutover. After an admission, the channel takes no message (`409 pending_epoch_cutover`) until any member's device commits a fresh epoch. Every epoch the member may receive therefore began after admission, and the server permits only those epoch keys (`chat_epochs.created_at`) and records created after admission.
- **No history** queues nothing. Neither does an unban: nothing from the ban interval is handed over.
- **Destination key.** The destination device publishes a one-time X-Wing public key, signed with its account key and bound to the grant, channel, device and policy version.
- **Sealing.** A holder device in the channel leases the grant (60 s, then any other holder may take it) and verifies that signature. It then seals three things to the key: the permitted archive keys, the original sender-signed records it still keeps (community channels retain each message's signed packet beside the history), and its own signature over the payload.
- **Server checks.** The server checks that the lease is current and that both accounts are still members. Every record must be a retained application message of the channel, inside the grant's bounds, and neither cleared nor hidden. Every epoch key must be permitted. The sealed copy expires with its earliest record.
- **Destination checks.** The destination looks each sender up in the directory itself (never trusting an identity in the payload), verifies the record's signature and decrypts it with the handed key, so a holder can omit records but not forge them. A record that fails is skipped, and a handover that can't be opened never blocks the others. It keeps the records, then acknowledges on its next call, after the platform's durable commit. The server then drops the ciphertext.
- **Queueing.** With no holder online, a grant waits until one appears, for at most 30 days.
- **Cancellation.** A policy change cancels every undelivered handover. Under the new policy each one is queued again, unless the new policy is none. Removal, ban or leaving cancel that account's handovers.
- **Limits.** A device can hand over only what it retained. A handover carries at most 5,000 records and 4 MiB of records, keeping the newest that fit (the sealed upload stays under 8 MiB).

### API

| Request | Who |
|---|---|
| `POST /communities {id, title, space_id?}` | accounts |
| `GET /communities/{id}` → title, members, capacity, full, join mode, questions, history policy, your membership or request | anyone |
| `POST /communities/{id}/join {answers}` → `member` or `pending` | accounts |
| `POST /communities/{id}/leave`, `PUT /communities/{id}/membership {hidden}` | members |
| `PUT /communities/{id}/settings {join_mode, questions, history_policy}` | admins |
| `GET /communities/{id}/members` | members (visible members and themselves); admins (everyone, hidden and bans) |
| `GET /communities/{id}/join-requests`, `POST …/{rid}/approve`, `POST …/{rid}/decline` | admins |
| `POST /communities/{id}/members/{account}/remove {ban}`, `POST …/unban` | admins (only the owner removes an admin) |
| `PUT /communities/{id}/members/{account}/role {role}` | owner |
| `GET /me/communities` | you (hidden memberships and your requests included) |
| `GET /people/{account}/communities` | anyone (memberships not hidden) |
| `POST /chats/{id}/community-adds/{account}/lease {device_id}` | channel members' devices |
| `GET /communities/history`, `PUT /communities/history/{gid}/key`, `GET /communities/history/{gid}`, `POST /communities/history/{gid}/ack` | the destination device |
| `POST /communities/history/lease`, `POST /communities/history/{gid}/seal` | holder devices |

### What the server sees

Membership rows, roles, hidden flags and admission times; request answers until a decision; which channel, account and device each handover is for, its record ids, epoch ids and size. It never sees message content, the archive keys or the destination's private key.

### Open points

- Approval answers are plaintext to the server, held until the request is decided. Admins of a community share no key yet that would let a request be sealed to them.
- Live silent bans, quarantine and reviewer verdicts remain the [moderation work](community-chat-moderation.md). That work adds the delivery block and sender-only echo on top of this removal path.
- The admin, privacy and join screens are built on web and Apple in the parallel UI work.
