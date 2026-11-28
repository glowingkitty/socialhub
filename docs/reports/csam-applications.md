# CSAM detection: what Marco needs to submit

Status: 28 Nov 2026. Marco approved the recommendation in
[moderation-and-csam.md](moderation-and-csam.md): hash matching with Microsoft PhotoDNA and
Arachnid Shield, Google's Content Safety API only to prioritise review. The code is built with
a provider interface and tested with mocks (`crates/socialhub-server/src/csam.rs`,
[profile-images.md](../specs/profile-images.md)). **No real provider is active until these
applications are approved.** Legal points need a lawyer's check.

## 1. Microsoft PhotoDNA Cloud Service (hash matching, images)

- Where: https://www.microsoft.com/en-us/photodna/cloudservice → "Apply".
- Who applies: the legal entity operating SocialHub (Marco's company), with a named contact.
- What to state: an online service hosting user-generated images (public posts, profile photos,
  reported content of end-to-end encrypted posts); expected volume (a few thousand images per
  month at launch); that matches are blocked, preserved and reported (NCMEC voluntary
  registration, BKA in Germany); EU-based operation.
- After approval: an Azure subscription key and the endpoint. Put them in Vault
  `kv/socialhub/staging` as `photodna_key` (and later production), then set
  `SOCIALHUB_CSAM={"hash_providers":["photodna","arachnid"],"classifier":"google"}`.
- Test: only Microsoft's documented test images/hashes for the Match endpoint.

## 2. Arachnid Shield (Canadian Centre for Child Protection)

- Where: https://projectarachnid.ca/en/api/accounts/register/ (request an account and test access).
- What to state: the same service description; that SocialHub scans public and reported images and
  profile photos at upload; contact for incident follow-up.
- After approval: API user and token → Vault `arachnid_user`, `arachnid_token`.
- Test: Arachnid's test endpoint/test media only.

## 3. Google Content Safety API (classifier, review priority only)

- Where: https://protectingchildren.google/tools-for-partners/ → interest form.
- Note: Google decides eligibility; it never blocks content in SocialHub, it only orders the human
  review queue. If not approved, review order stays by time.
- After approval: key → Vault `google_csai_key`. (The client call is written once the API terms
  and endpoint are shared with an approved partner.)

## 4. Reporting and legal set-up

- **NCMEC CyberTipline**: SocialHub is not a US provider, so 18 U.S.C. § 2258A does not bind it;
  the recommendation is voluntary registration. Contact NCMEC's ESP team (espteam@ncmec.org).
- **Germany**: agree a reporting channel with the Bundeskriminalamt (BKA, online report form or a
  named contact); DSA Art. 18 requires notifying authorities of threats to life or safety.
  Advice contacts: jugendschutz.net, eco Beschwerdestelle.
- **No stored evidence** (owner decision 28 Nov 2026): matched content is never stored, not even
  encrypted. Reports to the authority carry the hashes, account and time metadata; the authority
  obtains content through its own legal process. Ask the lawyer whether German or EU law requires
  preserving more for a report.
- **People**: name who may handle a case (§ 184b Abs. 5 StGB: only within professional duties),
  train them, and keep access logs. SocialHub's tools never display matched content.
- **Legal review** of the handling policy, the privacy policy and the terms (about €2–5k estimate).

## What happens on a match (implemented)

1. The post, report or profile image is blocked; nothing is published or saved as normal content.
2. Nothing of the content is stored: uploaded media are deleted at once. Only the image hashes,
   account, context and time are kept (`csam_reports`, kept `report_days`, default 365).
3. The account is suspended until a person decides.
4. Marco gets an urgent email with ids only (no content): report id, account, context.
5. A person files the report (BKA; NCMEC once registered) and records it:
   `socialhub-server moderation csam-reported <id> --reference <authority reference>`.
   `socialhub-server moderation csam-reports` lists all cases.
