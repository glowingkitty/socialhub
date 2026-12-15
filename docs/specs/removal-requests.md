# Priority reports, removal requests and nude image blurring

Owner decision, 6 Dec 2026 (fix 7 of `docs/reports/misuse-threat-assessment.md`, section 3.4 and
the DSA Art. 16 row of section 6).

## Priority report reasons

Five reasons are added to reports and handled first by a person:

| Reason | Label (web and Apple) | Where |
|---|---|---|
| `intimate_image` | Intimate image shared without consent | posts, comments, profiles, chat messages, message requests |
| `sextortion` | Threatening to share intimate images (sextortion) | same |
| `fake_image` | Fake or AI image of me | same |
| `impersonation` | Impersonation | profiles, chat messages, message requests (not posts) |
| `child_safety` | Child safety | everywhere (was "Endangers a child") |

Each is also its own category (the DSA reason stored with the report); older clients that send only
the reason get the same category (`reports::category_of`).

Server (`crates/socialhub-server/src/reports.rs`, `PRIORITY`):

- Evidence rules are unchanged (`docs/specs/report-evidence.md`): post reports are verified, chat,
  profile and message-request reports are unverified and never lead to a strike, a removal or a
  suspension.
- The model still checks the report. It may remove a **verified** post at once (with the usual
  strike and statement of reasons), but it never dismisses a priority report: unless the post was
  removed, the report stays `open` and the reporter is told "A person will take a closer look".
  A stored "allowed" answer for the same post version is not reused to dismiss it either.
- `socialhub-server moderation queue` lists priority reports and priority removal requests first
  (`"priority": true`), before suspensions, appeals, held posts, other reports and other removal
  requests.
- The admin (`SOCIALHUB_ADMIN_EMAIL`) gets an email per reported item and day (a Dragonfly key
  over a keyed hash of the item): report id, the item's kind and id, the category. No content,
  never the reporter.

## Removal requests (DSA Art. 16 notice and action)

A form open to anyone, with or without an account:

- Web: the public page `/removal-request` (served by the static web app; no account gate), and
  Settings → **Request removal of content** (its own row below Legal).
- Apple: Settings → **Request removal of content**, a native form with the same fields and words
  (`RemovalRequestForm.swift`), sending through the shared core like the web.

Fields: what it is about (a link, or where it was seen), the reason (the five priority reasons or
"Other illegal content", `illegal_content`), an explanation, a contact email (required, "used only
to confirm we received your request and to answer you") and the statement "I believe in good faith
that the information in this request is accurate and complete." (required).

Core: `removal_request {about, reason, explanation, email, good_faith}` →
`POST /notices` (`crates/socialhub-server/src/notices.rs`), no session needed.

Server:

- Rate limit per address by its keyed hash in Dragonfly (`limits.notices`, default 2 a minute,
  5 an hour, 10 a day; 429 `notice_rate_limited`). No captcha.
- Stored in `removal_notices` (migration 0057) with status `open`.
- Confirmation of receipt (Art. 16(4)): on screen with the reference, and by email to the sender
  (at most 3 confirmation emails per address a day, so the form can't flood someone's inbox).
- The admin gets an email with the notice id and reason only (one per "about" text a day).
- A person decides with `socialhub-server moderation decide <id> remove|dismiss --note "…"`; the
  sender gets the decision and the note by email, with how to dispute it (Art. 16(5)). The content
  itself is acted on with the usual commands.
- Retention: 183 days after the decision, or after it was sent while still open
  (`privacy::retention`), like reports. Listed in `docs/legal/data-inventory.md` and the privacy
  policy.

Open legal point: Art. 16(2)(c) also asks for the notifier's name (except for child sexual abuse
offences). The form asks only for an email, as decided; a name field is a one-line addition.

## Space, event and photograph requests

A space or event's options menu opens the notice form with its listing attached. A space photo's
credit panel opens the form for that photo alone. These forms accept a reason and explanation,
the good-faith statement, and an optional contact email. The unauthenticated form still validates
that the target is public. Reporting an audience-restricted event requires access to the event.

The existing moderation queue lists the target and the member event's revision where applicable.
Privacy and photo copyright cases go first. Submitting a request leaves the listing visible.
An operator who confirms a report can choose `remove` to hide the target and record their
decision, or `dismiss` to close it. A member event edited after the request needs another look
before removal. An accepted photo request hides only that photo.

For urgent cases, the proposed practice is immediate human review and a recorded hide as soon
as the reviewer confirms exposure of private information, intimate imagery shared without
consent, or a clear legal obligation. Selecting a reason alone does not hide a listing.

To enable Discord delivery on staging, set `catalog_removal_discord_webhook` in the staging Vault
to a private review channel. The worker retries delivery and sends the notice reference only.
The existing queue and configured admin email remain available while webhook delivery is pending.

## Nude image blurring (Apple only)

No switch of our own and no scanning by us. The Apple app follows the system setting through
Apple's SensitiveContentAnalysis framework (`SCSensitivityAnalyzer`):

- Only when `analysisPolicy != .disabled` (the person turned on Sensitive Content Warning, or
  Communication Safety is on for a child account).
- Incoming images in chats and in posts from people who are **not close friends** are analysed on
  the device; a sensitive image is shown blurred with "Show anyway". Own images and images from
  close friends are never analysed.
- Nothing leaves the device: no image, no hash, no result.
- Needs the `com.apple.developer.sensitivecontentanalysis.client` entitlement (`analysis`) on iOS
  and macOS (`apple/project.yml`).
- Settings → Privacy and security shows the note: "To blur nude images you receive, turn on
  Sensitive Content Warning in iPhone Settings > Privacy & Security."

Web: nothing for now (an allowed platform difference: there is no on-device system classifier in
browsers).
