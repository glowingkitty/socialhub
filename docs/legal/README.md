# Legal documents

**DRAFT for legal review. Not legal advice. Not yet in force.**

This folder holds the drafts of SocialHub's [Imprint](imprint.md), [Terms of Use](terms-of-use.md), [Privacy Policy](privacy-policy.md) and [Community Guidelines](community-guidelines.md), the [data inventory](data-inventory.md) (internal), the [record of processing activities](ropa.md), the [GDPR compliance pass](gdpr-compliance.md), the [CSAM, logging and retention notes](csam-and-logging.md), and the operator documents of the minimal legal kit: [contact points for authorities and users](authorities.md), the [TCO removal-order runbook](tco-runbook.md), the [data-request and legal-hold policy](data-requests.md) and the [transparency report template](transparency-report.md). The Privacy Policy is for users: plain language, no table or field names. They were written from a review of the code base on 27 November 2026 and must be checked by a lawyer before use.

The in-app pages render these files with a small markdown renderer. Use only `#`, `##` and `###` headings, paragraphs, `-` bullet lists, **bold** and [links](https://example.org). Do not use tables, HTML or nested lists.

## Versions

- Terms of Use: `2027-01-01-draft` (1 Jan 2027: confirmed threats freeze the account at once; message requests need a plan. 7 Dec 2026: minimum age 16, confirmed by the consent checkbox; orders from authorities; the record of who decided; the DSA contact address. 30 Nov 2026: the strike rules, see below; strikes, profile photos)
- Privacy Policy: `2027-01-02-draft` (2 Jan 2027: what Brevo sees of our emails, see below. 1 Jan 2027: what is kept about a freeze. 7 Dec 2026: minimum age 16 without a birth date, the record of moderation decisions, requests from authorities and legal holds, the contact address for legal requests. 30 Nov 2026: rejected posts and strikes, see below; r4: chat reminders and browser push; r3: rewritten in plain language; posting, private close friends, moderation, reports, strikes, profile photo checks, Sightengine, known-CSAM matching; controller, chat storage, export and deletion, retention matching the data inventory, cookies, breaches, minimum age)
- Imprint: `2026-12-07-draft` (7 Dec 2026: DSA Art. 11/12 contact point; operator data from the OpenMates imprint; shown in the app; not part of the consent record)
- Community Guidelines: `2027-01-01-draft` (1 Jan 2027: confirmed threats freeze the account at once. r2, 30 Nov 2026: a single post rejected before publishing gives no strike, three within 7 days give one, threats of violence at once; reported violations are a strike with an email and in-app notice; strikes are private and shown in Settings; a third strike suspends until a person reviews it and never deletes the account. Shown in the app; not part of the consent record)
- 30 Nov 2026: the Terms of Use ("Strikes") and the Privacy Policy ("Rejected posts and strikes") describe the same strike rules. The meaning changed, so their consent versions are `2026-11-30-draft` in the web and Apple apps (`LEGAL_VERSIONS`, `LocalProfile.swift`): people who accepted an older version are asked again.

- 7 Dec 2026: the minimum age (16) and the legal kit changed the meaning of the Terms of Use and the Privacy Policy, so their consent versions are `2026-12-07-draft` in the web and Apple apps (`LEGAL_VERSIONS`, `LocalProfile.swift`): everyone is asked again, with the checkbox "I'm 16 or older and accept the Terms of Use and the Privacy Policy". No birth date is asked or stored.
- 1 Jan 2027: the freeze for threats and the plan for message requests changed the meaning of the Terms of Use and the Privacy Policy, so their consent versions are `2027-01-01-draft` in the web and Apple apps: everyone is asked again.

- 2 Jan 2027: the Privacy Policy says that Brevo can see opened emails and tapped links (owner decision). The meaning changed, so its consent version is `2027-01-02-draft` in the web and Apple apps; the Terms keep theirs. Everyone is asked once. A new layout of the page is no reason to change a version.
  The policy exists in English only. The same three sentences for a German version:
  - Keine Werbung, keine Analyse, keine Cookies und kein Tracking in der App oder auf der Website. Unser E-Mail-Anbieter kann sehen, wann eine E-Mail geöffnet wird, siehe „Wer uns hilft“.
  - **Brevo** (Frankreich) verschickt unsere E-Mails. Brevo bekommt deine E-Mail-Adresse und den Text der E-Mail. Die E-Mails enthalten ein winziges unsichtbares Bild, und ihre Links laufen über Brevo. So kann Brevo sehen, ob und wann eine E-Mail geöffnet oder ein Link angetippt wird und von welcher IP-Adresse. Wir weisen Brevo an, das ohne deine E-Mail-Adresse zu speichern. In SocialHub nutzen und speichern wir es nicht.
  - …: Es gibt keine Cookies und kein Tracking in der App oder auf der Website.

Each document states its version and last-updated date in its first lines. A version identifier is the date of the change, with `-draft` until the document is in force. Change the version whenever the meaning changes. A typo fix that changes no meaning can keep the version.

## Re-acceptance

The app stores the consent record locally on the device: the date of acceptance and the version of each document. It is not sent to the server.

When the app starts, it compares the stored versions with the current ones. If either version differs, or no record exists, the app shows the changed document and asks the person to accept it again before they continue. The new acceptance replaces the stored record.

Clearing the browser's site data or removing the app also removes the consent record, so the person is asked again.

## Operations (minimal legal kit, owner decision 7 Dec 2026)

Privacy first: comply with the law, collect only what is strictly needed, no proactive cooperation, no lawyer budget.

- **Moderator audit log**: every `socialhub-server moderation …` and `legal …` command needs a named operator (`--operator` or `SOCIALHUB_OPERATOR`) and writes an append-only row (who, what, ids, reason, when); decisions need a reason; reading report evidence and rejected media is logged. Kept at least one year, longer while the account is suspended or held. The person sees that a person decided and when, not who. See [authorities.md](authorities.md).
- **Legal hold**: only on a valid order, for named accounts (`legal hold-set`); retention and account deletion keep the account's existing data; nothing new is collected. See [data-requests.md](data-requests.md).
- **Contact point** (DSA Art. 11/12, TCO Art. 15): legal@example.org [Marco: confirm], English and German, in the Imprint and the Terms.
- **TCO removal orders** within one hour: [tco-runbook.md](tco-runbook.md), `legal removal-order`.
- **Data requests**: only with a valid court order, hand over only what exists, tell the person where allowed, record it: [data-requests.md](data-requests.md), `legal data-request`.
- **Yearly transparency report**: `legal transparency --year YYYY` and [transparency-report.md](transparency-report.md).
- **Minimum age 16**: the consent checkbox, no birth date, no extra step.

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
- Contact email and privacy email: the legal contact point is a placeholder (legal@example.org) in the Imprint, Terms, Privacy Policy and authorities.md; confirm the address and how it alerts you (one-hour TCO deadline).
- Whether a data protection officer is required.
- EU representative, if the controller is outside the EU.
- Hosting: Hetzner (Germany), own account, decided 18 Dec 2026 (see the [runbook](../runbooks/hetzner-migration.md)). Open: the signed Hetzner DPA, and the processor list in the privacy policy once the cutover has happened.
- Data processing agreements with Vercel, Brevo and Hetzner (the server host), and the transfer basis for Vercel (EU-US Data Privacy Framework or Standard Contractual Clauses).
- Maps and place search: keep calling OpenStreetMap tiles, Photon and Overpass straight from the browser (this sends IP address, typed search text and coordinates to those operators), proxy them through our server, or switch providers. The OpenStreetMap tile usage policy also needs checking for production use.
- Governing law, place of jurisdiction, and participation in consumer dispute resolution.
- Retention periods to confirm: server and reverse-proxy logs (planned 14 days; are IP addresses logged?), backups (planned 14 days), the key-release audit log, unused guest identities, pending connection requests, accepted connections after a guest leaves, and deleted accounts.
- Account deletion is in the app (Settings, "Delete account"); see gdpr-compliance.md "For Marco or a lawyer" for the remaining decisions.
- Guest file sending: the terms say files need an account, but the server currently accepts chat attachments from guests. Decide which is correct.
- Which features need an account or a paid plan.
- Moderation: what is kept for abuse reports, for how long, and who can access it. Reporting and appeals for EU Digital Services Act duties.
- Planned profile checks with external image and AI services: the provider, what is sent and the retention, before that feature launches.
- Apple App Attest, if enabled: what signals are kept.
- Push notifications: update the policy before system notifications launch.
