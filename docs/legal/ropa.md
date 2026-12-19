**DRAFT for legal review. Not legal advice.**

# Record of processing activities (Art. 30 GDPR)

Version: 2026-11-28-draft. Source of truth for the data: [data inventory](data-inventory.md).

**Controller:** Marco Bartsch, Sorauer Str. 19, 10997 Berlin, Germany, contact@openmates.org ([Imprint](imprint.md)). Data protection officer: none designated [confirm, § 38 BDSG]. Representative: not needed (controller in the EU).

**Data subjects (all activities):** users with an account; guests (device identities without email); people whose details users store as contacts (only on the user's devices and end-to-end encrypted on the server; we cannot read them).

**General security measures (Art. 32):**
- End-to-end encryption (MLS chats, sealed records, audience keys for private posts).
- TLS in transit; bearer tokens stored only as SHA-256 hashes; authenticator secrets encrypted at rest.
- No request logging of IP addresses, user agents or accounts; rate limits and login throttling.
- Least-privilege operator access; nightly `age`-encrypted database backups to a separate bucket (14 days), key-only SSH and a firewall on the server.
- Recipients named "Server host" below are Hetzner Online GmbH (Germany; Falkenstein and Nuremberg) as processor once the hosting move is done; until then the OpenMates dev host. Art. 28 DPA with Hetzner to be concluded before the move (see [gdpr-compliance.md](gdpr-compliance.md)).

| # | Activity | Purpose | Categories of data | Legal basis | Recipients / processors | Third-country transfer | Retention |
|---|---|---|---|---|---|---|---|
| 1 | Accounts and sign-in | Create and secure accounts, sign in on devices | Email, username, public keys, encrypted key wrappers, passkey public keys, authenticator secret, session hashes, key-release log (incl. user agent ≤120 chars) | Art. 6(1)(b); key-release log and throttling Art. 6(1)(f) | Server host; email provider (Brevo) for codes | none (EU) | Account lifetime; codes 10 min; sessions 1 day; key-release log 90 days; throttling 1 day |
| 2 | Guest device identities | Use without an account | Random device id, public keys, daily usage counters | Art. 6(1)(b), counters 6(1)(f) | Server host | none | Until deleted in the app [expiry after 12 months proposed]; counters 1 day |
| 3 | Connections | Connect people met in person | Who is connected with whom, requests, rotating QR codes, encrypted peer cards | Art. 6(1)(b) | Server host | none | While connected; declined requests 30 days; pending 90 days; peer removals 90 days |
| 4 | Messaging | Deliver end-to-end encrypted chats | Encrypted message packets; metadata: sender, conversation, members, times, sizes | Art. 6(1)(b) | Server host | none | Messages 30 days after sending; chat files 7 days |
| 5 | Contact sync | Sync the user's encrypted contact book between own devices | Encrypted records, contact photos (encrypted), sizes, revisions | Art. 6(1)(b) | Server host | none | Until deleted; deletion markers 180 days |
| 6 | Posts, likes, follows, events, places | Publish content to an audience | Public: text, media, place, event details (readable); private: encrypted body and media, audience key versions; likes, follows, attendance, saves | Art. 6(1)(b) | Server host; other users per audience | none | Until deleted; media of deleted posts ~1 day |
| 7 | Moderation of public content | Enforce the Community Guidelines (DSA duties) | Public post, event and project text and images (checked when Post is pressed with Everyone; never profile pictures or backgrounds, public or private, or group photos, owner 19 Dec 2026); reports (reporter, reason, note, disclosed content); verdicts; [branch] strikes, restrictions, rejected posts | Art. 6(1)(f), Art. 6(1)(c) where the DSA applies | TypeSafe AI / OpenRouter (USA) [not active]; [branch] Sightengine (FR) | USA: SCC or DPF required before activation | Report content 90 days after decision; reports 1 year; rejected posts 90 days |
| 8 | Child safety (known CSAM matching) [branch, not active] | Detect and report known CSAM | Image hashes, matched images (encrypted evidence), account id | Art. 6(1)(c) and (f); national reporting law | Microsoft PhotoDNA (USA), C3P Arachnid Shield (Canada); authorities | USA/Canada: SCC/adequacy | As required by law (default 365 days) |
| 9 | Abuse prevention | Rate limits, proof-of-work, throttling, moderation holds after deletion | Hashed IP (guests, sign-up), account/device ids, hashed email | Art. 6(1)(f) | Server host (cache) | none | Counters ≤24 h; moderation holds ≤90 days |
| 10 | Data subject requests | Export, deletion, confirmation emails | Identity, the exported data (built on the device), deletion log (counts only), tombstone (random id) | Art. 6(1)(c) (Art. 12-20) | Email provider | none | Deletion log 1 year; tombstones 90 days |
| 11 | Web app delivery | Serve the web app's static files | IP address, request data | Art. 6(1)(f) | Vercel Inc. (USA) | USA: DPF/SCC | Per Vercel's logs [confirm] |
| 13 | Moderator audit log and legal operations | Accountability for moderation decisions and access to reported material (protects appeals, prevents insider misuse); comply with binding orders (preservation, data production, TCO removal) | Operator name, action, target ids, account id, reason text, order references; for a legal hold, a preserved copy of the held account's existing server data | Art. 6(1)(c) (DSA Art. 17, 20; TCO Art. 3, 6; the order), Art. 6(1)(f) | Server host; authorities only on a valid order | none | Audit rows at least 1 year, longer while the account is suspended or held; holds until the order ends (at most 1 year per order); transparency counts (numbers only) kept |
| 12 | Maps and place search (web) | Show maps, search places | IP, map area, search text, coordinates for "near me" | Art. 6(1)(b), location with consent (6(1)(a)) | OpenStreetMap tiles, Photon (komoot), Overpass (FOSSGIS): independent controllers, called from the browser [or proxy] | UK (adequacy), DE | Per provider |
