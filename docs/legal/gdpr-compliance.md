**DRAFT for legal review. Not legal advice.**

# GDPR compliance pass

Version: 2026-11-28-draft. Inputs: [data inventory](data-inventory.md), [record of processing](ropa.md), [privacy policy](privacy-policy.md), [export and deletion spec](../specs/privacy.md).

## Rights and how people use them

| Right | How | Where |
|---|---|---|
| Access (Art. 15) | "Export my data" in the settings menu: device data plus everything the server holds, decrypted on the device, with a plain list of the metadata the server keeps | Web, Apple; `GET /me/export` |
| Portability (Art. 20) | The same ZIP: `export.json` (documented schema `socialhub.export` v1) and the original media | Web, Apple |
| Rectification (Art. 16) | Edit profile, username, contacts, posts and settings in the app; email otherwise | App; contact@openmates.org |
| Erasure (Art. 17) | "Delete account" in the settings menu, guests and accounts; single posts, contacts and connections can be deleted on their own | Web, Apple; `POST /me/delete` |
| Restriction (Art. 18), objection (Art. 21) | By email; answered within one month (Art. 12(3)) | contact@openmates.org |
| Consent withdrawal | Location, camera, photos, NFC in the browser or OS settings | Device |
| Complaint (Art. 77) | Berlin data protection authority named in the policy [confirm] | Policy |
| Automated decisions (Art. 22) | No solely automated decisions with legal effect; automatic post checks can be reviewed by a person | Policy, Guidelines |

Identity checks for email requests: answer only from the account's address, or ask the person to use the in-app functions.

## Processors and agreements Marco needs

| Provider | Role | Status | Needed |
|---|---|---|---|
| Hetzner Online GmbH (Germany): Cloud VM, Object Storage (data and backup buckets) | Processor | Separate SocialHub account and Falkenstein VM confirmed 21 Dec 2026. The current backend is still on the dev host | Marco must sign Hetzner's standard Art. 28 DPA (AVV) in the new account before transferring user data and file the signed copy privately (date: _pending_); regions: Falkenstein and Nuremberg (Germany); objects are client-encrypted ciphertext and backups are `age`-encrypted, so the processor holds no readable content beyond the database the server itself can read (data inventory sections 2 to 3) |
| Brevo (Sendinblue SAS, France) | Processor, email | In use on staging | Accept Brevo's DPA |
| Vercel Inc. (USA) | Processor, static web hosting | In use (demo) | Vercel DPA (includes SCC; Vercel is DPF-certified) |
| TypeSafe AI "Jev" (USA), OpenRouter (USA) | Processors, moderation model | Off (`none`) | DPA + SCC/DPF before switching on; transfer impact assessment |
| Sightengine (France) [moderation branch] | Processor, nudity / AI-image / face checks | Off by default | DPA, confirm processing region |
| Microsoft PhotoDNA (USA), C3P Arachnid Shield (Canada) [branch] | CSAM matching | Applications pending | Their agreements; transfer basis (DPF/SCC for Microsoft, adequacy for Canada) |
| OpenStreetMap Foundation, komoot (Photon), FOSSGIS (Overpass) | Independent controllers, called from the browser | In use (web) | Decide: proxy through our server (recommended) or disclose (done in the policy) |
| Apple (MapKit, App Store, TestFlight) | Independent controller | In use | Disclosed |

## Data minimisation and retention fixes

Done in this change (see data-inventory.md "Findings"):

- Key-release log (with user agent): 90 days.
- Login throttles: removed one day after the last failure.
- Declined connection requests: 30 days. Unanswered ones: 90 days.
- Metadata rows of expired files: 30 days after expiry.
- Decided reports: one year. Evidence of open reports: one year.
- Delivered outbox events: one day.
- Container logs rotate by size.
- Guest and account self-deletion, with tombstones, peer removals and moderation holds bounded to 90 days.
- The deletion log holds counts only.

Open (recommendations):

| Finding | Fix | Effort |
|---|---|---|
| F1: chat messages kept 30 days, not deleted on delivery | 14 days, later per-device acknowledgements | small / medium |
| F4: Apple keeps contacts as plaintext JSON, included in backups | Contacts in the core journal; exclude from backup | medium (Apple chat) |
| F5: Apple decrypted feed media orphaned after relaunch | Clear `post-media` live files at launch | small |
| F7: guest identities never expire | Delete after 12 months without a sign-in | small |
| F13: deleted posts keep a row | Delete after 30 days unless replies need the placeholder | small |
| F14, F16, F17 (moderation branch): image checks, strikes, CSAM reports never cleaned | Retention jobs in that branch | small |
| F19: unsalted IP and email hashes in rate limits | HMAC with a server secret | small |
| F22: map and place search go straight to third parties; the contact form reverse-geocodes on open | Proxy; geocode only on user action | medium |
| F23: no backups | Nightly encrypted pg_dump, 14 days; deleted data is never restored | ops |

## Cookies and local storage (verified)

The web app sets no cookies and contains no analytics, advertising or tracking scripts (code search for analytics, Sentry, Plausible, PostHog, gtag, Matomo and beacons found nothing; fonts and the QR decoder are self-hosted). Everything in localStorage, sessionStorage and IndexedDB serves the requested service: keys, the encrypted journal, the local profile and consent record, display preferences and the demo data. That is strictly necessary storage under § 25(2) No. 2 TDDDG, so no consent banner is needed. The only third-party requests are map tiles and place search (see above), which are not storage on the device. The Apple app collects no tracking data (privacy manifest added).

## Children and minimum age

Owner decision 7 December 2026: the minimum age is 16 (the German age of digital consent, Art. 8 GDPR), with deletion when a younger user is found. The consent checkbox on web and Apple reads "I'm 16 or older and accept the Terms of Use and the Privacy Policy". No birth date is asked or stored and there is no extra step (data minimisation); the confirmation is part of the locally stored consent record (versions `2026-12-07-draft`).

## Data breach process (Art. 33 and 34)

1. Whoever notices it tells Marco at once (Discord and email). Note the time.
2. Contain: revoke credentials, rotate the Vault secrets and keys, block the access path, take the service offline if needed.
3. Assess within 24 hours: which data (the inventory says what is plaintext and what is end-to-end encrypted), how many people, the likely risk.
4. If there is a risk to people: report to the Berlin data protection authority within 72 hours of becoming aware (online form). Report partly if the facts are still unclear, and add to it later.
5. If the risk is high: tell the affected people without undue delay (email to accounts, an in-app notice for guests). Say what happened, the likely consequences, what we did, and what they can do.
6. Write it in the breach log (date, facts, effects, measures, whether reported), even when nothing had to be reported.

## DPIA notes (Art. 35)

A full DPIA is likely required: location data, social graph, minors possible, new technology, scale. Notes for it:

- **Social graph:** connections (who met whom) are plaintext on the server, because the server must route key packages and check "met in person". Close-friend status is hidden: an encrypted list plus same-size decoy packets. Peer names are end-to-end encrypted. The remaining risk is that an attacker with database access learns the graph.
  - Mitigations: no public graph, connections only after an in-person QR scan, deletion removes all edges.
  - Possible: store the graph as pseudonymous pair ids.
- **Location:**
  - Contact "where you met" and home addresses stay on the device or end-to-end encrypted.
  - Places (spaces) and public posts with a location are plaintext by design; posts offer city or country precision.
  - Map and place-search requests leave the browser to third parties (F22).
  - Mitigations: precision choice, permission prompts, proxy recommended.
- **Content moderation:**
  - Public content is checked by a US model (off now). Reports disclose one post's key.
  - Mitigations: off by default, only public or reported content, DPA/SCC before activation, human review, appeals.
- **Encryption metadata:**
  - The server sees who chats with whom and when, and message sizes.
  - Mitigations: 30-day retention (14 recommended), no IP logging.
- **Children:** no age verification. Mitigations: minimum age in the terms; the CSAM pipeline (branch); reporting.

## For Marco or a lawyer

1. Confirm the imprint: SocialHub is run by Marco Bartsch personally, at the OpenMates address and email. A VAT ID or register entry? A separate SocialHub contact or privacy address?
2. Data protection officer: none needed (fewer than 20 people processing)? Confirm.
3. Hosting is Hetzner (Germany, own account): sign the Hetzner DPA before the cutover; also sign the DPAs for Brevo and Vercel, and later TypeSafe/OpenRouter, Sightengine, PhotoDNA, C3P.
4. Chat retention: 30 days (now) or 14 days (recommended)?
5. Minimum age: 16 (recommended) or lower with parental consent? Add an age statement to the consent sheet?
6. Map and place search: proxy them (recommended) or keep direct calls with disclosure?
7. Guest identity expiry after 12 months without use: yes?
8. Moderation holds after deletion: is keeping a hash of the email for the rest of an active suspension (at most 90 days) acceptable?
9. Reports retention: one year after the decision. CSAM evidence: 365 days by default. Confirm with counsel, including German and EU reporting law.
10. Backups: set them up (encrypted, 14 days) and confirm the wording that deleted data is not restored.
11. The lead supervisory authority (Berlin) and the consumer dispute resolution statement in the imprint.
12. Whether the US moderation model may be used at all (transfer impact), or an EU alternative is preferred.
13. A full DPIA before public launch.
