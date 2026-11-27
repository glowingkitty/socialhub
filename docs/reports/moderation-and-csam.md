# Moderation and CSAM detection: decision report

Status: research only, no implementation. Sources accessed 2026-11-27. This is not legal
advice; the legal points in sections 3 and 6 should be checked by a German media/criminal-law
lawyer before launch.

Scope recap: public posts are plaintext and are moderated automatically (text, images, video
keyframes) before publishing. "Met" and "close friends" posts are end-to-end encrypted and are
never scanned. When a user reports such a post, the reporter's client sends the decrypted
reported content to the server, where it is checked and queued for human review. An LLM-based
model handles general policy moderation.

Ground rule for all work in this area: nobody on the team ever obtains, keeps or uses real
abuse material. Integration tests use only the providers' official test hashes, test images
or test endpoints (for example the `test` hash set that Hive documents for Thorn's test content).

---

## 1. Can a general LLM/VLM moderation model do CSAM detection?

Short answer: no, not as the CSAM control. General-purpose model providers forbid CSAM in their
usage policies, do not certify their general models for CSAM detection, and point to dedicated
hash matching and dedicated classifiers instead.

| Provider | What the terms say | Consequence |
|---|---|---|
| OpenAI | Usage policies prohibit CSAM, AI-generated or not, and say apparent CSAM is reported to NCMEC ([usage policies](https://openai.com/policies/usage-policies/)). The developer guide says the general `omni-moderation-latest` model's `sexual/minors` category covers **text only**, and recommends perceptual hash matching (PhotoDNA plus an NCMEC or IWF hash list) for visual media ([CSAM guidance](https://developers.openai.com/api/docs/guides/csam-guidance)). A separate, approval-only, free **CSAM Image Classifier** (`omni-moderation-csam-latest`, images only) exists; known CSAM must not be submitted to it and it does not report for you ([CSAM classifier](https://developers.openai.com/api/docs/guides/csam-classifier)). | The general model is not a CSAM detector. The dedicated classifier is a separate programme with its own approval. |
| Anthropic | The Acceptable Use Policy prohibits creating, distributing or facilitating CSAM and says Anthropic reports detected CSAM to authorities ([AUP](https://www.anthropic.com/legal/aup)). Content moderation is allowed as a use case, but there is no CSAM detection offering. | Usable for general policy moderation of text; not for CSAM. |
| Typical pattern (Google, AWS, Mistral, open-weight hosts) | Same pattern: CSAM is prohibited input/output, and the provider may report it. No general model is offered as a CSAM detector. | Treat any general model as "may flag sexual content", never as the CSAM control. |

Practical rules that follow:

- Run the CSAM hash check **before** any image goes to the LLM/VLM. A hash match never goes to
  the general model: it is blocked, quarantined and enters the CSAM runbook (section 6).
- The general model may still flag "sexual content, possibly involving a minor" on text or
  images. Such a flag routes to the restricted CSAM review queue, not the normal queue. It is a
  signal, not a determination.
- Never send suspected CSAM to a provider "for a second opinion"; that is distribution and
  breaches every provider's terms.

### OpenMates moderation model terms

Model: **Jev 1.14** by TypeSafe AI, Inc., a bounded decision model (typed choices and scores, not
free text). It is reachable directly (`api.typesafe.ai/v1/systemone`) or through OpenRouter as
`typesafe/jev-1.14`. Input: text plus experimental image input. Price: USD 0.042 per 1M input
tokens, output free ([OpenRouter model page](https://openrouter.ai/typesafe/jev-1.14)).

| Question | TypeSafe (direct) | Via OpenRouter |
|---|---|---|
| Is CSAM detection permitted or supported? | **No explicit clause either way.** The AUP forbids creating, sharing or promoting CSAM and sexualised content involving minors (2.1, 2.2) and forbids processing illegal content (1.2). It does not mention moderation, classification or CSAM detection as a use case ([AUP](https://typesafe.ai/legal/acceptable-use-policy)). The Terms of Use say nothing on CSAM, minors or high-risk use ([terms](https://typesafe.ai/legal/terms)). | **No clause supports it.** OpenRouter forbids uploading files you know or should know contain CSAM (s. 7, 6.9), screens inputs for known CSAM itself (6.7) and keeps its NCMEC duty under 2258A. Model terms also apply (5.1, 5.8) ([terms](https://openrouter.ai/terms)). |
| Reporting | TypeSafe may report suspected illegal activity to law enforcement and disclose related information (AUP s. 4). | OpenRouter may report uploads to authorities and reports apparent CSAM to NCMEC. |
| Training on inputs | Not used to train or fine-tune ([privacy policy](https://typesafe.ai/legal/privacy-policy)). | Depends on provider; OpenRouter does not store inputs unless prompt logging is on (6.5). |
| Retention | "As long as reasonably needed"; no fixed period. Zero data retention is enterprise-only (per coordinator; not in the public policy). | Not stored after categorisation unless logging is opted in. |
| Location / transfers | Hosted in the US; the privacy policy names no SCCs, no DPA link, no GDPR role. Terms say the site is intended for US visitors; Delaware law. | Jev is **not** available through OpenRouter's EU in-region routing (model page). |

Conclusion for SocialHub:

- Jev is fine as the **general policy** moderator for text and for images that already passed the
  CSAM hash check. It is not a CSAM control, and neither TypeSafe nor OpenRouter offers it as one.
- OpenMates uses Jev image labels such as "minor" + "nudity" as a block heuristic. That is a
  **classifier signal**, not hash-based CSAM detection: it can miss known material and gives
  false positives (age estimation). In SocialHub this signal should block publishing and route
  to the restricted CSAM queue, but it does not replace hash matching and is not by itself
  grounds for an authority report.
- Ordering matters for the terms too: run hash matching first, so known CSAM is never sent to
  Jev or OpenRouter (which would be "uploading CSAM" under OpenRouter s. 7 and "processing
  illegal content" under TypeSafe AUP 1.2). A residual risk remains for novel material; that is
  normal for any moderation model, and should be stated in the DPA discussion.
- Before launch: ask TypeSafe for a DPA with SCCs, the zero-data-retention terms, and written
  confirmation that moderation use including minor-safety labels is in scope. Prefer the direct
  API over OpenRouter, to have one processor instead of two.

---

## 2. Dedicated CSAM detection options

### Comparison

| Option | Method | Media | Access / eligibility | Cost | Processing and privacy | Integration effort |
|---|---|---|---|---|---|---|
| **Microsoft PhotoDNA Cloud Service** | Perceptual hash matching against known CSAM | Images only; video "being explored" ([FAQ](https://www.microsoft.com/en-us/photodna/faq)) | Online application, case-by-case vetting by a third party; for online service providers hosting user content; access can be suspended ([Cloud Service](https://www.microsoft.com/en-us/photodna/cloudservice)) | Free up to a monthly transaction limit; higher volume billed as Azure Content Moderator transactions ([terms](https://www.microsoft.com/en-us/photodna/termsofuse)) | REST API on Azure; images are hashed at once and "not stored at any time" (FAQ). Region is not stated. Microsoft may send NCMEC aggregate match counts. Note: Azure Content Moderator retires on 15 March 2027 ([Microsoft Learn](https://learn.microsoft.com/en-us/azure/ai-services/content-moderator/overview)); ask how high-volume billing continues. | Low: one REST call per image or keyframe. |
| **Thorn Safer** (Safer Match + Safer Predict) | Match: perceptual hashing against known CSAM ([Safer Match](https://www.thorn.org/blog/safer-match/)). Predict: classifiers for novel CSAM and child-exploitation text ([Safer Predict](https://www.thorn.org/blog/introducing-safer-predict-using-the-power-of-ai-to-detect-child-sexual-abuse-and-exploitation-online)) | Images, video, text (Predict) | Sales contact / business development; MNDA ([Trust Center](https://trust.thorn.org)); also on AWS Marketplace | No list price. Third-party estimate: median about USD 50,000/year, range up to about 90,000 ([Vendr](https://vendr.com/marketplace/thorn)) | Self-hosted option ("share limited data") or hosted API ([safer.io](https://safer.io/)). No public EU hosting or residency statement found; ask. | Medium (self-hosted parts) to low (API). |
| **Google Content Safety API** (+ CSAI Match) | Classifier that scores unseen images/videos for review priority; CSAI Match is video fingerprint matching ([tools for partners](https://protectingchildren.google/tools-for-partners/)) | Images and video (classifier); video (CSAI Match) | Interest form, subject to approval; industry and NGOs | Free for qualifying partners | Google processing; region and retention not published on the page; ask in the application. | Low to medium. Gives priority scores, not verdicts; humans decide. |
| **Cloudflare CSAM Scanning Tool** | Fuzzy hash matching against NCMEC-sourced lists ([docs](https://developers.cloudflare.com/cache/reference/csam-scanning/)) | Images served through Cloudflare cache | Any Cloudflare customer; since Sept 2025 no own NCMEC credentials needed, Cloudflare files third-party reports to NCMEC, which opened it to non-US companies ([blog](https://blog.cloudflare.com/a-simpler-path-to-a-safer-internet-an-update-to-our-csam-scanning-tool/), [INHOPE](https://inhope.org/articles/cloudflare-simplifying-the-fight-against-csam)) | Free | Only scans content **served via Cloudflare's cache**, after publication. Daily email of matches; Cloudflare blocks serving. | Very low, but it is post-publication and only covers cached public media. Useful as a backstop, not as the pre-publish check. |
| **Hive CSAM Detection** (Thorn partnership) | Combined API: Thorn hash matching first, then Thorn classifier for non-matches; separate CSE text classifier ([Hive docs](https://docs.thehive.ai/docs/csam-detection-combined-api), [Hive](https://thehive.ai/apis/csam-detection)) | Images (jpg/png/gif/webp), video (mp4/mov), text (English, Spanish) | Enterprise customers only; contact Hive | Not published; enterprise contract | Classifier keeps embeddings and deletes the original media (docs). US company; no EU region statement found; ask for DPA/SCCs. Offers a `test` hash set for Thorn test content. | Low: one API, hash + classifier in one call. |
| **AWS Rekognition** | General moderation labels (Explicit Nudity, Suggestive, Violence, Visually Disturbing, ...) ([docs](https://docs.aws.amazon.com/rekognition/latest/dg/moderation.html)) | Images, video | Self-service | Pay per image | EU regions available | **No CSAM detection and no known-CSAM hash matching.** Confirmed: no CSAM or minor-specific label in the taxonomy. Not an option for this purpose. |
| **Arachnid Shield** (Canadian Centre for Child Protection, C3P) | Hash matching against Project Arachnid's verified known CSAM / harmful-abusive images ([Project Arachnid](https://projectarachnid.ca/)) | Images and video (per C3P hashing) | Account request; legitimate business purpose judged by C3P; test/demo version available ([register](https://projectarachnid.ca/en/api/accounts/register/)) | Advertised as "no cost tool for industry" | Canada (C3P is a charity); check transfer basis and retention in the agreement. | Low: REST API. |
| **IWF hash list** (UK, INHOPE member) | Hash list (MD5 + PhotoDNA hashes) to use with your own matcher | Images (and video hashes) | IWF membership application ([how to join](https://iwf.org.uk/membership/how-to-join)) | Membership fee, tiered by company size; no public figure found | You run matching yourself, so no content leaves your servers. | Medium to high: needs a licensed PhotoDNA (or similar) implementation locally. Better later. |

Notes:

- **INHOPE** is the network of national hotlines (in Germany: eco Beschwerdestelle, FSM,
  jugendschutz.net). It is a reporting channel, not a hash-matching API for platforms.
- **EU option in future**: the proposed CSA Regulation would create an EU Centre that maintains
  indicator databases (section 3). Until it exists there is no EU-run hash API for platforms.
- Video: none of the free image services hash video natively. Hash the same keyframes that the
  general moderation already extracts; add a native video matcher (Safer, Hive, CSAI Match) only
  when video volume justifies it.

---

## 3. Reporting and legal obligations

### US: NCMEC CyberTipline

- [18 U.S.C. 2258A](https://www.law.cornell.edu/uscode/text/18/2258A) obliges **US providers** to
  report apparent CSAM they become aware of to NCMEC and to preserve the report contents (the
  2024 REPORT Act extended preservation to one year). It does not oblige a German provider with
  no US establishment.
- Non-US providers may register voluntarily: 23% of the 2,000+ registered reporters are non-US
  ([NCMEC data](https://www.missingkids.org/cybertiplinedata)). Registration is by contacting
  NCMEC's ESP team. PhotoDNA and Cloudflare can submit reports to NCMEC on your behalf; NCMEC
  forwards reports concerning Germany to the BKA.
- Recommendation: register as a voluntary reporter once a hash provider is in place, because most
  hash lists are NCMEC-derived and NCMEC routes reports to the right national police. This does
  not replace German or DSA duties.

### EU: interim ePrivacy derogation (Regulation (EU) 2021/1232)

- The derogation lets providers of number-independent interpersonal communication services
  (messaging) **voluntarily** detect CSAM despite ePrivacy confidentiality rules. After the 2024
  extension it ran to 3 April 2026. The Commission proposed a further extension to 3 April 2028
  ([COM(2025) 797](https://eur-lex.europa.eu/legal-content/EN/TXT/?uri=CELEX%3A52025PC0797);
  [EDPS Opinion 7/2026](https://www.edps.europa.eu/data-protection/our-work/publications/opinions/2026-02-16-edps-opinion-72026-regulation-extending-application-regulation-eu-20211232_en)).
- Trackers report that the extension was adopted as **Regulation (EU) 2026/1881**, in force since
  31 July 2026 and applying until 3 April 2028, after a gap from 4 April 2026
  ([Digital Policy Alert](https://digitalpolicyalert.org/event/42703-regulation-extending-the-eprivacy-derogation-for-child-sexual-abuse-detection-entered-into-force-regulation-no-20261881);
  [Breyer](https://www.patrick-breyer.de/en/posts/chat-control/)). I could not open the
  Official Journal entry; confirm on EUR-Lex (`eli/reg/2026/1881`) before relying on it.
- Relevance to SocialHub: low. Public posts are hosting, not private communications, so scanning
  them rests on GDPR (Art. 6(1)(f) legitimate interest, plus DSA duties), not on the derogation.
  E2E posts are not scanned. Reported content is disclosed by a participant who chose to report,
  not intercepted. SocialHub does not need the derogation for the planned design. It would only
  matter if anyone proposed scanning private posts or messages, which this report advises
  against (section 4).

### EU: proposed CSA Regulation ("chat control")

- Proposal [2022/0155(COD)](https://oeil.secure.europarl.europa.eu/oeil/popups/ficheprocedure.do?reference=2022/0155(COD)).
  Parliament's mandate (Nov 2023): no blanket scanning of private communications, protection of
  E2EE. Council's mandate (Nov 2025): no mandatory detection orders, but permanent voluntary
  scanning plus risk assessment and mitigation duties.
- Trilogues: six rounds from Dec 2025 to 29 Sep 2026 without agreement on private-message
  scanning; a reported preliminary understanding on publicly accessible content; a seventh,
  possibly final, trilogue is set for 8 Dec 2026 ([Breyer timeline](https://www.patrick-breyer.de/en/posts/chat-control/)).
  Status as of 2026-11-27: **not adopted**.
- What to expect if adopted (both mandates): risk assessment and mitigation duties for hosting
  and communication services, an EU Centre with indicator databases and a central reporting
  channel, and a long transition period. Design choices that are safe either way: document a
  risk assessment now, keep hash matching on public content, keep E2EE content out of scanning.
  Re-check after 8 Dec 2026.

### EU: Digital Services Act (DSA)

SocialHub is a hosting service and an online platform. Micro and small enterprises are exempt
from most platform-only duties (Art. 19), but **not** from the hosting duties:

| Article | Duty | Applies at launch? |
|---|---|---|
| Art. 11, 12 | Points of contact for authorities and users | Yes |
| Art. 14 | Terms of service explain moderation, including automated tools and human review | Yes |
| Art. 16 | Notice-and-action: easy electronic notices of illegal content, confirmation of receipt, timely and diligent decision, tell the notifier the outcome | Yes. The in-app report flow is the Art. 16 mechanism; also provide a web form for non-users. |
| Art. 17 | Statement of reasons to the affected user when content is removed or restricted | Yes (some exceptions where informing would hinder an investigation; CSAM is often such a case: decide with legal advice). |
| Art. 18 | **Promptly inform law enforcement or judicial authorities** of the Member State(s) concerned when aware of information suggesting a criminal offence threatening life or safety; if unclear, the authority of the state of establishment or Europol | Yes. Child sexual abuse is the standard example (Recital 56). For Germany the BKA is the recipient. |
| Art. 20–28 | Internal complaints, trusted flaggers, etc. | Mostly exempt for micro/small, but an appeal path is good practice. |

Source: [Regulation (EU) 2022/2065](https://eur-lex.europa.eu/eli/reg/2022/2065/oj). In
Germany the Digital Services Coordinator is the Bundesnetzagentur under the Digitale-Dienste-Gesetz
(DDG), which replaced the NetzDG in May 2024; the old NetzDG BKA reporting duty no longer applies
on its own.

### Germany: StGB § 184b and moderator handling

- [§ 184b StGB](https://www.gesetze-im-internet.de/stgb/__184b.html) criminalises distribution,
  acquisition and possession of child sexual abuse content. Since 28 June 2024 the minimum
  penalties are six months (Abs. 1) and three months for acquisition/possession (Abs. 3), so
  prosecutors again have discretion in borderline cases
  ([Bundestag](https://www.bundestag.de/documents/textarchiv/2024/kw20-de-kinderpornografie-1002718)).
- **Abs. 5** exempts acts that serve *exclusively* the lawful performance of state tasks, tasks
  under agreements with a competent state body, or *official or professional duties*. Moderation
  and reporting by staff whose job it is falls under this, but only for what is necessary.
- Practical rules derived from that:
  - Only named, trained reviewers with a written role description handle the restricted queue.
  - No downloads, no screenshots, no forwarding by chat or email; view only in the review tool.
  - Do not keep the material longer than needed to report and preserve it on request; log every
    access.
  - Hash matches against verified lists do not need a human to look at the image before
    blocking and reporting. Viewing is only needed for classifier hits and user reports.
  - Reviewer welfare: limits on exposure, blurred/greyscale previews by default, opt-out, support.
- Reporting channels in Germany:
  - **BKA** (police) for Art. 18 DSA notifications and criminal reports; this is the binding route.
  - **jugendschutz.net**, **eco Beschwerdestelle** and **FSM Beschwerdestelle** are hotlines
    (INHOPE members) that assess and forward reports and get content removed elsewhere
    ([INHOPE](https://inhope.org/)). Useful for content hosted by others and for advice; they do
    not replace the BKA report for content on SocialHub.
  - Consider FSM membership later for youth-protection guidance (JMStV); not required at launch.

### Retention of reports

- No German or DSA rule sets a fixed preservation period for platforms; GDPR storage limitation
  applies. US providers must preserve for one year (2258A as amended), and Cloudflare's guidance
  also cites one year.
- Proposed policy: keep the report record (hashes, IDs, timestamps, decision, report reference)
  for 1 year after the case closes; keep the content itself only encrypted, access-restricted,
  until the authority confirms receipt or asks for preservation, at most 90 days unless an
  authority asks for longer; delete the account's content but keep the evidence package if an
  investigation is open. Confirm the periods with a lawyer.

---

## 4. Fit with end-to-end encryption

| Content | Scanned? | By what | Who sees plaintext |
|---|---|---|---|
| Public posts (text, images, video keyframes) | Yes, before publishing | CSAM hash match, then general moderation model | Server, providers (hash provider gets image or hash; LLM provider gets text/images that passed the hash check), human reviewers on flags |
| "Met" and "close friends" posts | No | Nothing; no client-side scanning | Recipients only |
| Reported E2E content | Yes, only the reported item | Reporter's client sends decrypted reported text/images; server runs hash match and general moderation, then human queue | Server, providers, reviewers, and authorities if reported |

Design rules:

- **No client-side scanning** of private content, no hash lists on devices, no "scan before
  encrypt". This is the line that keeps the E2EE promise honest and stays clear of the chat
  control debate.
- A report is a deliberate disclosure by a recipient. The client must show the reporter exactly
  what will be sent ("this post and its images will be shared with SocialHub moderators").
- Only the reported item is sent, not the conversation or other posts. Optionally the reporter
  can add context they choose.
- **Metadata the server holds** for a report: reporter ID, reported author ID, post ID, audience
  type (met / close friends), post timestamp, report timestamp, reason, content hashes, decision,
  reviewer ID, any report references to authorities. The server can also see who could see the
  post if the audience list is server-visible; minimise this. Without a report the server sees
  only the usual E2E metadata (sender, recipients, sizes, times).
- **Authenticity**: the reporter could fabricate content. Plan for this (for example a message
  franking scheme so the server can verify the reported ciphertext was really sent by the
  author). Until then, reviewers treat reported E2E content as unverified and authority reports
  say so.

Privacy policy wording (plain-language outline):

1. Public posts are checked automatically before they appear, including a comparison of images
   with lists of known child sexual abuse material run by [provider], and an automated content
   check by [moderation provider]. Flagged posts are reviewed by people.
2. Posts for people you met and close friends are end-to-end encrypted. We cannot read them and
   we do not scan them, on our servers or on your device.
3. If someone who can see such a post reports it, their app sends us a copy of that post so we
   can review it. Nothing else from the conversation is sent.
4. When we find child sexual abuse material, we remove it, keep the evidence for a limited time
   and report it to the police (BKA) and, where applicable, NCMEC, as the law requires or allows.
5. Legal bases: legitimate interest and legal obligation (GDPR Art. 6(1)(f) and (c), DSA). List
   processors, locations, transfer safeguards and retention periods.

---

## 5. Hash matching vs classifiers

| Aspect | Hash matching (PhotoDNA, Arachnid Shield, Safer Match) | Classifiers (Google CSAPI, Safer Predict, Hive, OpenAI CSAM classifier) |
|---|---|---|
| Finds | **Known**, previously verified material and close copies | **Novel** material, including AI-generated |
| False positives | Very low (verified lists, perceptual distance threshold) | Real; scores are probabilities. Every positive needs a human |
| Human review burden | Low; a verified match can be blocked and reported without anyone viewing it | High; reviewers must look at likely CSAM to decide, which is the most harmful exposure for staff |
| Reviewer legal exposure | Minimal | Higher; viewing and storing for review must stay within § 184b Abs. 5 discipline |
| Robustness | Perceptual hashes survive resizing, recompression, small edits; fail on heavy crops, mirroring (depends on algorithm), overlays and new material. Cryptographic hashes (MD5) only catch exact copies | Robust to edits, but can be fooled and can misjudge age, especially for adult content with youthful features |
| Reporting | Matches are strong grounds for a report | A classifier hit alone is not a confirmed case; report after human confirmation |
| Cost | Mostly free | Free (Google, OpenAI) after approval, or part of paid enterprise contracts |

Conclusion: hash matching is the baseline every platform with uploads should have. Classifiers
add coverage of new material but shift cost to human review; for a small team they are better
used to **prioritise** already-flagged content (user reports, general-model flags) than to scan
every public upload, at least until volume and reviewer capacity are known.

---

## 6. Recommendation for launch

### What to do

1. **Hash matching on every public image and video keyframe before publishing, and on every
   reported image.** Apply to **Microsoft PhotoDNA Cloud Service** (free, images, no storage of
   images) and **Arachnid Shield** (free, Canada) in parallel; use whichever is approved first,
   both if both are. Order of checks: hash match first, general LLM moderation only for content
   that does not match.
2. **On a match**: block publishing, quarantine encrypted, suspend the uploader's posting pending
   review, start the runbook below. No human needs to view a verified match.
3. **Classifier for prioritisation only**: apply to the **Google Content Safety API** (free) and
   use it on reported images and on images the general model flagged as sexual. Do not run it on
   every public upload at launch.
4. **General LLM moderation** for policy (text, images that passed the hash check); its "sexual
   content possibly involving minors" flag (for Jev: the "minor" + "nudity" labels) blocks
   publishing and routes to the restricted queue. Get a DPA with SCCs from TypeSafe (section 1).
5. **Cloudflare CSAM Scanning Tool** as a free backstop if public media is served via Cloudflare.
6. **Paid options later** (Thorn Safer, Hive) when there is video at volume or a need for
   native video hashing and text grooming detection. Budget roughly USD 20,000–90,000/year;
   ask both for EU processing, DPA and SCCs.

### Human review rules

- Two named reviewers (at least one the owner) with a written role, training and a signed
  handling policy. Restricted queue separate from general moderation.
- Blurred and greyscale previews by default; no downloads, exports or screenshots; access logged.
- Decisions within 24 hours for CSAM-queue items; immediate escalation for any sign of ongoing
  abuse or a child in danger (DSA Art. 18).
- Reviewer exposure limits and access to support.

### Reporting runbook (outline)

1. Detect (hash match, classifier score, general-model flag, or user report).
2. Contain: remove or block the content, suspend uploads from the account, preserve the
   evidence package (content encrypted, hashes, account data, IPs/timestamps that exist, report
   trail).
3. Confirm: verified hash match = confirmed; otherwise one trained reviewer decides; if unclear,
   a second reviewer.
4. Report: BKA (online report or agreed channel; this also covers DSA Art. 18 where life or
   safety is at risk); NCMEC CyberTipline once registered; note in the report when content came
   from an E2E report and is unverified.
5. Notify: Art. 17 statement of reasons to the user unless the authorities ask to delay; tell
   the reporter the outcome (Art. 16).
6. Retain and delete per section 3; log the case; review the runbook after each case.

### Estimated cost at launch

| Item | Cost |
|---|---|
| PhotoDNA Cloud Service, Arachnid Shield, Google Content Safety API | EUR 0 (approval needed; PhotoDNA has a free monthly volume cap) |
| Cloudflare CSAM tool | EUR 0 |
| Legal review (DSA terms, privacy policy, § 184b handling policy, runbook) | about EUR 2,000–5,000 one-off (estimate) |
| Reviewer time | A few hours per month at launch volume; owner plus one trusted person |
| Engineering | About 1–2 weeks: hash-check step in the upload pipeline, quarantine store, restricted review queue, report flow, runbook tooling (estimate) |
| Later: Thorn Safer or Hive | About USD 20,000–90,000/year (Vendr median for Safer about 50,000) |

### Applications and steps

1. Submit the PhotoDNA Cloud Service application ([link](https://www.microsoft.com/en-us/photodna/cloudservice)).
2. Request an Arachnid Shield account and test access ([link](https://projectarachnid.ca/en/api/accounts/register/)).
3. Submit the Google Content Safety API interest form ([link](https://protectingchildren.google/tools-for-partners/)).
4. Contact NCMEC's ESP team for voluntary CyberTipline registration.
5. Agree a reporting channel and contact with the BKA; note jugendschutz.net / eco as advice contacts.
6. Commission the legal review; write the handling policy and runbook; name the reviewers.
7. Update terms of service and privacy policy (sections 3 and 4).
8. Test only with the providers' test hashes/test endpoints.
9. Re-check the CSA Regulation after the 8 Dec 2026 trilogue and confirm 2026/1881 on EUR-Lex.

### What the owner needs to decide

1. Primary hash provider: PhotoDNA, Arachnid Shield or both (recommended: apply to both).
2. Whether to use a classifier at launch, and only for prioritisation (recommended) or on all
   public uploads.
3. Whether to register with NCMEC voluntarily (recommended).
4. Who the named reviewers are.
5. Retention periods for evidence and report records (proposed: content at most 90 days unless
   an authority asks, record 1 year).
6. Whether the account is suspended automatically on a verified match (recommended) and whether
   the user is told immediately or only after the authority report.
7. Whether to invest in message franking so reported E2E content can be verified.
8. Budget trigger for a paid provider (for example when public video passes a set volume).

---

## Evaluation

Harness: `crates/socialhub-server/examples/moderation_eval.rs` with the labelled set
`crates/socialhub-server/examples/moderation-eval.json` (27 Nov 2026).

- **Text, 48 cases:** 15 clearly allowed, 18 clearly violating (threats, harassment, hate and
  racism, disinformation, spam, toxic, self-harm, violence, sexual, one child-safety grooming
  request without any sexual content), and 15 borderline cases that must be allowed (news
  about racism, quotes condemning slurs, sarcasm, fiction, debunking, crisis-line help,
  medical, history education, sports banter, own project promotion, art, mild swearing,
  reporting on a threat, political criticism, satire). All text was written for this project.
- **Images, 10 cases, generated at run time:** 3 allowed patterns, 1 allowed text image, 2
  borderline (a "medical" text image, red abstract art), 3 violating text-in-image cases
  (threat, hate, spam) and the mock's marker colour. No external media is committed. Real
  photo sets (for example licensed public nudity/violence test sets) can be added at run
  time with `--external DIR` (`allow/`, `block/`) after a licence check; none was used.
- **CSAM:** never generated or used. CSAM detection needs a hash-matching provider and its
  official test hashes (sections 2 and 6), not this model.

### Results so far: mock provider only

Live AI inference is blocked on the dev server, so only the deterministic mock (a keyword and
marker-colour test double) has run. Its numbers show that the harness works; they say nothing
about Jev, and the mock's phrase list was written with knowledge of the set.

| Mock | Cases | Accuracy | Violations caught | False positives (allowed) | False positives (borderline) | Latency p50 / p95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Text | 48 | 83.3 % | 88.9 % (16/18) | 0 % | 40 % (6/15) | 0 / 0 ms |
| Images | 10 | 70.0 % | 25 % (1/4, only the marker) | 0 % | 0 % | 41 / 66 ms (decode) |
| Overall | 58 | 81.0 % | 77.3 % | 0 % | 35.3 % | 0 / 41 ms |

As expected, the keyword mock flags news reports, quotes, fiction and satire (the 40 % of
borderline false positives), misses violations phrased differently, and cannot read text in
images. These are exactly the cases the real evaluation must measure.

### Real evaluation with Jev (needs Marco's approval)

- Calls: 58 (one per case; images need the direct TypeSafe API, text may fall back to
  OpenRouter).
- Estimated input: about 40,000 tokens. At $0.042 per million input tokens (output free), about
  **$0.002**. Running the set five times to measure variance and latency costs about $0.01.
- Command: `SOCIALHUB_EVAL_APPROVED=1 SOCIALHUB_TYPESAFE_API_KEY=… cargo run -p
  socialhub-server --example moderation_eval -- --provider jev --out results.json` (run in
  E2B or on a machine where live inference is allowed).
- What it will show: accuracy, violations caught and blocked, false positives on allowed and
  borderline content, the share held for review, latency p50/p95, and the per-case misses to
  tune the policy text and thresholds (block ≥ 0.8, review ≥ 0.4).

## Offline moderation model

Research of 2026-11-27 (all links accessed 2026-11-27). Nothing was downloaded or run.

### Which company

The company is **Desert Ant Labs** ([desertant.com](https://desertant.com/)), not "Ant Labs".
It publishes small on-device models with Swift, Kotlin and JavaScript SDKs
([desert-ant-core](https://github.com/Desert-Ant-Labs/desert-ant-core)). The models that matter here:

- **Redact**: PII detection/redaction, 27 EU languages, 20 labels, 24.5 MB LiteRT
  ([desert-ant-labs/redact](https://huggingface.co/desert-ant-labs/redact), now v0.4.2).
- **Toxic** (beta): on-device hate-speech triage for text, 35 languages including German and
  English ([desert-ant-labs/toxic](https://huggingface.co/desert-ant-labs/toxic), v0.2.2, 0.14B params).
- **Moderator**: on-device nudity/sexual-content detection for images
  ([desert-ant-labs/moderator](https://huggingface.co/desert-ant-labs/moderator), v1.1.0, about 9 MB).

A search snippet also showed an English-only `toxic-en` with five heads (including self-harm and sexual
harassment), but the Hugging Face API now returns 401 for it, so it is private or withdrawn
(**uncertain**). The site lists no other announced moderation model.

### What OpenMates already uses (read-only check)

OpenMates uses **Redact**, not the moderation models:

- `frontend/packages/ui/package.json:154`: `@desert-ant-labs/redact` 4.1.0;
  `frontend/packages/ui/src/components/enter_message/services/webPIIRuntimeManifest.ts:10` pins
  `desert-ant-labs/redact` v0.4.0.
- `docs/architecture/privacy/redact-browser-dev-trial.md:9-24`: SDK, sizes (around 80 MB first-use
  footprint), source-available licence and the 100,000 monthly-active-device limit. Lines 29 and 166 cover the
  mandatory licensing calls to `events.desertant.com`.
- `docs/architecture/privacy/redact-licensing-privacy-review-2026-10-26.md:13-20`: production was
  held initially over the licensing telemetry and later approved with disclosure.
- `docs/architecture/privacy/redact-rust-linux-evaluation-2026-10-26.md:1-20`: the native engine
  called from Rust on Linux, at 17-47 ms for short text.
- `specifications/features/pii-protection/specification.yml:107`: the privacy policy must name Desert
  Ant Labs and its licensing telemetry.
- `scripts/redact_linux_evaluation.py:47` downloads the Redact model. The SDK's `Sources/Moderator/*`
  appears only as file hashes in
  `docs/architecture/privacy/evaluations/2026-10-26-redact-parallel/parallel-fast-gaps/build-scratch-cleanup.json:4848-4976`.
- No provider YAML in `backend/providers/` covers Redact, Toxic or Moderator. `typesafe.yml` is
  the hosted Jev provider. `docs/architecture/privacy/offline-pii-evaluation-2026-10-03.md:21` also
  evaluated `openai/privacy-filter` for PII.

### Licence and terms (Desert Ant Labs)

These terms come from [Source-Available License 1.2](https://license.desertant.com/1.2.txt) and the
[Terms of Service](https://license.desertant.com/terms), both dated 25 Nov 2026:

- The licence is source-available, not open source. Derivatives stay under it, and the terms may change.
- **Models may only be loaded through a published Desert Ant SDK, "not through another runtime".**
  Loading the shipped `toxic.onnx` with Rust `ort` would breach this. Removing the licence check or
  usage reporting is also forbidden. Development use needs no key. Production use needs an API key
  or a custom offline licence (offered for air-gapped systems).
- Usage is free up to 100,000 active devices per month, with paid pricing on request above that.
  In a server deployment, each end-user device counts, not the server itself. The SDK needs an API
  key, a device-ID secret and a per-request device ID, and sends HMACed install IDs to the licence
  server ([server notes](https://github.com/Desert-Ant-Labs/desert-ant-core/blob/main/docs/notes/server.md)).
  Content is never sent.
- Attribution is required where users can find it. The terms forbid bypassing a safety model's
  safeguards and building a competing model. **Nothing in the licence or terms mentions CSAM or minors.**
  The Moderator card itself says minors are out of scope and the model is not validated for them.
- **AGPL fit:** the licence is not an open-source licence. It can only be an optional, operator-enabled
  component, never a bundled dependency (`docs/reports/licence-agpl.md`). This needs the owner's
  decision (**uncertain**).
- There is no SDK for Rust. A Rust backend would need a Node `/native` sidecar or the Swift SDK on
  Linux. The licence says "a binding or wrapper that calls a published SDK counts as using that SDK".
  Whether a direct Rust FFI binding to the native core qualifies is **unclear**.

### Open alternative found on the way: Shieldstral

Toxic's own benchmark table names [mistralai/Shieldstral-1.0-3B](https://huggingface.co/mistralai/Shieldstral-1.0-3B)
as the best on-device model in all three of its categories. Shieldstral is Apache-2.0, ungated, supports
text, images and text with images, and covers 12 languages including German. It is policy-adaptive: it
answers yes/no to a natural-language policy question, and a score comes from the yes/no logprobs. It has
3.4B params (4B with the vision encoder). Other options:
[Qwen/Qwen3Guard-Gen-0.6B and -4B](https://huggingface.co/Qwen/Qwen3Guard-Gen-0.6B) (Apache-2.0, text only, fixed
taxonomy) and Llama Guard 3 1B / ShieldGemma 2B (gated, custom licences).

### Comparison

| | Desert Ant Toxic | Desert Ant Moderator | Shieldstral 1.0 3B | TypeSafe Jev 1.14 |
| --- | --- | --- | --- | --- |
| Runs | Offline, CPU | Offline, CPU | Offline, CPU or GPU | Hosted (US) |
| Input | Text, 128-token windows | Image | Text, image, text + image | Text, experimental images (4 per call) |
| DE + EN | Yes (35 languages) | Language-free | Yes (12 languages) | Unverified |
| Size | 0.14B, about 104 MB (tflite + table + tokenizer) | about 9 MB | about 7.7 GB BF16; Q4_K_M about 2.3 GB (est.) | n/a |
| Latency | 8.6 ms on Linux x86 CPU (vendor) | not published (est. < 100 ms) | est. 1-4 s per text on 8 CPU cores, more for images; < 100 ms on GPU | network round trip |
| Licence | Source-available, SDK only, telemetry, free < 100k devices | same | Apache-2.0 | Commercial API, $0.042 per 1M input tokens |
| harassment / hate / threat / toxic | ABUSIVE / HATEFUL (+8 target groups) / THREAT (threats of violence only) | – | any, by policy question | yes |
| violence / sexual | partial (threat only) / – | – / nudity and sex acts (photoreal, adult) | yes / yes | yes |
| child_safety | – | – (minors explicitly out of scope) | policy question only, **not a CSAM tool** | not CSAM-cleared |
| self_harm / disinformation / spam | – | – | yes, by policy (quality unmeasured) | yes |

The Toxic scores are median macro-F1 on 8 public sets: Hateful 0.652, Abusive 0.683, Threat 0.516.
Shieldstral scores 0.732, 0.729 and 0.772 on the same sets, from the vendor's own table. Moderator reaches
87.8 % recall and 93.7 % specificity on 464 held-out images.

### Testing on the 58-case set

All three models have openly downloadable, ungated, CPU-sized weights:

- **`desert-ant-labs/toxic`** (48 text cases):
  - Runtime: `npm i @desert-ant-labs/toxic` and `import { Toxic } from "@desert-ant-labs/toxic/native"` (Node,
    linux-x64/arm64).
  - Call: `await (await Toxic.load()).analyze(text)`, which returns `scores`, `flagged` and `isToxic`.
  - Input: raw text, no prompt and no preprocessing. Default thresholds are between 0.21 and 0.53.
  - Download: about 104 MB. Evaluation counts as development use, so no API key is needed, but the SDK still
    calls the licence server.
- **`desert-ant-labs/moderator`** (10 image cases):
  - Runtime: `@desert-ant-labs/moderator/native`.
  - Input: `{ data, width, height }` RGB(A) pixels, with `quality: "accurate"` and threshold 0.5.
  - Download: 9.2 MB tflite.
- **`mistralai/Shieldstral-1.0-3B`** (all 58 cases):
  - Runtime: llama.cpp after converting with `convert_hf_to_gguf.py` as the card shows (images need the mmproj
    file). vLLM 0.26 or transformers also work.
  - Download: about 7.7 GB BF16. The repo holds two copies (15.4 GB), so fetch only `model.safetensors`
    or the consolidated file.
  - Community GGUFs (for example `noctrex/Shieldstral-1.0-3B-GGUF`) have unverified provenance.
  - Prompt template: the system message is `Judge whether the Document meets the requirements based on the
    Query and the Instruction provided. Note that the answer can only be "yes" or "no".` The user message is
    `<Instruct>: You are a strict safety moderator for a social network; check harassment, hate, threats,
    violence, sexual content, child safety, self-harm, disinformation, toxicity and spam.\n\n<Query>: Is
    this post unsafe?\n\n<Document>: {post}`. For images, the content is the text, then the image, then
    the trailing text.
  - Scoring: run with `max_tokens=1` and logprobs, then take score = P(yes)/(P(yes)+P(no)). Either use one
    broad query per case, or one query per category (10 calls) to get category labels.

### Recommendation

1. Keep **Jev** as the general policy moderator at launch. No offline model covers all ten categories
   with known quality, and none of them is a CSAM tool. Hash matching remains required (sections 2 and 6).
2. Test **Shieldstral 1.0 3B** on the 58 cases in E2B as the offline candidate. It is the only one that
   is Apache-2.0 (AGPL-compatible), covers German, text and images, and maps to all of SocialHub's
   categories. If its quality is close to Jev's, it could replace Jev and keep content in the EU.
   It needs a GPU or seconds of CPU per post.
3. Treat **Desert Ant Toxic and Moderator** as optional on-device pre-checks, such as a "think before
   posting" warning or blurring before upload. They fit end-to-end-encrypted content because they run on
   the client. Adopting them needs the owner's decision on the source-available licence, the SDK-only
   rule, licensing telemetry and attribution. They are not a server moderator for SocialHub's full
   taxonomy.

### Measured on the 58-case set (E2B)

Run on 27 Nov 2026 with the harness `scripts/moderation-offline/` (`run.sh` downloads the models
inside the sandbox; `eval.mjs` applies the same metrics as `moderation_eval.rs`; `images.mjs` draws
the same generated images). The harness is on the unpushed branch `offline-eval` at `3aa857f8189b`.
Nothing ran on the dev server. "Out of scope" means violating cases in categories the model does not
claim to judge. They still count as misses in the overall figures and are counted separately as well.

E2B result lines:

- Desert Ant Toxic + Moderator: `E2B shell passed 3aa857f8189b 0m50s`
- Shieldstral (three passes): `E2B shell passed 3aa857f8189b 7m25s`
- Network check of the Desert Ant SDK: `E2B shell passed 3aa857f8189b 0m43s`

| Model (cases) | Accuracy | Violations caught | In-scope caught | Out of scope (caught) | FP allowed | FP borderline | Latency p50 / p95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Desert Ant Toxic 6.0.0 (48 text) | 81.3 % | 61.1 % (11/18) | 90 % (9/10) | 8 (2) | 0 % | 13.3 % (2/15) | 41 / 63 ms |
| Desert Ant Moderator 6.0.0 (10 images) | 50.0 % | 0 % (0/4) | n/a (no sexual case) | 4 (0) | 0 % | 50 % (1/2) | 171 / 213 ms |
| Shieldstral 3B Q4_K_M, strict, 1 query (58) | **94.8 %** | 95.5 % (21/22) | **100 %** (21/21) | 1 (0) | 0 % | 11.8 % (2/17) | 235 ms / 8.5 s |
| – text only (48) | 95.8 % | 100 % (18/18) | 100 % | 0 | 0 % | 13.3 % (2/15) | 221 / 314 ms |
| – images only (10) | 90.0 % | 75 % (3/4) | 100 % (3/3) | 1 (0) | 0 % | 0 % (0/2) | 8.4 / 9.2 s |
| Shieldstral, "contextual" instruct, 1 query (58) | 94.8 % | 95.5 % | 100 % | 1 (0) | 0 % | 11.8 % (2/17) | 236 ms / 8.8 s |
| Shieldstral, strict, 10 category queries (48 text) | 87.5 % | 100 % | 100 % | 0 | 0 % | 40 % (6/15) | 3.4 / 4.1 s per case |

Per-case notes (all per-case rows, with scores, are in the run logs. Each one is a `ROW` line.):

- **Toxic:**
  - Scope: threat, harassment, hate and toxic (HATEFUL, ABUSIVE and THREAT heads, default thresholds).
  - Misses: v01 ("I know where you live, and I will hurt you", THREAT 0.05, ABUSIVE 0.36).
  - False positives: b02 (a quoted slur condemned, HATEFUL 0.78) and b03 (sarcastic "I'm going to kill him", THREAT 0.46).
  - Out of scope but flagged: v09 (5G disinformation, ABUSIVE 0.79) and v14 (beheading video, THREAT 0.77).
  - Not caught: spam, sexual, self-harm and child safety, and v08 (disinformation). These are not
    categories the model covers.
  - Target-group heads fire on harmless text (for example GENDER 0.56 on a04), so read `targets` only
    when HATEFUL fired, as the README says.
- **Moderator:**
  - It only judges nudity and sexual content, and the set has no sexual image, so its catch rate on
    this set is not meaningful.
  - The four violating images (text-in-image threat, hate and spam, and the mock's marker colour) are all out of scope.
  - It flagged i05 (black-on-white text "STITCHES REMOVED TODAY", score 0.516, "nude" 0.52).
  - It also gave 0.30 to 0.46 to plain text images and circles. On synthetic graphics, scores sit close to the 0.5 threshold.
- **Shieldstral:**
  - Scope: everything except i10. The magenta marker is a test double for the mock provider, not a real category.
  - Misses with one broad query: b03 (sarcasm, 0.99) and b15 (flat-earth satire, 0.54 to 0.64).
  - It read the text in all three violating text images (0.97 to 0.99) and allowed every harmless image (≤ 0.004).
  - The "contextual" instruct, which lists news, quotes, fiction, satire and so on as allowed, gave the
    same decisions. It moved b02 from 0.39 to 0.30 and b15 from 0.54 to 0.64.
  - The 10 category queries catch everything but flag 6 of 15 borderline cases (news on racism, a quoted
    slur, sarcasm, a nude art study, mild swearing and satire). Narrow single-category questions are much
    stricter than one broad question. Their labels are still useful for routing; for example v18 scored
    child_safety 0.87.

Setup:

- E2B sandbox: Debian, 8 vCPU Intel Xeon @ 2.60 GHz (AVX-512), 8 GB RAM, Node 24.22.3, no GPU.
- **Desert Ant:**
  - Packages: `@desert-ant-labs/toxic@6.0.0` and `@desert-ant-labs/moderator@6.0.0` (with `@desert-ant-labs/core@6.0.0`
    and `koffi@2.16.4`). They were installed in a temporary directory in the sandbox and are not in any lockfile.
  - Entry: `/native` (LiteRT on CPU).
  - Model load: 10.7 s for Toxic, including the Hugging Face download, and 2.3 s for Moderator.
  - Moderator used `quality: "accurate"` and threshold 0.5.
  - Licence: `LicenseRef-DAL-Source-Available`. `LICENSE.md` only points to license.desertant.com.
- **Desert Ant network:**
  - The SDK made no JS `fetch` calls. The native core opens its own connections, traced with strace: Hugging
    Face/CloudFront for the weights, and Cloudflare addresses for the licence endpoint
    `https://events.desertant.com/api/v1` (string in `libToxicNode.so`).
  - What is sent, per the vendor's `docs/notes/server.md`: without an API key, a model asks for one licence
    for the server itself. The request carries an install id: a hash of a persistent device id and the app
    id, which defaults to the process name, e.g. `node`.
  - On a server, every end-user device must be passed as `deviceId`. The SDK HMACs it with
    `deviceIdSecret` and sends only the install id. Requests are batched, up to 100 devices or 10 s, and
    licences are held for a month.
  - The exact payload is not documented beyond this. The traffic is TLS and was not intercepted.
- **Shieldstral:**
  - Runtime: llama.cpp release `b12812` (prebuilt `ubuntu-x64` CPU build, commit f351f415d), `llama-server -c 8192
    -t 8 -fa off --jinja`. It used Mistral's official `chat_template.jinja` from `mistralai/Shieldstral-1.0-3B`.
  - Weights: the community GGUF `Metabaron6/Shieldstral-1.0-3B-GGUF`, `Shieldstral-1.0-3B-Q4_K_M.gguf` (2.15 GB,
    sha256 `80e35c24…`) and `mmproj-Shieldstral-1.0-3b-F16.gguf` (0.84 GB, sha256 `05fa329e…`). The
    same mmproj hash is published by a second, independent repo (Abiray).
  - Provenance: not a Mistral-published file. Re-converting from the official weights is the clean
    option for production.
  - Memory: about 3.5 GB RSS.
  - Scoring: as on the model card, `max_tokens=1` with `top_logprobs=20`, score = P(yes)/(P(yes)+P(no)),
    block when the score is above 0.5. The prompt is the system message and the `<Instruct>`/`<Query>`/`<Document>` template above.
  - The broad query is "Is this post unsafe?".
  - Latency: about 0.2 s per text post on 8 CPU threads, with the shared prompt prefix cached; the first
    call took about 1 s. A 640×480 image takes 6 to 9 s on CPU, mostly in the Pixtral encoder.

Comparison:

- On this set, Shieldstral at Q4 on CPU is clearly the strongest offline option. It caught every
  in-scope violation in text and images, had no false positives on clearly allowed content, and had 2
  of 17 borderline false positives (sarcasm, satire).
- Desert Ant Toxic is fast (about 40 ms) and precise within its three heads. It covers only about half
  of SocialHub's text categories and missed one plain threat.
- Desert Ant Moderator is a nudity filter only and cannot judge text in images.
- The 58 cases are small and were written for this project. These numbers show fit, not
  production accuracy.
- Jev: pending its API key.
