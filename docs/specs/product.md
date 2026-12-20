# Product specification

**Status:** Initial draft; feature details remain proposals pending clarification.

This document synthesizes the product ideas in the [original and 2026-10-11 updated SocialHub notes](./source-notes.md). Except where a direction is explicitly marked confirmed, it records proposals for discussion rather than approved behavior or an implementation contract.

## Vision and principles

SocialHub is proposed as a human-centered social network for maintaining real relationships rather than accumulating followers. Its stated promises are memorable connections, privacy and encryption by design, human participation, no paid advertising, and resistance to AI crawling. The commercial premise is that members fund the service, so advertisers do not influence feed placement.

## Confirmed v1 and first core milestone

Question 2 confirmed option A as an initial core milestone: a backend and CLI supporting accounts, connections, encrypted private profiles, encrypted one-to-one and group chats, encrypted text posts, and a chronological feed of connected users' posts. Question 4 confirms that the implementation target is the full v1 below, exercised through the CLI first. The initial milestone is an increment toward that target.

The user's explicit condition is to clarify the architecture before implementation: the Posts workspace, who can see/decrypt each post, the “we have met” flow, security tradeoffs, and feed generation. Community implementation and detailed governance are outside v1. Scope agreement now includes the question 8 private-post audience direction below, but does not approve a final schema or chat-encryption library.

The initial core milestone can precede public publishing, real profile-image verification and Events, but those capabilities are part of the confirmed v1 implementation target. The minimum profile representation in that initial increment remains open. Subscription gates are clarified below during question 6; billing mechanics, general media limits and nearby discovery still need detailed scope decisions. Section-level v1 approval does not automatically include every idea from the original notes.

### Confirmed v1 scope — question 4

V1 focuses on account setup including profile image checks through Sightengine and an LLM, People, public/private Posts, encrypted one-to-one/group Chats, and basic Events. Communities are excluded from v1 and may be considered later. Group chats remain included.

Confirmed delivery direction: implement/test v1 through the CLI first, then build web and native Apple clients once the UI is more concrete. The stages below describe increments in the same implementation effort:

| Stage | Confirmed boundary |
| --- | --- |
| First technical prototype | Keep the question 2 backend/CLI scope: accounts, connections, encrypted private profiles, one-to-one/group chats, encrypted text posts, chronological feed |
| Full v1 through the CLI | Validated account setup, People, public/private Posts, one-to-one/group Chats, and basic Events; communities excluded |
| Later clients | Web and native Apple clients for the same v1 capabilities, once the UI is more concrete |

Example v1 journey: a user signs up and completes photo validation, confirms meeting another user, publishes an encrypted post to met connections, chats with a group, and creates or joins an event.

Before that application milestone, the first post-interview technical validation compares OpenMLS and `mls-rs` through the same small cross-client prototype. This comparison is approved; neither implementation is the final winner yet.

Candidate limits to keep that v1 bounded: start People with profiles, connections, requests and blocking; start Events with create/view/join/leave behavior. Nearby discovery, advanced filters, and automated external-event imports are not automatically included by these section names. Their scope remains open. Client order is confirmed; release dates and Apple-device rollout remain open.

Community creation, membership, dedicated feeds, admin roles and governance are outside v1. Ordinary text containing `@hiking` does not itself create such entities or grant access. Any later community feature can use the access boundary below without being designed in full before v1.

### Clarified post audience boundary — question 3

The selected audience governs access; mentioning a community does not broaden it.

| Example | Clarified access expectation |
| --- | --- |
| Public post mentioning `@hiking` | Remains public, including to hiking members; the mention does not make it exclusive to them |
| “People I have met” post mentioning `@hiking` | Remains E2EE, with no access for someone solely because they belong to hiking |

Question 8 resolves the access boundary for a future community feature: a mention may filter only inside the chosen audience and never widen it or create additional cryptographic grants. For example, a met-audience `@hiking` post can be routed to met connections who satisfy that future community filter, never to an unconnected hiking member. Public posts remain server-readable rather than client-E2EE; their community routing remains future work. Community creation, membership and governance remain beyond v1.

### Posts workspace: design questions to resolve before implementation

- Define creation and viewing workflows independently of the unfinished visual wireframes. “Posts workspace” currently names a product area, not an agreed database entity or a copy of OpenMates' workspace/project model.
- Define the Posts UX for the confirmed public, met and close-friend audience choices and the prospective historical-sharing setting.
- Preserve the clarified boundary for any future community feature: filtering occurs only within the chosen audience and cannot grant access outside it. Membership, discovery and admission mechanics remain future work rather than prerequisites for v1.
- Define whether “we have met” differs from following, chatting, a QR invitation, and an accepted ordinary connection request, including what access each state grants.
- Define the explicit UX for overriding default earlier met-post sharing, separately sharing older close-friend posts, and handling future access after removal; setting changes do not retroactively undo issued grants.
- Define how the chosen access rules produce a chronological feed within the city/distance groups and final Following group, including overlapping audiences, pagination, and finding previously seen posts.
- Decide which feed operations happen on the client and which metadata the server may use to deliver candidate posts, while preserving the required private-content boundary.

These are topics for the remaining interview, not a bundle of questions already answered or a commitment to add every feature to the first prototype.

## Product surfaces

### Identity and profiles

See [Account-free contacts and chat](account-free.md) for the confirmed identity, discovery and connection rules.

- A public profile would support a username, a nonsexual public image, public posts, and controls over how much is visible. Creative, nonhuman, artistic, and photographic public images would be permitted subject to the proposed promotion rules.
- A friends-only/private profile would contain a real face photo and may use a different primary image. People the member has met could access the face photo, first or chosen name, short description, optional contact details, and an encrypted note and photo about how they met.
- Each meeting note and its optional photo would be shared only between the two people concerned, rather than exposed to all connections, and would never be scanned. The default contact display would show a face photo with the optional primary image smaller; a user could instead prefer primary pictures.
- Profile sections could include social posts, life changes, reels, events, projects, phone number, SocialHub chat, other social links, and progressively more precise location/contact details for closer audiences.
- Proposed trust levels could reflect payment, confirmations from trusted real-world connections, multiple consistent face photos, and face/video verification. The levels and the meaning of “verified” are not defined.

### Connections and people discovery

**23 November 2026:** Account-free devices and free accounts connect using a rotating in-person QR or NFC payload (since 20 Dec 2026 made on the device, offline: [offline QR](offline-qr.md)). Username discovery, public profile links, remote public-profile requests, and permanent connection codes are reserved for validated subscriber accounts. A scan or remote connection request still requires recipient consent. Accepted chats and owner-only contacts remain available if a subscription lapses. The [account-free decision](account-free.md) supersedes the earlier invitation rules.

- Members could accept requests from everyone, restrict them by approximate distance, or require a connection link/QR code.
- A pending request would expose only a minimal private profile: face image, first or chosen name, and short description.
- QR scanning creates a pending connection request. Accepting the request establishes the connection.
- Nearby discovery would randomize location before it reaches the server, distinguish local people from visitors, highlight people at the same event, and optionally show distance to previous connections.
- Discovery filters could include gender, age range, apparent age range, orientation, interests, exclusions, and natural-language criteria. Their privacy, discrimination, and abuse constraints remain unspecified.
- Contact capture could scan a SocialHub QR code or recognize a Signal, Instagram, or Telegram code to prepare an invitation.

**2026-10-11 proposals:** A member could save a contact offline, including a SocialHub username, and resolve it when next online. A match would remain an owner-only contact link until a separate mutual connection request succeeds. A newly added contact with no conversation could be highlighted at the top of People. A “Let's meet up today” action could publish a selected activity (for example a walk, coffee, a saved event, or custom text) to a chosen public/met/close-friend audience; nearby notifications and event/space co-presence would require explicit bilateral presence consent. Grid and swipe discovery are UI alternatives: swipe right initiates a chat request, while swipe left records a reversible “not interested” preference; cards show only already-public profile, project, post and event details. Location precision, preference retention, age filtering and abuse protections remain open.

### Confirmed private contact book — question 6 discussion

SocialHub is also an E2EE personal contact book. Users can import existing contacts and create a new entry by scanning another person's external contact QR, including Signal. Only the owner and their authorized devices may read the record. A contact need not have a SocialHub account.

Confirmed during question 7: contact records, their private photos and the key material needed to restore them have no automatic age/inactivity expiry. They are independent of chat cleanup and remain recoverable after weeks or longer away, using an available supported unlock method. User-directed deletion/account deletion is distinct from inactivity; persistent ciphertext cannot be decrypted if every applicable unlock secret is genuinely lost.

The contact record is distinct from a SocialHub relationship and from any mutually shared meeting reminder. Imported names, phone numbers, links, notes and photos remain owner-only. Do not publish them into the owner's private/public profile, send invitations, notify the contact, or mark “we have met” merely because an import/scan occurred.

Example: scan Sam's Signal contact QR at an event, review the captured identifier and save Sam in the contact book. Sam need not join SocialHub or receive a notification. If Sam later joins, linking the private entry to a SocialHub identity is separate from sending a mutual connection request; the owner's notes remain private.

Signal can share a username through a QR/link without exposing a phone number. Preserve the contact URI/identifier the code actually supplies and store a phone number only if present or separately supplied. Do not invent or try to unmask a hidden phone number. [Signal phone-number privacy and usernames](https://support.signal.org/hc/en-us/articles/6712070553754-Phone-Number-Privacy-and-Usernames).

Candidate import scope: CLI imports a local contact file and accepts a supported contact URI/decoded QR payload; native/web clients later use platform contact access and cameras with user permission. File formats, deduplication/merge behavior and platform capabilities still need specification. Import parsing, normalization and contact search happen on the client; the service stores encrypted records. Pricing for the contact book has not been separately set; do not add a new subscription gate by assumption.

### Posts, feeds, and communities

- Post types would include text, image/video, reels, project updates, life changes, and event-related posts.
- Confirmed: posts support comments, and every reply independently selects its own author's public, people-met or close-friend audience. Public is the explicit default. Public replies beneath private ancestors and private replies beneath public roots are both allowed.
- Roots and replies share one post model; each reply references its immediate parent and original discussion root. People authorized to read the parent can see a placeholder for an unreadable reply containing only the reply author's public username and timestamp. Reply text/media and private profile data remain subject to the reply's own audience. Standalone discovery of a public reply whose parent is private remains open.
- The default feed would be chronological. The notes propose optional optimization “once per day”; whether that describes recomputation or a user action remains open. Viewed posts would remain findable.
- The feed would contain posts from friends and followed public profiles, with no company accounts. A proposed waterfall would exhaust close-friend posts, then people-met posts, then progressively broader followed/interested audiences.
- Public posts would be cleartext or server-encrypted. Search-engine visibility would default off and be opt-in.
- Private social posts would be end-to-end encrypted and become decryptable after connection acceptance and key exchange.
- Images, videos, and linked-video thumbnails could be scanned and clearly labeled when AI-generated. Members could hide AI media entirely.
- Original community proposals include `@(community)` mentions and similar-name search before creation. Question 3 clarifies that mentions never widen the selected post audience; question 4 excludes communities from v1. Discovery, governance, and exact mention behavior remain future work.

**2026-10-11 feed proposals:** Within each audience circle, group posts by city, country, continent and global location, then broaden to public SocialHub posts and possibly Fediverse posts. “Location” could mean where a member posted or a voluntarily selected home area; never derive precise private location from this display choice. Offer nearby trending-topic filters, topic preferences (not viewpoint ranking), and a Hide action that pauses related tags for today, a week, a month by default, or indefinitely. Automatically translate public posts into English and allow quota-limited on-demand translations. After 20 posts, offer an intentional choice of topic/trending posts or People/Events; after 60, offer an optional five-minute pause. These are proposed UX rules; they do not change the confirmed chronological default or authorize scanning/indexing private plaintext. Tag extraction, translation provider, language storage, location metadata, cost and accessibility need design.

Federation is a separate later proposal. An outer Fediverse public circle and replies to remote posts would need explicit remote identity, moderation, blocking, media, deletion and delivery rules. ActivityPub public federation must never include SocialHub private posts or their private thread notices. Communities remain excluded from v1, even though both ideas appear in the revised mindmap.

### Events

People could create or link events. Generic event pages would remain links; Eventbrite, Luma, and Meetup links could be imported into a richer presentation. The notes do not define permissions, attendance privacy, synchronization, or provider behavior.

The revised notes propose finding external events through an OpenMates API and importing them after user review. Arrival notifications for two members attending the same event require both members to opt in to presence sharing. External event search, auto-import and arrival tracking are not part of the current basic-Events v1 definition.

### Chat

- One-to-one and group chats would be end-to-end encrypted, including stored message and file blobs.
- A recipient could optionally require an unknown message sender to reveal their private profile. The sender would be told before sending; following a public account alone would not reveal it.
- Members could disable message requests or reject requests outside a selected age range.
- Group admins could delete messages and remove members. Reporting and moderation proposals are specified in [Trust and moderation](./trust-moderation.md).
- Revised proposals put unknown-sender requests in a separate inbox with immediate/daily/weekly notifications, show an age-gate restriction before composing, offer owner-only E2EE notes and a remind-later action per person/chat, and invite request senders to complete an optional live video challenge. Request policy and any video retention need explicit design.
- Read indicators would be offered after the first message and require both participants to opt in; either turning them off disables them for both. Group receipt semantics are open. Stickers (including custom uploads and possible Telegram import), contextual text formatting, and Enter/Shift+Enter behavior remain client-feature proposals. Sticker formats and safety/size rules are undecided.

## Proposed audiences

| Audience | Proposed meaning | Visibility notes |
|---|---|---|
| Public | Anyone permitted to view the public service, including followers | Search indexing is separately opt-in and off by default. |
| People I met | A mutual real-world connection confirmed by QR scan or accepted request | Members would see that they have met, plus any encrypted meeting reminder shared between them. |
| Close friends | A private, asymmetric subset of people met | The app would not display the designation to the selected person; possible inference from received content remains a security-design question. |
| Followed/interested people | Public accounts a member follows without claiming an in-person relationship | This is the broadest proposed feed circle; its exact name and permissions are unsettled. |
| Community/topic | Original proposal for addressing a named community; excluded from v1 | Question 3 establishes that a mention cannot override the selected public/private audience. Additional narrowing, membership and moderation rules remain future work. |

“Friend,” “connection,” and “person I met” are used inconsistently in the source notes. The product needs one relationship model before permissions or encryption can be finalized.

## Signup and entitlements

**23 November 2026:** Encrypted chat and the contact book work without an account for in-person connections. Cross-device restoration and contact sync require an account. Free signup verifies an email and can upgrade the device in place. A subscription and validated profile are required for discovery and remote requests. Publishing and joining events retain their separate paid gates. See [Account-free contacts and chat](account-free.md).

**30 November 2026 (owner):** Guests enter only their **private name** (how they introduce themselves, e.g. "Marco") and the required Terms of Use and Privacy Policy consent, when they first share, connect or open their profile. Guests have no public username and no profile picture (the default avatar is shown). The name is exchanged end-to-end encrypted (private profile and peer cards, [private profile](private-profile.md#guests-private-name-only)), and connected people see it. **Signup** then adds the account parts, in the order of `frontend/src/lib/signup-steps.ts` (Apple `SignupSteps.swift`): email with its code, the **public username** (uniqueness check and suggestions) and password; then the private name (kept from the guest phase, editable) with the private photo (face and AI checks); the public photo; interests. Later, after the first 100 free-month accounts and once payments exist, the €2 subscription becomes a signup step inserted into that list (nothing built yet). Guests from before this change that only have a local username keep it as their private name until they edit it.

The latest confirmed login direction is email/password support with passkeys recommended, including PRF support. Advise password-only users to add OTP-based 2FA. The exact OTP method remains open. Initial notes also propose email ownership verification, a private/chosen name, Apple sign-in and multiple accounts; those details remain to be finalized. Do not replace supported password login with device approval alone.

Original minimal-signup proposal: public-profile/event browsing and saved posts, with several actions gated by profile completion. Under the latest requirement, basic chat must work without paying for profile completion. Paid publishing/profile completion/event joining remain separate capabilities; likes/comments and exact request controls are still open.

## Relationship support and reminders

Proposals include privately suggesting close-friend additions after sustained chat activity, reminding both users to reconnect after several weeks without chatting, and including a deterministic summary of recent missed posts. Supportive notifications would normalize delayed replies, permit morning/evening snoozing, and let users set their own follow-up reminders if someone has not responded. Processing location and disclosure of encrypted chat/post information remain open.

## Proposed pricing and quotas

These figures reproduce the original notes and are not validated cost/retention commitments. The newer confirmed free-chat direction above takes precedence for feature access; reconcile old plan-dependent chat limits and event-creation restrictions before implementing entitlements. Blank or unspecified entitlements must not be inferred.

| Plan or add-on | Price | Chat messages | File uploads | Server file retention | Posts | Events |
|---|---:|---:|---:|---:|---|---|
| Free | €0 | 50/day | 1 GB/day (30 GB/month) | 7 days | Not allowed; Basic required | Cannot create or join; Basic required |
| Basic | €2/month | 500/day | 4 GB/day (120 GB/month) | 30 days | Limit not specified | Limit not specified |
| Creator | €5/month | 1,500/day | 10 GB/day (300 GB/month) | 30 days | Limit not specified | Limit not specified |
| Extra Media pack | €5/pack | Not specified | Additional amount not specified | Not specified | Not specified | Not specified |

The notes separately suggest €5/month for automatic mirroring of posts from other accounts. It is unclear whether this is the Creator plan, an add-on, or an abandoned alternative.

## Cross-device chat history and verification UX

Confirmed requirements from the question 6 discussion:

- Signing in on another supported device must restore chats, including when the first client was the CLI. Account authentication, authorization of that device and unlocking history must be designed together.
- Encryption-key failures must not become routine user-visible missing-history screens. Define reliability and recovery checks as release criteria rather than assuming protocol selection solves them.
- Keep media storage and transfer bounded for free chat. Question 7 confirms 30 days of messages and 7 days of attachments for automatic server recovery. Older history requires a surviving device or an optional user-held export; posts and the contact book have separate persistent storage.

Confirmed question 6 UX: verify encryption connections through trusted in-person QR exchange and offer an optional “Verify connection” action for online-only contacts. Keep encryption verification distinct from face/profile validation, account trust levels and the users' “we have met” assertion. The user will refine the URL-flow UI later; ordinary remote sharing may proceed after mutual consent with its unverified state represented honestly.

Candidate user flows for architecture review:

| Situation | Recommended behavior to validate |
| --- | --- |
| First account/device | Create protected client keys and credential-specific wrappers for rolling recent-history recovery; offer an additional recovery method without making it necessary when supported login credentials survive |
| Add CLI | CLI creates device keys and displays QR/link; an unlocked web client approves that device and encrypts provisioning material to it; chats restore automatically |
| Add browser/Apple device | Authenticate, locally unlock with a supported credential or approved-device grant, restore recent history, then request older content from a surviving authorized device |
| Return after a long offline period | Resume live state when valid; otherwise enroll fresh live state and restore retained history, with explicit synchronization progress |
| Lose every device | Retained password or usable enrolled passkey/PRF credential restores recent history without needing an old device or a separate backup secret; enroll fresh live device state. Older expired history cannot be recovered without a surviving copy |
| Remove a stolen device | Stop future live/history grants and rotate affected archive keys; downloaded historical content cannot be recalled |
| Verify a met contact | Trusted direct QR checks the displayed identity; mutual verification also needs the reciprocal identity check |
| Verify an online contact | “Verify connection” guides comparison through an existing independent channel; ordinary chat need not be blocked under the recommended optional policy |

These are architecture/UX recommendations, not approved cryptographic wire formats or a promise to recover genuinely lost secrets. Attachment-expiry UX should say the file expired, rather than presenting a key-decryption failure.

Question 7 confirmed A: keep 30 days of messages and 7 days of chat attachments for free server recovery. Example: a three-week-old text returns after credential-only login, but its three-week-old photo needs an older device that retained the file. Posts, profiles and owner-only contacts remain persistent under their own deletion policies. Losing all devices also loses a device-bound passkey unless it can be restored elsewhere; a remembered existing password or an available enrolled PRF credential is different from an email-only password reset.

The separate proposal to delete attachments as soon as recipients receive them is not adopted: it would undermine A when a device is lost or added inside seven days. An optional mode could make that availability tradeoff explicit later. Re-upload after expiry is a possible best-effort transfer for already entitled users, not a guarantee or an automatic grant to new group members.

## Private-post access and media — questions 7–10

Posts remain stored on the service and viewable by already authorized recipients without an online author. Keep post records in PostgreSQL and large media in object storage for now. Public posts are server-readable and are not client-E2EE.

Confirmed: the account master is generated once at signup and stays private; accepted met connections exchange separate author-specific met-audience keys, and close friends use a distinct audience key. No grant entry may be created for every connection on every post. Question 9 confirms one random private-post key wrapped once under the selected author-audience version, stored in the post record. Direct encryption is not selected. Question 10 confirms that every reply chooses the reply author's public, people-met or close-friend audience independently of the parent, with public as the default. Contact imports and public follows never grant private-post access.

Newly accepted met connections receive access to earlier met-audience posts by default. Authors may configure new connections to receive only prospective posts. Recommend that setting changes affect subsequent admissions; they cannot erase previously obtained keys or plaintext. Historical access on close-friend promotion remains undecided; chat and event history are also separate. Removal must rotate affected audience versions for future posts, while the exact server-download policy for earlier ciphertext still needs definition.

Audience authorization is author-specific rather than an intersection with the parent. Example: Alice publishes a people-met root and Bob, who has met Alice, publishes a people-met reply. James has met Alice but not Bob, so he reads Alice's root, sees a placeholder with Bob's public username and the reply timestamp, and cannot decrypt Bob's reply body. If Bob instead leaves the reply public, James can read it and see only Bob's public profile. A reply never creates a connection or discloses private profile/contact data, close-friend labels, reader rosters or keys.

Each private reply receives a fresh random key wrapped once under the reply author's selected audience version. This deliberately does not cryptographically intersect the reply audience with parent or ancestor audiences: a Bob-only eligible reader could decrypt Bob's private reply if that reader obtained its ciphertext while still being unable to decrypt Alice's root. The service must therefore authorize retrieval and context separately, but the specification does not claim those checks provide ancestor-bound cryptographic confidentiality. No strict-intersection or per-post-per-recipient grant mechanism is required.

Public replies beneath private parents are supported and remain server-readable. Because their plaintext can reveal parent context, the composer should conspicuously disclose the public audience before publishing beneath a private parent and must not automatically quote or preview private parent content into the public reply. Public remains the reply default as explicitly requested. Whether such a reply is independently discoverable outside the private thread remains open; this does not authorize exposing the private root, its text/media, or its audience to outsiders.

People authorized to read a parent are intentionally shown activity placeholders for its replies even when they cannot read the reply body. A placeholder contains only the reply author's public username and timestamp; it contains no body preview, attachment, private profile field, audience label, recipient list or key. People who cannot read the parent receive no such notice through the thread. Body/media rendering still requires the reply author's selected audience, and notification payloads must follow the same split. Deduplication, reply ordering, deleted-parent behavior and counts remain open.

Feed loading should batch retrieval of distinct missing post-key grants and cache authorized results across pages. A key absent from a device cache means synchronization may be pending; it does not prove that the viewer is unauthorized. APIs and clients must distinguish pending grant recovery from forbidden access. Each requester must be able to recover their durable authorized grants without having seen the relevant feed page, while persistence never makes grants available to unrelated accounts.

The original question 9 server-metadata question remains unresolved. Standalone discovery and direct access for public replies beneath private parents, per-user blocks inside shared threads, reply permission limits, profile requirements, paid/free commenting, edits and moderation powers are also open; a unified Post schema does not decide them.

Confirmed storage direction: use each post or reply author's versioned met/close-friend audience grants established on membership changes, and store one wrapped content key within each private item. Direct audience encryption is retained only as an unselected comparison. Both avoid per-post recipient fan-out. Parent entitlement is a thread-delivery and placeholder boundary, not an additional cryptographic audience for the reply.

Existing granted posts remain readable after authors log out, and a newly signed-in device restores the account receiving keys from the credential-unlocked vault. A new connection's eligible old author-audience versions can backfill in resumable batches; old replies follow their own authors' history settings and key availability. New scope versions after membership changes must exclude removed readers from that author's future content without claiming to erase old copies.

This recommendation permits backend-visible access-routing metadata and the confirmed public-username/timestamp reply notices, subject to the still-open question 9 decision. It does not give the backend decryption keys or display complete foreign audience lists/close-friend labels. The diagrams, analytical grant-growth estimate and implementation gates are in architecture and delivery/testing; no benchmark has run.

For implementation sequencing, recommend deciding processing/privacy boundaries now, then testing the account and direct/group-chat core in CLI plus a minimal functional web client. Real profile-image checks are required before validated profile completion is finished. Detailed post-media processing/moderation follows the chat core and must be ready before the affected publishing/enforcement release. Full graphical UI remains dependent on later design; this does not remove any approved v1 CLI capabilities.

Confirmed scanning direction: public-post media undergoes Sightengine safety/moderation and AI detection before publication; private-post images/videos also undergo AI detection and labeling. This intentionally discloses those media to the analysis processor, even though later storage and delivery are encrypted. Private text/captions stay outside routine media analysis, although text visibly embedded in an image is part of the disclosed image. Detection is probabilistic: labels must reflect results/uncertainty rather than guarantee that every generated image is identified.

Chats receive no automatic content scans. A user may explicitly select an image/video and request AI detection, with a clear disclosure of the selected media and account usage controls. Results belong to the requesting user's context unless they choose to share them. The original message/file quotas do not specify a numeric AI-scan allowance; do not invent one or treat an AI suspicion as automatic proof of misconduct.

The user proposes optional recovery requiring an independent secret alongside default password/passkey-based recovery. Recommendation: keep credential recovery as the default, and distinguish an additional recovery method from an advanced mode that removes credential-based unlocking for the protected archive. The independent secret stays off the server; its encrypted key package can be stored there. Exact scope across chats, contacts and post keys, migration and usability remain open.

## Platforms and delivery direction

Target clients are iOS, iPadOS, macOS, watchOS, web, and CLI/TUI. A responsive React UI demo now implements seven wireframe-derived sections with browser-local fixtures; it is not yet connected to the functional backend. Native Apple product apps remain unimplemented.

The macOS menu bar would support quick posting and event creation; watchOS would support adding people, sharing contact details, chats, and joined events. The proposed REST API would manage events/projects and send or schedule posts with an API-origin label. See [API and clients](api-clients.md).

The 2026-10-24 stack decision selects Rust for backend/workers/CLI and the shared client core, React/TypeScript/Vite for a static browser-rendered web interface, and SwiftUI for iOS/iPadOS/macOS/watchOS. No SSR, production Node application server or Python in the target application/tooling. Rust now implements the existing backend/worker/CLI and shared native client workflows; [migration evidence](../reports/rust-migration.md) records the parity scope. PostgreSQL, S3-compatible storage and rebuildable Dragonfly roles remain. Watch independent-versus-companion operation and supported hardware are open. See the [architecture](architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24) and [recommended sequencing](../reports/rust-stack-evaluation.md#recommended-sequencing-not-additional-work-already-performed). CLI coverage remains an acceptance requirement; frontend refinement can continue with fixtures.

## Pending scope and tensions

- Define acceptance criteria for the agreed backend/CLI prototype and distinguish them from public-launch requirements.
- Reconcile “free to explore and see all features” with free-plan prohibitions and the €2 participation gate.
- Define the QR entitlement exception and invite-funded first month, including renewals and refunds.
- Decide whether “humans only, no AI” prohibits AI-generated media or permits it when labeled; the current notes propose both a human-only promise and labeled AI media.
- Define the relationship graph, mutuality, revocation, and key changes after disconnecting; reply audiences are independently selected rather than inherited.
- Decide whether feeds contain only friends, public follows, communities, or all three, and specify the optional optimization behavior.
- Distinguish communities from group chats and define creation, discovery, membership, ownership, and moderation.
- Establish meaningful post/event/media quotas for paid plans and the Extra Media pack.
- Resolve the tension between approximate nearby discovery and sensitive filters, including what location data exists and who can query it.
- Define import/mirroring rights and behavior for linked events, external social posts, thumbnails, and third-party QR codes.
- Clarify public-profile promotion rules: company accounts and product/logo profiles are excluded, while influencers and project posts that resemble promotion are explicitly allowed.

## People and Posts city order (2026-10-20)

The current UI simplifies the earlier relationship-circle waterfall into city/distance sections: the user's city first, then nearby cities from closest to furthest. Within a city, People are shuffled stably for the browser visit; Posts retain their saved order and audience filters. Close friends and other met people share the same city section. Each person appears once.

Followed-only profiles and their public posts appear last in a single Following section. Their hometowns remain origin information and do not imply shared current location. Met profiles with an unknown current city remain in Location not shared before Following. Presence-based groups require explicitly shared current-city data; private posts require a connection in both feed and profile views.

The browser-local demo offers additional fictional populations of 24,72,180 or480 people, and two profile-card presentations: background with a small portrait, or full portrait that shrinks to the bottom-left on hover/focus to reveal the color background. Saved contacts, edits and posts survive population changes. Post media opens and plays only after explicit actions.

Production presence consent, encrypted delivery and shared Rust client integration remain separate work. See [the current UI record](../ui/city-population-and-motion-2026-10-20.md) and [animation evaluation](../reports/ui-animation-evaluation.md).

## People and Posts in widening circles (owner decision, 2026-11-27)

Supersedes the city order above for People and Posts ("Nearby first"; Events and Spaces keep it).
One shared module, `frontend/src/lib/circle-order.ts` (Apple: `CircleOrder.swift`), orders both:

1. **Close friends nearby**: in the current city or within 50 km of it, nearest first.
2. **People you've met nearby**.
3. **Close friends in other cities**, closest city first; "Around the world" (location unknown) last.
4. **People you've met in other cities**, the same way.
5. **Everyone the user hasn't met**: followed and discovered people and the demo filler
   ("Other people nearby" / "Other people"), always after every real connection. People you
   haven't met are placed by their public home city, never by a current presence.

Posts keep one section per city in each circle. From 11 December, the default People grid shows
one **Close friends & people you met** section. Close friends come first, with no individual
close-friend marker on the grid. Within each relationship, the existing nearby and interest order
still applies. Saved contacts with a meeting appear once in the section. The remaining People
groups retain their city headings. Sorting runs on the device over local data.

**Demo filler** (the generated sample population and, in the live build, the fixture people,
posts, events and spaces) is marked in `frontend/src/lib/demo-filler.ts` (Apple:
`DemoFiller.swift`). Guests and signed-in accounts both see it so the app never looks empty: every
list shows the real data first and the filler after it, in its own trailing groups, each card
labelled "Dummy". It is never a connection, never a mutual connection and never outranks one. It
never reaches the server and never enters real counts: likes on a dummy post stay on the device;
comments, share links, RSVPs, saves, reports, connect, follow and messages are off, with a small
hint where the control would be. `DEMO_FILLER = false` removes all of it in one place.

**Follow** shows only for people the user hasn't met. Met people and close friends get Message and
the connection menu; their posts are already visible.

**You've both met** (the profile's "We both have met" tab) lists only people both the viewer and
the profile owner are actually connected with. Met and close friends count the same, so it never
hints at close-friend status. The tab is hidden when there are none. Real accounts compute it
from salted connection hints inside end-to-end encrypted peer cards
([rate limits and peer cards](rate-limits.md)). The fixtures use the pairs in `fixtureConnections`.

**Private messengers per contact.** In About me the user can add, edit and remove a contact's
Signal, WhatsApp, Telegram, Instagram, phone, email and one other link, even if the contact never
shared them. These are "only visible to you" and kept apart from what the person shared. They
are stored in the user's own contact record: end-to-end encrypted and synced only between the
user's devices for accounts, local for guests and the fixtures demo
([contact sync](contact-sync.md)). For a SocialHub person the record is linked to their profile by an
account of kind `socialhub-profile` and is not shown as a separate contact. The entries are
never part of the public profile, peer cards, requests or any exchange. Message and Invite use
them in the messenger priority (Signal → WhatsApp → Telegram → Instagram → other link → SMS).
Signal and Telegram imports fill the same fields and merge by phone and account without
duplicates. For SocialHub people the Message button stays the in-app chat; their private
entries are deep links in the card.

**Bars come back** once the list or detail pane is back at its top (user-testing fixes,
11 Dec 2026); pausing or scrolling up part of the way keeps them hidden, and hovering the screen
edges no longer reveals them. Keyboard users bring them back with Tab, and the collapsed view
controls' Show controls button restores them. Under reduced motion they fade instead of sliding.

Open points (owner): the server's connection rows still hold a plain `close` flag, used to grant
close-friend post keys (`crates/socialhub-server/src/social.rs`, security-privacy.md question 9).
Removing it needs client-held close-friend key distribution.
