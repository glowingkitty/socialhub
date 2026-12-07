# CSAM detection: what Marco needs to submit

Status, 7 December 2026. Staging uses the Shield hash-only interface for public media.
See [CSAM handling](../legal/csam-and-logging.md) for scope, reporting and retention.

## Shield credentials and checks

- Put the API username and password in Vault with
  [the staging secrets CLI](../specs/staging-deploy.md#enter-arachnid-credentials).
- The staging Compose default is `SOCIALHUB_CSAM={"hash_providers":["arachnid"]}`.
- The adapter sends one batch of base64 PDQ hashes to the [documented endpoint](https://shield.projectarachnid.com/docs/)
  with HTTP Basic authentication. It handles service failures as pending checks.
- Video sampling is local to the Linux server and uses FFmpeg with no network inputs. The
  sampler checks videos up to 300 MiB and the supported three-minute length. Videos it cannot
  sample remain pending.
- PhotoDNA is disabled. A future adapter must use locally computed hashes before it can be enabled.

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
2. Nothing of the content is stored: uploaded media are deleted at once. Only the matched rendition fingerprint,
   classification, account, context and time are kept (`csam_reports`, kept `report_days`, default 365).
3. The account is suspended until a person decides.
4. Marco gets an urgent email with ids only (no content): report id, account, context.
5. A person files the report (BKA; NCMEC once registered) and records it:
   `socialhub-server moderation csam-reported <id> --reference <authority reference>`.
   `socialhub-server moderation csam-reports` lists all cases.
