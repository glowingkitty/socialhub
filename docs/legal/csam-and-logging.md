**DRAFT for legal review. Not legal advice.** Research notes of 28 November 2026 for the owner
decisions on CSAM, logging and retention. Every point marked **[lawyer]** must be confirmed before
launch.

# CSAM handling, logging and retention: legal notes

## 1. Known child sexual abuse material (CSAM)

### What we do (implemented)

- Public post images and video frames, reported content and both profile images (the private one
  only at its upload check) are matched against known-CSAM hash lists (PhotoDNA, Arachnid Shield)
  **before** any other processing. Nothing goes to the AI-image or moderation services first.
- On a match the content is **blocked and deleted at once**:
  - a public post with its media objects;
  - a reported post with its media;
  - a profile image is never stored in the first place.
- **Nothing of the content is kept, not even encrypted** (the earlier "preserved encrypted as
  evidence" step was removed).
- The record kept for the report holds only:
  - the SHA-256 of each matched image;
  - the account id, the context (public post, profile image, report) and the reference id;
  - the matching provider and its match details;
  - the time and the report status.
- The account is suspended and the administrator is emailed ids only. The operator files the
  report and records the authority's reference (`socialhub-server moderation csam-reported`).
- A reported match record is deleted after its retention date (default 365 days after the match).
  A match not yet reported is never deleted automatically.

### Law

- **§ 184b StGB (Germany).** Distribution, acquisition and **possession** of child sexual abuse
  material are criminal offences. Under Abs. 5, acts that serve *exclusively* the lawful
  fulfilment of state tasks, agreements with state bodies, or official or professional duties
  are not covered. Whether keeping a copy "for a report" falls under Abs. 5 for a private platform
  is unclear in the commentary. The safe course, chosen here, is to keep no copy at all.
  [Source: gesetze-im-internet.de/stgb/__184b.html] **[lawyer]**
- **Art. 18 DSA (EU, since 17 Feb 2024, all hosting providers regardless of size).** A provider
  that becomes aware of information giving rise to a suspicion of a criminal offence involving a
  threat to the life or safety of a person must promptly inform the law enforcement or judicial
  authorities.
  - In Germany the BKA receives these reports through its "Digitale Eingangsstelle".
  - The BKA's FAQ says that transmitting image or video files to German law enforcement by an
    obliged hosting provider is **not** an offence (§ 184b Abs. 5), and asks for "erforderliche
    Angaben zum Sachverhalt" and "etwaige digitale Beweismittel".
  - Whether every CSAM match crosses the "threat to life or safety" threshold is disputed. Reporting
    every match is the safe course. [Source: BKA, FAQ DSA, bka.de]
  - **Conflict to resolve with a lawyer:** the BKA would like the files, but we delete them at once
    and can only give hashes, metadata and the account. Options:
    - (a) report immediately at match time while the bytes are still in memory, through an
      automated BKA channel (none exists for small providers as far as we know);
    - (b) report hashes and metadata only, which is what we do now. **[lawyer]**
- **US (18 U.S.C. § 2258A, NCMEC).** This applies to providers subject to US jurisdiction. SocialHub
  is German, so it applies only if a US entity runs the service. PhotoDNA's terms may require NCMEC
  reports. **[lawyer]**
- **EU interim regulation 2021/1232** (voluntary detection by number-independent communication
  services).
  - It lapsed on 3 April 2026 after Parliament rejected the extension. A Council-level reinstatement
    followed in July 2026; its scope and end date (possibly 3 April 2028) are not settled in the
    sources we found.
  - It concerns *private communications* (chats). We do **not** scan chats or encrypted posts, only
    public posts and content people report or upload as profile images, so we do not rely on it.
    **[lawyer: confirm]**
  - The proposed permanent CSA Regulation ("chat control") is not adopted.
- **GDPR.** The match record is processed for a legal obligation (Art. 6(1)(c) with Art. 18 DSA)
  and our legitimate interest in protecting children (Art. 6(1)(f)). Retention is set to 365 days
  after the report. **[lawyer: confirm the period, or shorter once the authority confirms receipt]**

Change from the earlier pipeline (chat 00794807): `SOCIALHUB_EVIDENCE_KEY` and the `evidence-*`
objects are gone; `csam_reports.objects` is always 0; tests check that no `evidence-*` object exists.

### Temporary staging and TestFlight exception (7 December 2026)

Staging enables `SOCIALHUB_BETA_PUBLIC_MEDIA_WITHOUT_CSAM` by default, including for TestFlight
clients using that server. Other deployments default to false. With the flag enabled and no
hash provider configured, a public image or video post can publish only when Jev passes the
guidelines and media safety checks. Sightengine still labels AI-generated media through its
existing retry queue. Reports, profile photos and other publication types use their existing
rules. A configured hash provider immediately disables the exception on the restarted server,
including during a provider outage.

The publication transaction records the post ID, a digest of its media manifest and the
publication time. The worker emails the admin a batched list of IDs and retries failed sends.
The release log and email contain no images, text or decryption keys. The worker starts the
hash rechecks once a provider is configured, retries provider failures, and records the result.
Deleted or superseded versions whose media is no longer available are recorded as superseded.
A confirmed match follows the existing suspension, deletion and reporting procedure. Review
the exception with counsel before expanding beta access. **[lawyer]**

## 2. What the law requires us to log

**Short answer: nothing that we do not already keep. No law requires a platform like SocialHub to
log IP addresses, sign-ups or log-ins.**

- **Telecommunications data retention (Vorratsdatenspeicherung).**
  - The old §§ 175 ff. TKG obligation has not been applied since the CJEU's SpaceNet ruling
    (C‑793/19, 20 Sep 2022).
  - The government's new bill (Drucksache 21/6581, cabinet 22 Apr 2026, first reading 24 Jun 2026,
    committee hearing 7 Oct 2026) would oblige **internet access providers** to keep customers' IP
    address assignments for three months (new § 177 TKG). It was not passed when we checked.
  - It addresses access providers (who assign IPs), not hosting or social platforms.
  - Sources: bundestag.de (Textarchiv 2026 kw26; hib), bmjv.de press release 22 Apr 2026.
  - **[lawyer: re-check when the law passes; if it ever covers "number-independent" services,
    revisit]**
- **TDDDG / DDG.** They contain duties to *hand over* existing data on request (Bestandsdaten), not
  to collect or keep data. We disclose only what we have.
- **DSA.**
  - Duties on records: statements of reasons for moderation decisions (Art. 17); the internal
    complaint system for at least six months after a decision (Art. 20); notice handling (Art. 16);
    and, for online platforms, submitting statements of reasons to the Commission's transparency
    database (Art. 24(5)).
  - Micro and small enterprises are exempt from most of Section 3, but not from Art. 24(3).
    **[lawyer: which duties apply to SocialHub's size]**
  - Transparency reports need counts, not personal logs.
- **GDPR.** Accountability (Art. 5(2)) and security (Art. 32) justify minimal security logs, but
  require minimisation.

### What we log, and nothing else

| Log | Why | Retention |
|---|---|---|
| Key releases to new devices (method, outcome, time, **platform label** such as `ios`, no user agent) | Security; shown to the user | 90 days |
| Moderation decisions, reports, strikes, CSAM match records | DSA Art. 16, 17, 18, 20 | 6 months after the decision (reports, strikes 90 days after they end), CSAM 365 days after reporting |
| Deletion log (counts only, no ids) | GDPR Art. 5(2) accountability | 1 year |
| Server error lines (no personal data) | Operation | Container log rotation (3 × 10 MB) |
| Not logged | IP addresses, user agents, sign-ups, log-ins, requests | — |

Rate-limit counters keyed by a keyed hash of IP or email last at most 24 hours in memory (cache).
They are not logs.

## 3. Inactive guest identities

GDPR Art. 5(1)(e) (storage limitation) sets no fixed period. The period must be no longer than
necessary for the purpose. A guest identity is needed so the device can reconnect, chat and keep its
connections.

- Three months (90 days) without the device connecting is the shortest value in Marco's range.
- It is long enough for normal use: a device that opens the app at least once a quarter keeps its
  identity, because every connection refreshes it.
- No German rule requires longer.
- Guests are told once when their identity is created on the server, and in the privacy policy.
- **[lawyer: confirm 90 days]**

## 4. Reports and strikes

- **DSA Art. 20(1):** users can complain about a moderation decision "for a period of at least six
  months following the decision".
  - We keep decided reports and their evidence for **six months after the decision** (183 days),
    then delete them.
  - Evidence of reports still undecided after six months is erased.
  - Nothing in German or EU law we found requires a year. **[lawyer: confirm]**
- **Strikes:** deleted 90 days after they expire or are revoked (owner decision). Suspensions and
  posting pauses are deleted 90 days after they end.
- **Deleted reported posts:**
  - Deleting a post normally removes it, its comments, likes and media at once.
  - A post with an open report is hidden and kept until the report is decided, then removed.
  - When an account is deleted, an open report keeps a copy of the reported post's content (its
    encrypted body and header) until the report's own retention ends.

## Sources

- [Bundestag: Einführung einer IP-Adressspeicherung beraten (2026, kw26)](https://www.bundestag.de/dokumente/textarchiv/2026/kw26-de-ip-adressen-1191866)
- [Bundestag hib: Gesetzentwurf zur Einführung einer IP-Adressspeicherung](https://www.bundestag.de/presse/hib/kurzmeldungen-1191052)
- [Drucksache 21/6581](https://dserver.bundestag.de/btd/21/065/2106581.pdf)
- [BMJV press release 22 Apr 2026](https://www.bmjv.de/SharedDocs/Pressemitteilungen/DE/2026/0422_Gesetzentwurf_Vorsorgliche_Sicherung_von_IP-Adressen.html)
- [Bundestag hearing, Rechtsausschuss (Oct 2026)](https://www.bundestag.de/ausschuesse/recht-verbraucherschutz/sitzungen/1216984-1216984)
- [§ 184b StGB](https://www.gesetze-im-internet.de/stgb/__184b.html)
- [BKA FAQ on Art. 18 DSA](https://www.bka.de/DE/DasBKA/OrganisationAufbau/Fachabteilungen/ZentralerInformationsUndFahndungsdienst/Digitale_Eingangsstelle/FAQ/faq_dsa_node.html)
- [EDPS on extending the interim CSAM rules (2026)](https://www.edps.europa.eu/press-publications/press-news/press-releases/2026/extension-interim-rules-combat-child-sexual-abuse-online-must-address-shortcomings-and-prevent-indiscriminate-scanning_en)
- [Regulation to Prevent and Combat Child Sexual Abuse (Wikipedia, status)](https://en.wikipedia.org/wiki/Regulation_to_Prevent_and_Combat_Child_Sexual_Abuse)
