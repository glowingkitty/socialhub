# Legal documents

**DRAFT for legal review. Not legal advice. Not yet in force.**

This folder holds the drafts of SocialHub's [Imprint](imprint.md), [Terms of Use](terms-of-use.md), [Privacy Policy](privacy-policy.md) and [Community Guidelines](community-guidelines.md), the [data inventory](data-inventory.md) (internal), the [record of processing activities](ropa.md), the [GDPR compliance pass](gdpr-compliance.md) and the [CSAM, logging and retention notes](csam-and-logging.md). The Privacy Policy is for users: plain language, no table or field names. They were written from a review of the code base on 27 November 2026 and must be checked by a lawyer before use.

The in-app pages render these files with a small markdown renderer. Use only `#`, `##` and `###` headings, paragraphs, `-` bullet lists, **bold** and [links](https://example.org). Do not use tables, HTML or nested lists.

## Versions

- Terms of Use: `2026-11-30-draft` (30 Nov 2026: the strike rules, see below; strikes, profile photos)
- Privacy Policy: `2026-11-30-draft` (30 Nov 2026: rejected posts and strikes, see below; r4: chat reminders and browser push; r3: rewritten in plain language; posting, private close friends, moderation, reports, strikes, profile photo checks, Sightengine, known-CSAM matching; controller, chat storage, export and deletion, retention matching the data inventory, cookies, breaches, minimum age)
- Imprint: `2026-11-28-draft` (operator data from the OpenMates imprint; shown in the app; not part of the consent record)
- Community Guidelines: `2026-11-30-r2-draft` (r2, 30 Nov 2026: a single post rejected before publishing gives no strike, three within 7 days give one, threats of violence at once; reported violations are a strike with an email and in-app notice; strikes are private and shown in Settings; a third strike suspends until a person reviews it and never deletes the account. Shown in the app; not part of the consent record)
- 30 Nov 2026: the Terms of Use ("Strikes") and the Privacy Policy ("Rejected posts and strikes") describe the same strike rules. The meaning changed, so their consent versions are `2026-11-30-draft` in the web and Apple apps (`LEGAL_VERSIONS`, `LocalProfile.swift`): people who accepted an older version are asked again.

Each document states its version and last-updated date in its first lines. A version identifier is the date of the change, with `-draft` until the document is in force. Change the version whenever the meaning changes. A typo fix that changes no meaning can keep the version.

## Re-acceptance

The app stores the consent record locally on the device: the date of acceptance and the version of each document. It is not sent to the server.

When the app starts, it compares the stored versions with the current ones. If either version differs, or no record exists, the app shows the changed document and asks the person to accept it again before they continue. The new acceptance replaces the stored record.

Clearing the browser's site data or removing the app also removes the consent record, so the person is asked again.

## Facts the drafts rely on

Re-check these when the code changes:

- Chat messages expire on the server after 30 days (`crates/socialhub-server/src/chat.rs`), chat attachments and chat media after 7 days (`chat.rs`, `crates/socialhub-server/src/media.rs`), and unfinished uploads after about a day (`crates/socialhub-server/src/worker.rs`).
- Login sessions last 1 day (`crates/socialhub-server/src/security.rs`), email codes 10 minutes (`crates/socialhub-server/src/api.rs`), and challenges about 2 minutes (`anonymous.rs`, `key_release.rs`).
- Deletion markers for synced records are kept for 180 days (`crates/socialhub-server/src/records.rs`).
- Rate-limit counters live in Dragonfly and expire automatically (`security.rs`). Per-IP and per-identity limits with windows up to 24 hours are in progress.
- The key-release audit log stores up to 120 characters of the user agent (`key_release.rs`).
- Email is sent through Brevo or SMTP (`api.rs`).
- The web app loads map tiles from tile.openstreetmap.org, and its place search calls photon.komoot.io and overpass-api.de directly from the browser (`frontend/src/lib/places.ts`). The Apple app uses MapKit.
- No analytics, advertising or tracking scripts and no push tokens were found.
- Export and deletion: `crates/socialhub-server/src/privacy.rs` (export, erasure, retention jobs) and docs/specs/privacy.md. Key-release log 90 days, throttles 1 day, declined requests 30 days, pending requests 90 days, decided reports 1 year, tombstones 90 days, deletion log 1 year.
- No request logging; container logs rotate by size (`compose.staging.yaml`).

## Open questions for Marco

- Legal entity: company name, legal form, register number, postal address, and who signs as controller.
- Contact email and privacy email, and whether a legal notice (Impressum) page is needed.
- Whether a data protection officer is required.
- EU representative, if the controller is outside the EU.
- Production and staging hosting provider and location. The staging proposal recommends an EU provider, but none is confirmed in the docs.
- Data processing agreements with Vercel, Brevo and the server host, and the transfer basis for Vercel (EU-US Data Privacy Framework or Standard Contractual Clauses).
- Maps and place search: keep calling OpenStreetMap tiles, Photon and Overpass straight from the browser (this sends IP address, typed search text and coordinates to those operators), proxy them through our server, or switch providers. The OpenStreetMap tile usage policy also needs checking for production use.
- Governing law, place of jurisdiction, and participation in consumer dispute resolution.
- Minimum age and parental consent rules.
- Retention periods to confirm: server and reverse-proxy logs (planned 14 days; are IP addresses logged?), backups (planned 14 days), the key-release audit log, unused guest identities, pending connection requests, accepted connections after a guest leaves, and deleted accounts.
- Account deletion is in the app (Settings, "Delete account"); see gdpr-compliance.md "For Marco or a lawyer" for the remaining decisions.
- Guest file sending: the terms say files need an account, but the server currently accepts chat attachments from guests. Decide which is correct.
- Which features need an account or a paid plan.
- Moderation: what is kept for abuse reports, for how long, and who can access it. Reporting and appeals for EU Digital Services Act duties.
- Planned profile checks with external image and AI services: the provider, what is sent and the retention, before that feature launches.
- Apple App Attest, if enabled: what signals are kept.
- Push notifications: update the policy before system notifications launch.
