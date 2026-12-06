# Misuse and criminal-use threat assessment

Date: 6 December 2026. Status: research report for Marco's decision. **No code has been
changed.** Nothing below is legal advice; points marked **[lawyer]** need a lawyer.

Scope: how well SocialHub's current architecture and checks hold up against people abusing the
platform or using it for crime. Evidence was read file by file from the working tree at `c80e85b3` and every finding in section 1
and the top 10 was re-checked on `origin/main` at `b8acf8dd` (6 December 2026); line numbers follow
`b8acf8dd` for those, elsewhere they may be off by a few lines. Production was not touched.
Paths are relative to the repo root; `srv/` means `crates/socialhub-server/src/`.

**Update, 6 Dec 2026:** Marco approved improvement 1. It is implemented together with a key
commitment for encrypted posts, see [report-evidence.md](../specs/report-evidence.md); chat
franking is planned there. Improvements 2–10 wait for Marco's decision.

A short PDF summary with the top 10 is in
[misuse-threat-assessment-summary.pdf](misuse-threat-assessment-summary.pdf).

## 1. Verdict in one page

SocialHub's **design** is a strong starting point. Its **checks** have several holes that are cheap
to close and that a motivated abuser would find quickly.

What protects us by design:

- **Met-in-person graph.** Strangers can't reach people at scale. A QR connect is only a pending
  request the issuer must accept. Remote connection requests need both sides paid and validated
  (`srv/social.rs:590-595`, `:624-668`).
- **Guests are boxed in.** They can't post, create groups, send message requests, use invite
  links or upload media. They get 20 connections a day, and registration needs proof-of-work.
  Every group, guests included, is capped at 20 members (owner decision, 5 Dec 2026)
  (`srv/limits.rs:181-184`, `:259`, `:360-410`, `srv/anonymous.rs:91`, `srv/media.rs:189`).
- **Public content is checked before anyone sees it.** The order is known-CSAM hashes, then the
  Jev guideline model, then Sightengine. Jev and CSAM **fail closed**: content waits and is not
  published unchecked (`srv/moderation_flow.rs:397`, `:425`, `:573-636`).
- **Strikes, appeals and statements of reasons exist** (`srv/strikes.rs:84ff`, `:277`,
  `:574-582`; `srv/reports.rs:569-612`).
- **Data minimisation is real.** There is no request or IP log; IPs exist only as keyed hashes in
  rate-limit counters. Messages expire after 30 days (or the chat's shorter
  disappearing timer) and chat media after 7 (`srv/limits.rs:756-758`, `srv/chat.rs:789-812`, `:1113`, `srv/media.rs:37`,
  `docs/legal/csam-and-logging.md` §2).

What is not ready:

1. **The report flow can frame an innocent author.** A post report may carry up to four images
   from the reporter. They are added to the post's real media before the CSAM and Jev checks
   (`srv/reports.rs:364-378`). A malicious reporter can get any post removed and its author
   struck. If an attached image matches the CSAM list, the author's posts are purged and the
   account is suspended for 10 years (`srv/reports.rs:380-399`, `srv/csam.rs:235-236`). This is
   the most urgent fix.
2. **Several safety layers silently fail open:**
   - All rate limiters let requests through when Dragonfly is slow or down
     (`srv/limits.rs:5-6`, `:728`; `srv/security.rs:236-255`).
   - CSAM matching with no providers configured answers "no match", not "unavailable"
     (`srv/csam.rs:48`, `:166-190`).
   - Nudity is treated as "not explicit" when Sightengine and Jev's photo read both fail, and
     nudity is never rechecked afterwards (`srv/moderation_flow.rs:856-861`,
     `srv/ai_recheck.rs:245`).
   - `GET /health/providers` tells anyone, without login, when Sightengine is out of quota
     (`srv/api.rs:78`, `:114-116`).
3. **Throwaway identities are cheap:**
   - Any client can send `X-SocialHub-Test-Account: 1` and get an account hidden from public
     surfaces that erases itself after 24 hours, with its strikes and reports
     (`srv/test_accounts.rs:30-45`, `:59-86`; `srv/anonymous.rs:183`).
   - Emails are not normalised (plus-addressing, Gmail dots), and email signup has no per-IP
     limit (`srv/signup_access.rs:6`, `srv/api.rs:293-302`).
   - A banned guest comes back after a few seconds of proof-of-work.
4. **No age assurance and no protection for minors.** The minimum age is still a placeholder
   (`docs/legal/terms-of-use.md:19`). Message requests and directory listing are **on by
   default** for everyone (`crates/socialhub-server/migrations/0038_directory_message_requests.sql:5-6`).
5. **Account takeover and device theft are weakly covered.** There is no device list, no remote
   sign-out and no new-device or key-release alert. Changing the password needs no
   re-authentication, and the recovery key stays valid after use (`docs/specs/account-recovery.md:99`,
   `:113-115`, `:142`; `srv/api.rs:637-670`).
6. **Location leaks:**
   - Public events return the exact address, micro-degree coordinates and the author's username
     without login (`srv/gatherings.rs:144-153`, `:750-781`).
   - Photos sent as chat **files** keep their EXIF and GPS data
     (`crates/socialhub-web-core/src/lib.rs:1707`).
   - Calls between met contacts go direct by default, which reveals both IP addresses
     (`docs/specs/calls.md:76-77`, `:191`).
7. **The legal and operations machinery is missing:**
   - no audit log of moderator actions or reviewer identity (`srv/reports.rs:664`, `:690`, `:718`);
   - no legal-hold or preservation flag;
   - no law-enforcement request process or contact point;
   - no notice form for people without an account (DSA Art. 16);
   - no process for terrorist-content removal orders (TCO Regulation, 1 hour).

**Overall readiness: partial.** It is fine for a closed beta of people who know each other. It is
**not** ready for open public signup until items 1–3 and 7 are fixed and Marco has decided on age
assurance (item 4). Most fixes are small, server-side and invisible to normal users.

## 2. Architecture facts that shape every answer

| Fact | Consequence for misuse | Evidence |
|---|---|---|
| Chats, voice, stickers, chat media and met/close-friends posts are end-to-end encrypted. | The server can't scan them. Abuse there is found only through reports and metadata. | `srv/ai_detect.rs:2-3`, `srv/social.rs:1462-1478` |
| Public posts, comments, events, public tags, about text and profile images are checked server-side before publishing. | Strong lever for public harm, if the providers are configured. | `srv/social.rs:1478-1516`, `srv/profile_images.rs:184-268` |
| The server stores the social graph in plaintext: connections, who asked whom, group members, and a "met in person" flag. Per message it stores sender, time and size, for 30 days. | Good for abuse heuristics. It is also a privacy liability and what law enforcement would ask for. | `docs/legal/data-inventory.md:37`, `:51-56`, `:138-139`; `srv/calls.rs:136-146` |
| No IP or request logs. IPs exist only as HMAC keys in rate-limit counters with short TTLs. | Strong privacy, but almost nothing to give authorities about a past incident and nothing to link sockpuppets. | `srv/limits.rs:756-758`, `:699`; `docs/legal/csam-and-logging.md` §2 |
| Accounts need an email only (6-digit code). Guests need only a device key plus proof-of-work. | There is little friction against sockpuppets. | `srv/api.rs:305`, `:517-560`; `srv/anonymous.rs:61-196` |
| "Met in person" is a rotating QR token (25 s, up to 10 scans per slot for accounts). | It stops mass forwarding, not a live relay. Physical presence is not proven (`docs/specs/account-free.md:13`). | `srv/connection_codes.rs:18-22`, `:199-211` |

## 3. Area by area

Ratings:

- **strong:** works today against a motivated abuser.
- **partial:** real protection with known gaps.
- **weak:** something exists, but it is easy to get around.
- **none:** no protection.

### 3.1 Summary table

| # | Area | Rating | Biggest gap |
|---|---|---|---|
| 1 | CSAM: public surfaces | partial | Providers off by default; no providers means "no match" |
| 2 | CSAM and grooming: private chats, contact with minors, age | weak | No minimum age, no age signal; message requests open by default |
| 3 | Sextortion and non-consensual intimate imagery (NCII) | weak | No NCII or sextortion report reason, no blur for incoming nudes, no form for non-users |
| 4 | Harassment, stalking, doxxing, location | partial | Exact event coordinates public; chat files keep GPS; direct calls leak IP |
| 5 | Spam, scams, fraud, sockpuppets, ban evasion | partial | Test-account header, fail-open limiters, weak email normalisation, guest re-registration |
| 6 | Drug, weapon and other illegal trade | weak (private) / partial (public) | Private groups (20 members, many per account) are invisible by design; group links can be set to never expire |
| 7 | Terrorism, extremism, credible threats | partial | No terrorism category for posts; no 1-hour removal-order process; threat escalation to police is manual |
| 8 | Hate speech, coordinated harassment, brigading | partial | Public content is checked; for private groups, only reports |
| 9 | Impersonation and verification abuse | partial | Face check runs on the device and can be forged by a modified client; no lookalike-name check |
| 10 | Malware and phishing links or files | weak | No URL or file scanning; any file type up to 100 MB |
| 11 | Account takeover and device theft | weak | No device list, remote sign-out or alerts; no re-auth for password change |
| 12 | Abuse of reports and moderation | **weak (critical bug)** | Reporter images are mixed into post evidence |
| 13 | Platform as anonymous infrastructure | partial | Share links never expire, have no use cap and serve blobs to anyone |
| 14 | Illegal events or gatherings | partial | Public events are checked; private events are E2EE |
| 15 | Abuse of the Sightengine and Jev fallback windows | partial | Nudity fails open; outage status is public |
| 16 | Legal readiness (DSA, TCO, German law, GDPR) | partial | Drafts exist; processes, contact points and records are missing |

### 3.2 CSAM on public surfaces — partial

**Have:**

- Public post images, video keyframes, reported content and profile images are hash-matched
  before any other processing (`srv/moderation_flow.rs:397`, `srv/profile_images.rs:184`,
  `srv/reports.rs:378`).
- The supported providers are PhotoDNA and Arachnid Shield (`srv/csam.rs:65`, `:173-180`).
- On a match:
  - the content is deleted and only a SHA-256 is kept (`srv/csam.rs:226`);
  - the account is suspended for 3,650 days pending review (`:235-236`);
  - the admin gets an email with ids only;
  - a person files the report through the CLI (`srv/main.rs:97-103`).
- If the CSAM provider can't answer, posts stay pending (`srv/moderation_flow.rs:425`) and
  profile images return 503 (`srv/profile_images.rs:215-218`).

**Gaps:**

- No real provider is active until the applications are approved
  (`docs/reports/csam-applications.md:7-8`). The default `hash_providers` is empty
  (`srv/csam.rs:48`), and an empty list returns **no match**, not "unavailable". A production
  server started with a missing config silently runs without CSAM checks.
- The `google` classifier passes config validation but is never called (`srv/csam.rs:83`,
  `:196-200`).
- Videos are never decoded server-side. Only the client-supplied poster and up to 8 keyframes are
  checked (`srv/moderation_flow.rs:53`, `:91`). A modified client can supply clean keyframes.
- The full photo is decrypted only when its manifest `size` is ≤ 20 MiB, and that size is
  declared by the client (`srv/moderation_flow.rs:18-19`, `:163`; `srv/media.rs:696`).
- The stored SHA-256 is of the server's re-encoded rendition, not the uploaded bytes
  (`srv/profile_images.rs:180`). Authorities can't match it against the original file.
- A Jev `child_safety` block that is not a hash match counts as a single rejected attempt, not an
  immediate strike or upload stop (`srv/strikes.rs:43-46`). The runbook says it should
  (`docs/reports/moderation-and-csam.md:307`).
- `rejected-media` can decrypt rejected `child_safety` media to disk (`srv/strikes.rs:899`). That
  conflicts with the report's "no downloads" rule (`docs/reports/moderation-and-csam.md:184`)
  and with § 184b StGB caution.
- A CSAM-suspended account can still send chat messages. Suspension does not block chat
  (`srv/strikes.rs:132`; `srv/chat.rs` checks suspension only for the group-name check at
  `:1286`).

### 3.3 Grooming, contact with minors, age assurance — weak

**Have:**

- The structure helps: a met-in-person QR connect, guests who can't send message requests, one
  request per pair ever, 2/10/20 message requests per minute/hour/day, and a first message of
  about 500 sealed characters (`srv/message_requests.rs:32`, `:104-176`).
- Calls only between active connections; relay forced when people have not met
  (`srv/calls.rs:137`, `:293`).

**Gaps:**

- No minimum age is set (`docs/legal/terms-of-use.md:19`; the privacy policy says 16,
  `docs/legal/privacy-policy.md:181`). There is no age declaration, no age signal anywhere, and no
  different defaults for young users.
- `discovery_listed` and `message_requests_open` default to **true**
  (`crates/socialhub-server/migrations/0038_directory_message_requests.sql:5-6`). The directory is public without a
  session (`docs/specs/message-requests.md:14-16`). An adult can browse nearby people by city and
  send message requests.
- Two paid, validated accounts can open a direct chat with no connection
  (`srv/chat.rs:470-478`).
- QR connects can be made at a school gate or in any physical setting. Nothing slows an adult
  who collects many new "met" connections with young people.
- Grooming happens inside E2E chats, which nobody but the participants can see. Reports from the
  child or a parent are the only signal. Chat reports are unverified, so they go to review and give
  no strike (`srv/reports.rs:412-420`). That is right, but it needs a fast human queue.

**What others learned:** Instagram moved teens to private-by-default and restricted DMs from
adults the teen doesn't follow (Teen Accounts, 2024). The trigger was grooming and sextortion
cases. SocialHub is in a better position because there are no follower-based DMs, but the open
directory with message requests on is the same risk on a smaller scale.

### 3.4 Sextortion and non-consensual intimate imagery (NCII) — weak

**Have:**

- View-once and timed media with server-enforced read deadlines; disappearing media can't be
  saved in the app (`srv/chat_media_retirement.rs:28-90`; `frontend/src/lib/chat-media.ts:205`).
- Public nudity check through Sightengine at a 0.5 explicit threshold
  (`srv/ai_detect.rs:78`). A private profile photo must be a real face and not AI-generated
  (`srv/profile_images.rs:318-326`).
- Re-sharing a private post needs the author's share link (`srv/share_links.rs:59-74`).

**Gaps:**

- There are no report reasons for "intimate image without consent", "sextortion / threats to
  share" or "fake or AI image of a real person" (`srv/reports.rs:48-62`). The earlier report
  recommended them (`docs/reports/encrypted-posts-moderation.md:296`).
- There is no notice form for people outside the audience. A victim whose image circulates in a
  met-only post can't report it (DSA Art. 16 asks for a mechanism open to anyone).
- No receiver-side nudity blur, so an unsolicited explicit image arrives unblurred.
- Screenshots are only warned about (`ChatMediaComposer.tsx:183`).
- There is no hash-based NCII matching (StopNCII) on public surfaces.
- Disappearing media plus 7-day chat-media retention means evidence disappears quickly. The
  victim's report is the only copy, and it is unverified (no message franking,
  `srv/reports.rs:12-13`).

### 3.5 Harassment, stalking and doxxing — partial

**Have:**

- Blocks (up to 2,000) end the connection and calls (`srv/message_requests.rs:399`;
  `docs/specs/calls.md:88-91`).
- "Where we met" stays in the E2EE contact record; nothing is stored or sent
  (`docs/specs/chat-where-met.md:16-19`).
- Directory location is rounded to the city centre (2 decimals), and the viewer's position to 1
  decimal, not stored (`srv/directory.rs:6-11`, `:75-80`).
- Photos and videos lose EXIF, GPS and timed-location tracks on the client for JPEG, PNG, WebP,
  GIF and MP4/MOV; Apple re-encodes HEIC (`crates/socialhub-media-meta/src/lib.rs:11-26`).
- Links from people the author hasn't met are shown as plain text
  (`docs/legal/community-guidelines.md` "Ads and spam").
- Link previews are fetched only by the sender's device, on request; recipients fetch nothing
  (`frontend/src/lib/link-preview.ts:10-19`).

**Gaps:**

- **Public events:** `GET /public/events` needs no login. It returns the full address, raw
  micro-degree coordinates and the author's username (`srv/gatherings.rs:144-153`, `:750-781`).
  A house party entered as a public event publishes a home address next to a username. Spaces
  also publish coordinates (`srv/spaces.rs:246-247`), but spaces are venues by intent.
- **Chat files:** files sent "as file" are sent byte for byte, including GPS
  (`crates/socialhub-web-core/src/lib.rs:1707`). WebM and TGS stickers are not stripped
  either (`:28-34`).
- **Calls:** for met contacts the call goes direct by default, which reveals both IPs
  (`docs/specs/calls.md:76-77`, `:191`). An ex-partner who was "met" can learn the other
  person's current IP and so a rough location.
- **Invite links:** the URL fragment carries the owner's private name
  (`docs/specs/invite-links.md:28`, `:36-38`). Anyone who sees a forwarded link learns it.
- **Maps:** the web app calls OpenStreetMap, Photon and Overpass directly, with the user's IP and
  typed places (F22 in `docs/legal/data-inventory.md:258`).
- **Repeat contact:** blocking is per account, and guests can re-register. A blocked harasser
  who has met the victim can come back as a guest and ask for a new QR connect, but that needs
  the victim to scan, so the risk is moderate.

### 3.6 Spam, scams, fraud, sockpuppets, ban evasion — partial

**Have:**

- Per-actor windows for every write path (`srv/limits.rs:95-141`, `:266-280`, `:327-374`). Per-IP
  windows for guests (`:362-368`).
- Guest proof-of-work at 18 bits, plus a global 600 per minute cap (`srv/state.rs:102`,
  `srv/anonymous.rs:79`, `:140`).
- Email re-signup hold for restricted accounts (`srv/privacy.rs:901`, `srv/api.rs:527-530`).
- Jev `spam` category on public text; ads and affiliate policy in the guidelines.

**Gaps:**

- **The test-account header** (`srv/test_accounts.rs:30-45`) works in production. Any client can
  mint hidden accounts that delete themselves, with their strikes and reports, after 24 hours.
  That makes a self-destroying burner account.
- **Limiters fail open** on any Dragonfly error or a 600 ms timeout (`srv/limits.rs:5-6`, `:728`). An
  attacker who can slow the cache gets unlimited sends.
- **Signup:** limited per email only. There is no per-IP limit and no normalisation of `a+1@` or
  `a.b@gmail.com` (`srv/signup_access.rs:6`, `srv/api.rs:293-302`). The `moderation_holds` email
  hold lasts at most 90 days, even after a 10-year CSAM suspension (`srv/privacy.rs:34`, `:866`).
- **Guests:** suspension is keyed by account id (`srv/strikes.rs:384-395`). A guest who is
  suspended or removed from a group registers a new device in seconds. App Attest returns 501
  (`srv/anonymous.rs:128-131`). Guests may join link groups (up to 20 members,
  `srv/limits.rs:259`).
- **No endpoint limits** on `/invite-links/inspect`, `/connections/code/inspect`, `/pairing` and
  `/pairing/lookup`, or `/contact-invites/inspect` (`srv/connection_codes.rs:229-245`,
  `srv/pairing.rs:64-136`, `srv/invite_links.rs:170-193`). Pairing codes are 48 bits with a
  5-minute life. Enumeration is impractical but not rate-capped.
- **Romance and investment fraud:** an attacker with a paid, validated account browses the
  directory and sends 20 message requests a day. Nothing looks at patterns such as many requests
  with high decline or block rates.

### 3.7 Drug, weapon and illegal trade — weak in private, partial in public

**Have:**

- Public posts and events are checked by Jev; public interest tags are checked for "illegal"
  (`srv/interests.rs:241`, `:382-396`).
- Group names get an advisory Jev check (`srv/chat.rs:1099-1137`).
- The guidelines forbid trade in drugs, weapons and stolen goods.

**Gaps:**

- Private groups are E2EE and hold up to 20 members (`srv/limits.rs:101-103`, owner decision
  5 Dec 2026). That keeps them small, but a dealer can run many groups: up to 20 new groups a day
  per account (`srv/limits.rs` `groups` window) and nothing links them.
- Group links can be set to **never expire** (`expires_in_days: 0`, `srv/group_links.rs:309`).
  `max_joins` of 0 means unlimited joins up to the member cap (`:271`, `:293-294`). Inspecting a
  link needs no session (`:469-512`).
- Group-name moderation is advisory only; the sealed name is never enforced.
- The only server-side signals are structural: link joins, member churn, guest share, and
  reports from members.

### 3.8 Terrorism, violent extremism, credible threats — partial

**Have:**

- Jev `threat` and `violence` categories on public content. A threat gives a strike at once, even
  for a post that was never published (`srv/strikes.rs:468`;
  `docs/legal/community-guidelines.md` "Strikes").
- "Terrorism" is in the tag and group-name policies.

**Gaps:**

- There is no terrorism or extremism category in the post policy (`srv/moderation.rs:23`).
- No process for **removal orders under the EU Terrorist Content Online Regulation 2021/784**,
  which requires removal within one hour and a reachable contact point.
- No escalation path from a credible-threat finding to the authorities (DSA Art. 18). The admin
  email exists only for CSAM.
- Recruitment through private groups is invisible to us by design, so we depend on reports.

### 3.9 Hate speech, coordinated harassment, brigading — partial

**Have:**

- Public posts and comments are checked by Jev for hate, harassment and toxic content before
  publishing.
- Authors can delete comments on their posts.
- Comment audiences match the post's.
- Message requests are limited to 2/10/20.

**Gaps:**

- No per-author comment controls: limit to met people, slow mode, or filtered words.
- No detection of a burst of replies from accounts that are new or unconnected to the author.
- Brigading through message requests to someone listed in the directory is limited per sender,
  not per recipient. There is no cap on incoming requests (`srv/message_requests.rs`).

### 3.10 Impersonation and verification abuse — partial

**Have:**

- On-device face verification with liveness prompts, using a pinned SFace model
  (`crates/socialhub-face/src/lib.rs:8-34`, `srv/verification.rs:33`).
- The server keeps a signed packet bound to the private image's hash, valid for 365 days
  (`srv/verification.rs:53-89`, `:184`).
- The private photo must be a real face and not AI-generated; Sightengine genai at ≥ 0.8, with
  Jev as fallback (`srv/profile_images.rs:317-321`).

**Gaps:**

- "A modified client could sign a result without a real check" (`srv/verification.rs:14-16`).
  The badge proves "this face matched this photo on some device", not identity.
- No defence against live deepfakes (`docs/specs/profile-verification.md:82-85`).
- No check for lookalike usernames or display names against existing or verified accounts.
- No report reason for impersonation.
- Verification doesn't tie to any ban: a verified account that is banned can verify again with a
  new email.

### 3.11 Malware and phishing links or files — weak

**Have:**

- Unmet authors' links are not clickable in posts.
- The apps warn before opening risky files (`docs/specs/chat-files.md:84-86`).
- Event links are never fetched by server or client (`srv/gatherings.rs:18-19`).

**Gaps:**

- No URL reputation check and no file scanning; any type up to 100 MB in chats and 2 GiB per
  object (`srv/media.rs:36`, `:201-208`).
- No warning for lookalike or punycode domains, link-shorteners, or "login" pages.
- Because chats are E2EE, the server can't scan. Any check must run on the device.

### 3.12 Account takeover and device theft — weak

**Have:**

- Passkeys with PRF, with origin, RP ID, user-verification and sign-count checks
  (`docs/specs/account-recovery.md:18`, `:84-85`).
- 1-day sessions (`srv/security.rs:233`).
- Key-release throttling: 5 free failures, then doubling lockouts. A release audit the user can
  see (`srv/key_release.rs:28`, `:34`, `:54-87`).
- Re-auth for account deletion (`srv/privacy.rs:292-329`).

**Gaps** (`docs/specs/account-recovery.md:89-99`, `:113-115`, `:140-142`):

- no device list and no remote sign-out;
- no new-device, key-release, password-change or recovery-key alerts;
- `PUT /me/bundle` (password change) needs no re-auth (`srv/api.rs:637-670`);
- a stolen session can download the password-wrapped bundle and guess the password offline;
- TOTP is not a login factor and can't be disabled;
- the recovery key stays valid after use;
- no app lock;
- the email-code verifier is an unsalted SHA-256 (`docs/specs/account-recovery.md:95-97`).

### 3.13 Abuse of reports and moderation — weak (critical bug)

**Have:**

- One report per reporter per target (`srv/reports.rs:246-262`).
- One result and at most one strike per post version (`:152-160`, `:438`, `:520`), so mass
  reporting gives no extra strikes.
- Report rate limits: 5/30/100 per account, 3/10/30 per guest (`srv/limits.rs:139-141`, `:333`).
- Unverified reports (chat, profile, message request) can't remove or strike; they go to review
  (`srv/reports.rs:412-420`).
- The reporter is never named; there is a human review and an appeal.

**Gaps:**

- **Critical — evidence injection.** The comment says reporter images are only for chats and
  profiles (`srv/reports.rs:12`, `:118`). The code adds them for **every** kind, including verified
  post reports (`:364-376`). A post report is "verified", so a Jev block caused by the
  reporter's image removes the post and strikes the author (`:444-517`). A CSAM hit from the
  reporter's image purges the post and suspends the author for 10 years (`:380-399`). For profile
  and message-request reports, an injected CSAM image also triggers `handle_match` against the
  reported person (`:320-332`). For a chat message report a CSAM hit creates **no** record at all
  (subject `None`, `:333-335`).
- A single report triggers an automatic decision. There is no reporter reputation: accuracy of
  past reports, connection to the target, account age.
- No moderator audit log. Decisions store `{"by":"person"}` without who
  (`srv/reports.rs:664`, `:690`, `:718`). Neither the CLI nor `rejected-media` exports are logged.

### 3.14 SocialHub as anonymous infrastructure — partial

**Have:**

- Monthly upload quotas (free: 1 GiB) and daily caps (`srv/limits.rs:575-578`,
  `srv/media.rs:41-50`).
- Guests can't upload.
- Chat media is deleted after 7 days and messages after 30 (`srv/media.rs:37`, `srv/chat.rs:942`).
- Unfinished uploads are deleted after about a day (`srv/media.rs:600`).

**Gaps:**

- **Share links** never expire, have no use cap and no creation limit. They serve encrypted media
  chunks to anyone, up to 2,000 opens an hour per IP (`srv/share_links.rs:36`, `:78-91`,
  `:117-126`, `:168-175`). The key travels in the URL fragment. That is an end-to-end-encrypted
  file host we can't inspect: anyone with a free account can post a met-only post and hand out the
  link as a public download for illegal files, with no global egress limit.
- `quotas.enabled` can switch quotas off (`srv/limits.rs:533-534`).
- Bots and C2 over chat are possible: 5,000 messages a day per account, 16 KiB per guest message.
  That is a slow channel, but the server sees only ciphertext timing.

### 3.15 Illegal events or gatherings — partial

**Have:**

- Public events are checked before publishing (text, address, links, photos)
  (`srv/gatherings.rs:1345`).
- The guidelines say real events only and no lures.

**Gaps:**

- Private events are E2EE or HPKE-sealed to invitees (`srv/gatherings.rs:9-10`), so we only see
  reports.
- No pattern checks, such as the same event many times or unusual RSVP bursts from new accounts.
- Removed public events are not pulled from Buffer, where they may have been crossposted
  (`docs/specs/crossposting.md:79`).

### 3.16 Sightengine and Jev fallback windows — partial

**Have:**

- When Jev is down, posts wait: retries with backoff, then held for a person after 8 tries or 30
  minutes (`srv/moderation_flow.rs:573-636`).
- Profile images, tags and about text return 503 (`srv/profile_images.rs:239-245`).
- When CSAM matching can't answer, posts wait and images return 503.

**Gaps:**

- When Sightengine fails, it is skipped for 600 s (quota or credentials) or 60 s (transient)
  (`srv/provider_health.rs:31-32`, `:49-54`). Nudity then falls back to Jev's photo reading. If
  that fails too, the result is "not explicit" (`srv/moderation_flow.rs:856-861`).
- Only the AI label is rechecked later (`srv/ai_recheck.rs:245`), and items are dropped unlabelled
  after 30 days (`:23`, `:89-93`).
- `GET /health/providers` is public and shows `quota_exhausted` and its start time
  (`srv/api.rs:78`, `:114-116`). An attacker can watch for the window, or burn our Sightengine
  quota on purpose with genai at 5 operations per image (`docs/specs/trust-moderation.md:142`),
  then post explicit images that only Jev's general guideline read stands between.

### 3.17 Buffer crossposting and Fediverse

- **Buffer:** only public, published root posts are crossposted (`srv/crosspost.rs:438`,
  `:614-624`). That is right. A later removal is **not** propagated (`docs/specs/crossposting.md:79`).
  Under DSA Art. 17 we should at least tell the user to delete it there.
- **Fediverse:** no code yet (`docs/specs/trust-moderation.md:53`). Inbound federated media would
  be content we host but did not check at upload. Mastodon instances learned this the hard way
  (see section 5). Hash-match inbound media, start with an allowlist of instances, and keep a
  shared blocklist before opening federation.

## 4. Improvements, ranked by risk × likelihood

Effort: S is up to 2 days, M up to 2 weeks, L longer. Cost is the running cost beyond
engineering time. Each web-visible change follows the web and Apple parity rule.

**Server-only (no parity work):** 1, 2, 3, 9, 10 (except the notice form), 13, 15.

**Web and Apple:**
- 4: age step, defaults
- 5: device list, alerts, app lock
- 6: event privacy, chat-file stripping, call relay
- 7: report reasons, notice form, blur
- 8: friction screens
- 11: franking client
- 12: link and file warnings
- 14: audience cap

| Rank | Improvement | Abuse it stops | User friction | Privacy impact | Effort | Cost |
|---|---|---|---|---|---|---|
| 1 | **Fix report evidence injection**: reporter images only for unverified targets; never let unverified images cause strikes, purges or CSAM `handle_match` against someone else; a CSAM hit in reporter-supplied media goes to a human with the *reporter* as the first subject; always create a record | Framing innocent users; 10-year false suspensions | None | None | S | 0 |
| 2 | **Fail closed or loudly**: refuse to start in production with no CSAM provider (or treat an empty list as "unavailable"); nudity "unknown" goes to review, not "not explicit"; recheck nudity like AI labels; login-gate `/health/providers`; in-process fallback limiter for signup, guest registration, reports and message requests when Dragonfly fails | Outage-window exploitation, silent loss of CSAM checks, rate-limit bypass | Rare: a public post waits a few minutes during an outage | None | S | 0 |
| 3 | **Stop cheap throwaway identities**: honour the test-account header only with a server secret or allowlist; normalise emails (`+tag`, Gmail dots) and block disposable domains; per-IP (keyed HMAC, 24 h) signup limit; raise guest proof-of-work automatically when registrations spike; keep `moderation_holds` as long as the suspension (CSAM: years); per-IP join limits for guest link-group joins (exist) plus a guest-share cap per group | Sockpuppets, ban evasion, self-erasing burners, spam waves | None for normal users; a few seconds more on a guest phone during an attack | Low: keyed hashes only, short TTL | S–M | Disposable-domain list: free |
| 4 | **Minors package** (policy decision): set the minimum age (16 recommended for Germany, GDPR Art. 8); a birth-year question at signup and guest upgrade, stored only as an "under 18" flag; under-18 defaults: not in the directory, message requests off, calls relayed, no direct chats without a connection, adult-to-minor message requests blocked; metadata signal for adults who collect many young connections (goes to review, never auto-ban) | Grooming, adult contact with minors, sextortion of teens | One question at signup; teens see safer defaults | Low: one flag; no ID upload. Stronger assurance (EU age app, ID check) only if the law requires it | M | 0 (self-declaration); later EU age app is free; commercial checks about €0.10–1 each |
| 5 | **Account security basics**: device and session list with remote sign-out; email and push alert on new device, key release, password or passkey change and recovery-key use; re-auth for `PUT /me/bundle`; rotate the recovery key after use; optional app lock (biometric or PIN) | Account takeover, stolen phones, abusive partners reading chats | Only on security events; app lock opt-in | Positive | M | Email volume: negligible |
| 6 | **Location hygiene**: strip metadata from photos and videos sent as chat files by default ("Send original" with a warning); public events show the street and an area pin, with the exact pin to RSVPs or the host's choice, and a warning when the address looks like a home; round public coordinates; relay calls by default for everyone (or until both turn direct on); proxy map tiles and place search | Stalking, doxxing, IP and location leaks | None; slightly higher call latency on relay | Positive | M | TURN bandwidth: estimated +€20–80/month at beta scale (`docs/specs/calls.md:239-250`) |
| 7 | **NCII and sextortion**: report reasons "intimate image without consent", "sextortion / blackmail", "fake or AI image of me", "impersonation", "child safety", each to a priority human queue with a target of hours; a web notice form for anyone (DSA Art. 16); on-device nudity blur for images from non-close contacts (Apple SensitiveContentAnalysis; a small local model on web), default on for under-18; StopNCII hash matching on public surfaces | NCII spread, sextortion, unsolicited nudes | One tap to unblur; nothing for others | E2E intact: blur runs on the recipient's device; hashes only | M | StopNCII: free for partners (application) |
| 8 | **Metadata abuse signals with friction only on suspicious patterns**: score new accounts and guests on connection and request fan-out, decline and block ratio, reports from distinct met contacts, link-group join bursts, guest churn per IP, quota spikes; at a threshold slow down, step up proof-of-work, ask for a passkey or email check, or queue for review. Never read content | Spam, scams, romance and investment fraud, brigading, bot farms | Invisible for normal behaviour | Medium: uses metadata we already hold; needs a DPIA entry and short retention | M | 0 |
| 9 | **Link hygiene**: share links default 30 days (max 1 year, renewable), with a view cap and per-account creation limit; global egress cap per link and per account; group links max 30 days (remove "never"); rate limits on inspect, pairing and contact-invite endpoints; remove the private name from invite fragments or make it opt-in | Encrypted file hosting for illegal files; dealer and spam groups with permanent links; enumeration | Almost none; old links need a re-share | Positive | S | Saves egress |
| 10 | **Legal and operations kit**: moderator identity and audit log for every decision and every `rejected-media` export; legal-hold flag (preserve existing data for a preservation request or Art. 18 case, pausing retention jobs for that account); law-enforcement request runbook and a single contact point (DSA Art. 11/12, TCO Art. 15, 1-hour removal); Art. 18 escalation for credible threats; transparency counts; statement-of-reasons export to the EU database | Legal exposure, Telegram-style "non-cooperation" risk, insider misuse | None | Positive for accountability; a legal hold keeps data longer for named accounts only | M | Lawyer review: estimated €2–5k |
| 11 | **Message franking** (verifiable chat reports, the Facebook Messenger construction) | Fabricated chat evidence; allows strikes for confirmed chat abuse | None | E2E intact: only the reported message is revealed, by the reporter | L | 0 |
| 12 | **On-device link and file warnings**: lookalike and punycode domains, shorteners, executables and macro documents; optional hash-prefix Safe Browsing check that sends no full URL | Phishing and malware | A warning before opening suspicious things | Low: a hash prefix only (Google Web Risk is paid for commercial use) | M | Web Risk: estimated free to low tens of € a month at beta scale |
| 13 | **Enforcement consistency**: Jev `child_safety` is an immediate strike, upload stop and review; CSAM suspension also stops sending chats and joining groups; propagate removals to Buffer (delete call, or tell the user) | Repeat child-safety attempts; content staying up elsewhere | None | None | S | 0 |
| 14 | **Private audience and met-velocity caps**: limit new "met" connections a day for new accounts (the guest cap exists; add an account one); cap private audiences (recommended earlier, `docs/reports/encrypted-posts-moderation.md:296`) | Mass distribution in E2E spaces, school-gate harvesting | Only for heavy users | None | S | 0 |
| 15 | **Hash and evidence quality**: also hash the original decrypted bytes for CSAM reports; use PDQ alongside PhotoDNA for re-encoded variants; when the BKA confirms a channel, report while the bytes are in memory (see `docs/legal/csam-and-logging.md` option a) | Unusable CSAM reports | None | None | S–M | 0 |

### What is not recommended without Marco's explicit policy decision

- **Client-side scanning of private messages or private posts** (CSAM hashes or classifiers before
  encryption). It breaks the E2E promise, invites false positives and scope creep, and is the
  core of the contested EU "chat control" proposal. It is rejected in
  `docs/reports/encrypted-posts-moderation.md` §4.6; nothing here changes that.
- **Logging IPs for sign-ups or logins**. No law requires it today
  (`docs/legal/csam-and-logging.md` §2). Item 3's keyed, 24-hour counters are the privacy-friendly
  middle ground. A short (7–14 day) hashed sign-up IP record would help link ban evaders and answer
  authorities, at a clear privacy cost. **Policy decision.**
- **Phone-number or ID verification for everyone**. It is strong against sockpuppets but heavy
  friction, and it conflicts with the guest model. Use it only as a step-up on suspicious patterns
  (item 8), if at all.

## 5. How others handle it, and what went wrong

Based on public reporting up to mid-2026.

| Service | Model | What works | What went wrong, and the lesson for us |
|---|---|---|---|
| **Signal** | E2EE everything; minimal metadata (sealed sender); phone number at signup | Subpoena answers contain only the account creation date and last connection. Message requests with "report spam". | Spam and scams through message requests and usernames. A phone number is its only sybil brake. **Lesson:** SocialHub holds much more metadata than Signal, which is useful for abuse heuristics but also what will be requested. Decide deliberately what to keep. |
| **WhatsApp** | E2EE chats; unencrypted metadata, profile and group photos | Behaviour-based bans from metadata (millions a month). Report sends the last messages, disclosed by the reporter. Forwarding limits and "forwarded many times" labels after the 2018 India lynchings. NCMEC reports from unencrypted surfaces. Recent "safety overview" when strangers add you to groups. | Group invite links were indexed by search engines (2019–2020). Scam-centre accounts at industrial scale. **Lesson:** metadata heuristics (item 8) and invite-link hygiene (item 9) are the proven E2E-compatible levers. Reporter-disclosed evidence works. |
| **Telegram** | Cloud chats not E2EE by default; public channels and huge groups | Some removal in public channels. | Germany's Federal Office of Justice fined it €5.125 million (2022) for no NetzDG reporting channel or contact point. CEO arrested in France (August 2024) over complicity charges and refusal to answer authorities. It then started handing over IPs and phone numbers on valid requests and joined the IWF. **Lesson:** a reachable contact point, a working notice-and-action flow and a law-enforcement request process are cheap, and their absence is what turns crime on a platform into the operator's legal problem (item 10). |
| **Instagram** | Not E2EE in most DMs; huge reach; teens on the platform | Teen Accounts (private by default, DMs only from people they follow, 2024). On-device nudity blur in DMs. Mass takedowns of sextortion networks. Age estimation partners. | Sextortion of teens led to deaths and lawsuits from US states (2023–). Recommendation systems connected adults to minors. **Lesson:** age-aware defaults (item 4) and recipient-side blur (item 7) are now the standard, and regulators expect them (DSA Art. 28 guidelines). |
| **Bluesky** | Public, open protocol; composable moderation (Ozone, labelers) | Shared labels, quick hiring of moderators. | User surges (Brazil 2024, November 2024) brought spikes in CSAM and spam reports. It had to scale moderation fast and add age assurance where laws demand it, and blocked one US state rather than comply. **Lesson:** plan the moderation and report queue for spikes; reporting tools must be ready before growth. |
| **Mastodon / Fediverse** | Federated; each instance moderates | Defederation, shared blocklists. | A Stanford Internet Observatory study (2023) found known CSAM on large instances, with no shared hash matching. Spam bot waves hit instances with open signups (2024). **Lesson for SocialHub's Fediverse plan:** hash-match inbound media, start allowlist-only, rate-limit federated follows and replies, and treat our instance as a DSA hosting service (section 3.17). |

## 6. Legal exposure (summary, **[lawyer]** throughout)

| Rule | What it asks | Where we are |
|---|---|---|
| **DSA Art. 11, 12** | Single points of contact for authorities and users | Not set up (imprint draft only) |
| **DSA Art. 16** | Notice-and-action mechanism open to **anyone**, with confirmation and decision | In-app reports for users only; no form for non-users |
| **DSA Art. 17** | Statement of reasons to the affected user | Implemented (`srv/strikes.rs:84ff`) |
| **DSA Art. 18** | Promptly inform authorities of suspected crimes threatening life or safety | CSAM: manual CLI marking; threats: no path |
| **DSA Art. 20, 21** | Internal complaints for 6 months; out-of-court bodies | Appeals exist; retention is 183 days (`srv/privacy.rs:39`) |
| **DSA Art. 22, 24, 28** | Trusted flaggers, transparency DB, protection of minors | Section 3 duties largely don't apply to micro and small enterprises (Art. 19), except Art. 24(3). Art. 28 expectations are still the benchmark. |
| **TCO Regulation 2021/784** | Remove terrorist content within **1 hour** of a removal order; contact point | No process |
| **Germany: DDG, TDDDG, TKG** | NetzDG largely replaced by the DSA, with the DDG naming the Federal Network Agency (BNetzA) as Digital Services Coordinator. If chats make SocialHub a number-independent interpersonal communications service, telecom secrecy (§ 3 TDDDG) and data-request duties (§ 174 TKG / §§ 22–24 TDDDG) apply, and interception duties above size thresholds (§ 170 TKG, TKÜV). | Classification open **[lawyer]**. We hand over only what we have. Plaintext graph and 30-day message metadata are what would be requested. |
| **Youth protection** | JuSchG § 24a precautionary measures (large providers); GDPR Art. 8 (16 in Germany) | Minimum age unset |
| **EU CSAM rules** | Interim Regulation 2021/1232 (status per `docs/legal/csam-and-logging.md`); CSA Regulation not adopted | We scan only public and reported content, so we don't depend on the derogation. § 184b StGB: no copies kept. |
| **GDPR** | DPIA (graph, face, minors), Art. 5 minimisation, Art. 32 security | DPIA not written; item 8 needs one |

## 7. Doc and code mismatches found

- `docs/legal/ropa.md:26` and the comment in `migrations/0014_profile_images_csam.sql:30-31`
  still mention encrypted CSAM evidence. None is kept.
- The user-agent note in `srv/privacy.rs:79` and `:1034` and in
  `docs/specs/account-recovery.md:51` says up to 120 characters; only a platform label is stored
  (`srv/key_release.rs:99-105`).
- Report retention in `docs/legal/data-inventory.md:193` ("90 days … forever") versus the code's
  183 days. `alert_tokens` is missing from the inventory.
- `docs/specs/group-invite-links.md` is referenced from `srv/limits.rs:217` and
  `srv/group_links.rs:1` but doesn't exist. The comment at `srv/limits.rs:246` describes expiry
  wrongly.
- `docs/reports/encrypted-posts-moderation.md:32` says reports on private posts give no strikes;
  the code gives strikes.
- `docs/specs/trust-moderation.md:33`, `:38` claim required AI analysis of private-post media;
  none is sent.
- Guest file sending (`docs/legal/README.md` open question): the server now refuses guest uploads
  (`srv/media.rs:189`).

## 8. Questions for Marco

These are only the real policy, legal and cost decisions.

1. **Which of the top 10 should be built?** Recommended: 1–3 now, as small server-only fixes. Then
   5, 6, 9 and 10. Then 4 and 7 after the age decision, then 8.
2. **Minimum age** and whether under-18s get the safer defaults in item 4.
3. **Short hashed sign-up IP record** (7–14 days) for linking ban evaders: yes or no?
4. **Lawyer review** of section 6, estimated €2–5k.

## Sources

Code and docs: as cited inline. External: DSA (Regulation (EU) 2022/2065); TCO Regulation (EU)
2021/784; GDPR; § 184b StGB; BKA FAQ on Art. 18 DSA and the IP-retention bill, both as cited in
`docs/legal/csam-and-logging.md`; the platform history in section 5 is from public reporting
(BfJ press release on the Telegram fine, 2022; reporting on the French investigation, 2024; Meta
newsroom posts on Teen Accounts and sextortion takedowns, 2024; Stanford Internet Observatory,
"Child Safety on Federated Social Media", 2023).
