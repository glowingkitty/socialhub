# AI labels and moderation for encrypted posts: decision report

Status: research and analysis only, no implementation. Sources accessed 2026-11-27. This is not
legal advice. Points marked **[Lawyer]** need review by a German IT/data-protection and
criminal-law lawyer before launch. Builds on [moderation-and-csam.md](moderation-and-csam.md)
(CSAM providers, DSA table, § 184b handling, offline models), which this report does not repeat.

## 1. Short answer

**Recommended: Option E, "report-first hybrid".** Use D now (extend the report flow so the one
disclosed post also gets AI-generated detection), with on-device signals that never leave the
device (read C2PA/IPTC "AI generated" metadata before stripping it, offer author self-labelling,
blur nudity on the recipient's device), plus structural limits on private audiences. Do not use B
(sending plaintext to a proxy before encryption) by default or as a requirement. Do not scan for
CSAM on the client.

Why: in "met" and "close friends" audiences the harm is almost always done to someone who is in
the audience or is shown in the post, and that person can report. Where the whole audience
agrees (a CSAM ring, an extremist cell), only mandatory scanning would catch it, and those groups
are the ones most able to run a modified client. B would therefore turn the E2EE promise into
"encrypted after SocialHub and a processor have looked", for every user, while missing the
motivated abusers it targets.

**Conflict to resolve:** [trust-moderation.md](../specs/trust-moderation.md) (question 7) records
"required AI analysis/labels for private-post images/videos" as confirmed. That is option B in
substance. This report recommends that Marco withdraw that earlier confirmation (decision 1).

## 2. Today's design

| Surface | Checked automatically | Labels | On report |
|---|---|---|---|
| Public posts | Jev (text + images, US) and Sightengine `genai` before publishing | "AI generated" on media from Sightengine | Strikes apply |
| Met / close-friends posts (E2EE) | Nothing | None | Reporter's client discloses only that post's content key; server verifies, checks that post, hides it for the reporter, queues human review. No strikes. |

Media is resized and EXIF/GPS-stripped on the device before encryption.

## 3. Abuse scenarios in small private audiences

"Victim in audience" means the person harmed can normally see the post and report it.

| Scenario | Victim in audience? | What actually helps | Can an automated check help? |
|---|---|---|---|
| Harassment or bullying in a friend group | Usually yes | Report, block, leave, remove from audience; human review with context | Text classifiers are weak on in-group banter and sarcasm; high false positives |
| Grooming of a minor | Yes (the minor), but often unaware or unwilling to report | Age gating, no adult–minor "met" links without safeguards, nudity warnings for minors, easy report | Partly; grooming text detection is unreliable, and none of the candidate models is validated for it |
| Sharing intimate images without consent (NCII) | Often **no** (the person shown is not in the audience) | A recipient reports; no re-sharing of private media; hash-based takedown for re-uploads to public | A nudity detector sees nudity, not consent |
| CSAM distribution | No (all members are complicit) | Hash matching where content becomes visible (public, reports); law enforcement | Only mandatory client scanning, which a modified client bypasses |
| Extremist recruitment in a closed circle | Recruits are in the audience, but often willing | Reports by those who object; public-surface moderation | Same as CSAM: only mandatory scanning, easily bypassed |
| Scams (investment, romance, fake emergency) | Yes | Report; rate limits on new "met" links; warnings on links/payment language | Yes, a local nudge on the recipient's device works well |
| Deepfake passed off as real | Yes | Report; detection on reported media | Detection helps the reviewer; a visible label helps the audience a little |
| AI-generated fake of a real person (incl. sexual) | Often no (the person shown) | Recipient report; detection on reported media; public re-upload blocked | Same as NCII |

The QR "met" requirement already limits the risk: no mass broadcast and no anonymous strangers.
Audience caps (section 9) keep it that way.

## 4. Options

### Comparison

| | A. Skip | B. Proxy check before encryption | C. On-device models | D. Check on report | Client-side CSAM hash matching |
|---|---|---|---|---|---|
| Protects against | Nothing automatic | Unsophisticated senders of flagged media/text; adds AI labels on all private media | Accidental harm; nudges; recipient-side blur of unwanted nudity | Everything a recipient reports, with AI detection to support the reviewer | Known CSAM sent by users of an unmodified client |
| Content leaked | None | **All private media (and text, if Jev)** to SocialHub's proxy and to Sightengine (EU, Canada or US clusters by default) and TypeSafe (US) | None (results stay local) | Only the reported post, chosen by a recipient | None if done fully locally; match result goes to the server |
| Metadata leaked | Normal E2EE metadata | Who posts private media, when, size, a media hash, scores; the proxy sees IP and timing | Model download and licensing pings (Desert Ant SDK sends hashed install IDs) | Reporter, author, post ID, time, reason | Match events; the hash list itself is on every device |
| To governments | Only via legal requests for metadata | Anything retained by proxy or processors is reachable by legal process, incl. US law (FISA 702) for US processors | None | Reported content via SocialHub's own reports to the BKA | Match reports |
| Bypass by modified client | n/a | Yes: skip the call; recipients can only see "no valid label" | Yes, trivially | No: the reporter's client discloses, not the author's | Yes, trivially |
| False-positive impact | None | Real photos of friends labelled "AI generated" or blocked; the proxy is stateless, so no human can review the flag later | Low if shown only as a private hint to the author or viewer | Reviewer-facing only; no visible effect until a human decides | Rare, but devastating (a false report to police) |
| Fits E2EE promise | Yes | **No** | Yes, if results never leave the device | Yes (disclosure by a participant, as Signal-style forwarding) | No (see 4.6) |

### 4.1 A. Skip (report flow only)

Today's baseline. Honest, but the reviewer gets no AI-detection evidence on reported deepfakes.

### 4.2 B. Proxy check before encryption

Technically the only enforceable option: the proxy can sign `(media hash, result, model version,
time)`, the sender encrypts that statement with the media, and each recipient's client checks the
signature against the decrypted media's hash. A missing or wrong statement can be shown as
"not checked". But the server cannot verify anything itself, so a modified client still posts
unchecked media; enforcement only works if recipients' clients refuse or warn.

Costs to privacy: every private photo leaves the device in plaintext to SocialHub and to a third
party. "Stateless" is a promise users cannot verify, and legal process can target the proxy
going forward. This is the architecture that the EDPB and EDPS warned about for CSAM detection
([Joint Opinion 4/2022](https://edps.europa.eu/system/files/2022-07/22-07-28_edpb-edps-joint-opinion-csam_en.pdf)),
applied here to a much weaker purpose (labels). It also changes SocialHub's legal position
(section 5). Flags from a stateless proxy cannot get human review, so any blocking would be a
purely automated decision. Acceptable only as a per-post, opt-in choice by the author ("check this
photo for AI before sending"), never as default.

### 4.3 C. On-device models

Candidates (details in [moderation-and-csam.md, "Offline moderation model"](moderation-and-csam.md#offline-moderation-model)):

| Model | Size | Fits a phone? | Licence |
|---|---|---|---|
| Desert Ant Labs **Moderator** (nudity, images) | about 9 MB | Yes, fast | Source-available, SDK only, licensing telemetry, free below 100k devices/month; minors out of scope ([card](https://huggingface.co/desert-ant-labs/moderator)) |
| Desert Ant Labs **Toxic** (hate/abuse/threat, 35 languages) | about 104 MB | Yes, about 9 ms per text on CPU (vendor) | Same ([card](https://huggingface.co/desert-ant-labs/toxic), [licence](https://license.desertant.com/1.2.txt)) |
| Mistral **Shieldstral-1.0-3B** (text + images, policy questions) | about 2.3 GB at Q4 (estimate) | Only high-end devices; seconds per post and noticeable battery use | Apache-2.0 ([card](https://huggingface.co/mistralai/Shieldstral-1.0-3B)) |
| Apple **SensitiveContentAnalysis** (nudity) | Built into iOS 17+/macOS 14+ | Yes, free | Entitlement required; Apple forbids sending any flag result off the device ([docs](https://developer.apple.com/documentation/sensitivecontentanalysis)) |
| **C2PA / IPTC metadata reader** (not a model) | Small library | Yes | Open-source readers exist (C2PA SDKs) |

No open local AI-image detector of Sightengine's quality is known. The cheap, reliable local signal is metadata: many
generators write IPTC `DigitalSourceType` or C2PA manifests, and SocialHub's own client strips that
metadata before encryption, so it can read it first and propose the label to the author. It misses
generators that write no metadata and anything already stripped
([Meta on C2PA/IPTC](https://about.fb.com/news/2024/02/labeling-ai-generated-images-on-facebook-instagram-and-threads/);
[IPTC analysis](https://iptc.org/?p=9040)).

Use C as **nudges**, never as proof: "This photo looks AI-generated; add a label?" for the author,
and recipient-side blur with "show anyway" for nudity (Apple's model on Apple devices; Moderator
on web, subject to the licence decision). A modified client can ignore all of it; that is fine for
nudges. Parity: recipient-side blur must exist on web and Apple alike (it is not on the allowed
native-only list), so the web needs its own model.

### 4.4 D. Check on report

Extend the existing flow: when the reporter's client discloses the post key, the server runs
Sightengine `genai` (and the existing Jev check and, once available, CSAM hash matching) on that
one post. The result goes to the reviewer, not to the audience. After review, the reviewer may
add a visible "AI generated" label for all recipients or remove the post. The disclosure is made by
a participant who chose to report, as with Signal's and WhatsApp's report flows, so it fits the E2EE
promise. It cannot be bypassed by the author. Limitation: it only sees what someone reports.

Pair it with **message franking** (already an open item) so the reviewer knows the reported
content was really sent by the author, which matters most for deepfake and NCII cases.

### 4.5 E. Hybrid (recommended)

D for enforcement, C for nudges and self-labelling, structural limits for the cases nothing
detects, and B only as an explicit per-post author choice if ever built. Section 9 lists the
order.

### 4.6 Client-side CSAM hash matching, and why it is controversial

On-device matching against a hash list would check private images before encryption and report
matches. It is controversial because:

- **It is a general scanning channel.** The list is opaque to users and to SocialHub; nothing
  technical limits it to CSAM, so it invites function creep and government pressure
  ([Abelson et al., "Bugs in our Pockets"](https://arxiv.org/abs/2110.07450)).
- **Perceptual hashes can be attacked.** Collisions in Apple's NeuralHash were shown within weeks of
  its extraction ([AppleNeuralHash2ONNX](https://github.com/AsuharietYgvar/AppleNeuralHash2ONNX)),
  allowing false matches against innocent people, and evasion by small edits.
- **It is bypassable** by any modified client, which is what serious offenders use.
- **Hash lists are not licensed for devices.** PhotoDNA and similar lists are offered as cloud
  services; shipping them to every phone is not offered to small providers (likely; confirm with
  the providers).
- **Apple abandoned exactly this** in December 2022: "Children can be protected without companies
  combing through personal data", and shifted to on-device Communication Safety warnings
  ([MacRumors](https://www.macrumors.com/2022/12/07/apple-abandons-icloud-csam-detection/);
  [Apple's 2023 explanation](https://www.macrumors.com/2023/09/01/apple-explains-csam-plan-abandoned/)).
- It is the core of the EU "chat control" dispute (section 5.4).

Recommendation: no client-side CSAM scanning. Hash-match public media and every reported image on
the server (as in [moderation-and-csam.md](moderation-and-csam.md)).

## 5. Legal angles

### 5.1 GDPR

| Point | Option B | Options C, D, E |
|---|---|---|
| Lawful basis (Art. 6) | Legitimate interest (6(1)(f)) is hard to defend for scanning all content users were told is end-to-end encrypted; consent (6(1)(a)) only works if truly optional. **[Lawyer]** | D: legitimate interest plus legal obligations under the DSA; a recipient discloses content about the author, which needs a clear notice in the privacy policy. C: no processing by SocialHub if results stay local. |
| Data minimisation (Art. 5(1)(c)) | Sends every image to answer a question most images never raise | Only reported posts leave the device |
| Special-category data (Art. 9) | Private photos can reveal health, sex life, religion or ethnicity; the CJEU reads "revealing" broadly (C-184/20). Bulk processing of private photos raises Art. 9 risk. **[Lawyer]** | A reported image may also contain such data; handle under Art. 9(2)(f)/(g) reasoning with legal advice. **[Lawyer]** |
| Processors and transfers (Art. 28, Chapter V) | Sightengine routes by default to EU, Canadian or US clusters; region pinning is Enterprise-only ([processing location](https://sightengine.com/faq/data-processing-location)); files are deleted after processing by default ([retention](https://sightengine.com/faq/data-retention-after-processing)). TypeSafe is US: DPF certification or SCCs plus a transfer impact assessment. The DPF stands, but its appeal is pending at the CJEU (C-703/25 P) ([WilmerHale](https://www.wilmerhale.com/en/insights/blogs/wilmerhale-privacy-and-cybersecurity-law-blog/20251201-european-court-of-justice-to-review-challenge-to-eu-us-data-privacy-framework)). | Same processors, but only for reported posts. DPAs needed with both. **[Lawyer]** |
| Automated decisions (Art. 22) | A block-at-send by a stateless proxy is a solely automated decision with no human review | D keeps a human in the loop; labels alone are unlikely to have "similarly significant" effect. **[Lawyer]** |
| DPIA (Art. 35) | Clearly required | Recommended for the whole moderation system anyway |

### 5.2 ePrivacy and German telecom secrecy

If met/close-friends posts count as an interpersonal communication (the sender picks the
recipients), SocialHub may be a number-independent interpersonal communications service for them.
Then the ePrivacy confidentiality rule and German telecom secrecy (§ 3 TDDDG) apply, and scanning
their content would need the consent of the users concerned or a specific legal basis. The
interim derogation (Regulation (EU) 2021/1232, extended to 3 April 2028 per trackers, see
[moderation-and-csam.md](moderation-and-csam.md#eu-interim-eprivacy-derogation-regulation-eu-20211232))
covers voluntary CSAM detection only, **not AI-generated labels**. This is a strong argument
against B. **[Lawyer]**: classify met/close-friends posts as hosting, communications, or both.

### 5.3 DSA

- **"Dissemination to the public":** Recital 14 says information is public when made available to
  a potentially unlimited number of people; closed groups count only where admission is automatic
  without a human decision, and private messaging to recipients chosen by the sender is not
  public ([recital 14](https://prighter.com/resources/laws/dsa/recitals/recital-14); official text
  [Regulation (EU) 2022/2065](https://eur-lex.europa.eu/eli/reg/2022/2065/oj)). Met/close-friends
  audiences are chosen one by one after an in-person QR confirmation, so they are very likely
  **not** public. A study for the Dutch ACM warns that large semi-open groups may be treated as
  platforms under a functional reading ([ILP Lab](https://ilplab.nl/projects/group-chats-under-the-dsa-when-do-hybrid-services-become-online-platforms/)),
  which is one more reason to cap audience size. **[Lawyer]**
- **Consequences:** for these posts SocialHub is a hosting service, not an online platform. Hosting
  duties still apply: Art. 16 notice-and-action (the report flow, plus a web form for non-users such
  as an NCII victim outside the audience), Art. 17 statement of reasons when content is removed or
  restricted, and Art. 18 prompt notification of threats to life or safety (BKA). The small/micro
  exemption (Art. 19) covers only platform duties.
- **No general monitoring** (Art. 8): nothing in the DSA requires scanning private posts. Voluntary
  checks keep the liability exemption (Art. 7), but they may create "actual knowledge" (Art. 6).
- The Art. 16 duty is the strongest legal argument for D: a notice about an alleged deepfake or NCII
  should be assessed "diligently", and AI detection is a reasonable aid.

### 5.4 EU CSA Regulation ("chat control"), late 2026

Not adopted. Parliament's mandate protects E2EE and rejects blanket scanning; the Council's
(Nov 2025) drops mandatory detection orders but keeps permanent voluntary scanning plus risk
assessment and mitigation duties. The sixth trilogue (29 Sep 2026) did not agree on scanning
private chats; a seventh is scheduled for December 2026
([netzpolitik](https://netzpolitik.org/2026/chatkontrolle-verhandlungen-eu-staaten-und-parlament-weiter-uneins/);
[EDRi](https://edri.org/our-work/chat-control-is-in-the-final-stretch-but-it-could-be-a-marathon-not-a-sprint/);
[heise](https://heise.de/-11349760)). Whatever passes will most likely require a documented risk
assessment and mitigation (age checks, reporting tools, default settings for minors). Option E is
compatible with both mandates; B would be "voluntary scanning" that commits SocialHub to a side
of the debate early.

### 5.5 AI Act Article 50

Labelling duties fall on providers of generative AI (machine-readable marking, Art. 50(2), grace
period to 2 December 2026 for existing systems) and on deployers who publish deepfakes (Art. 50(4),
applies since 2 August 2026); purely personal, non-professional use is outside "deployer"
([Goodwin](https://www.goodwinlaw.com/en/insights/publications/2026/08/alerts-technology-dpc-eu-ai-act-transparency-obligations-now-in-force)).
SocialHub, hosting others' content and offering no generator, appears to have **no duty to detect
or label**; its labels are voluntary. **[Lawyer]**

### 5.6 German criminal law

- **§ 184b StGB:** reported CSAM is handled under the Abs. 5 professional-duty exemption, as in
  the existing report. D adds no new risk; B would put SocialHub's proxy in the path of all CSAM
  sent privately, while storing nothing to report.
- Other offences relevant to the scenarios: § 201a (intimate images), § 184k (violation of intimate
  privacy by image), § 176b (grooming preparation), § 238 (stalking), § 130 / § 86a (incitement,
  banned symbols), § 263 (fraud). Reviewers need a short guide mapping report reasons to these.
  **[Lawyer]**
- **NetzDG** has been largely replaced by the DSA and the Digitale-Dienste-Gesetz since May 2024;
  no separate NetzDG duty applies to SocialHub.

## 6. What comparable products do

| Product | Private content encrypted? | Automatic scanning of private content | Reports | AI labels |
|---|---|---|---|---|
| Signal | Yes | None; fights spam with behaviour signals | "Report spam" sends the sender's number and a one-time message ID, no content ([Signal](https://signal.org/blog/keeping-spam-off-signal/); [SecurityWeek](https://www.securityweek.com/signal-working-improving-anti-spam-capabilities/)) | None |
| WhatsApp | Yes | None of message content; enforcement relies on metadata and behaviour | A report forwards the last five messages from that contact ([Android Central](https://www.androidcentral.com/whatsapp-reportedly-making-big-change-message-reporting-feature)) | Admin-set AI label for Channels, being tested ([WABetaInfo](https://wabetainfo.com/whatsapp-is-testing-an-ai-content-label-for-channels/)) |
| Instagram Close Friends, Facebook | No (posts are not E2EE) | Server-side, including PhotoDNA hash matching | Standard | "AI info" from C2PA/IPTC metadata and self-disclosure; renamed after real photos were mislabelled ([Meta](https://about.fb.com/news/2024/02/labeling-ai-generated-images-on-facebook-instagram-and-threads/); [TechCrunch](https://techcrunch.com/2024/06/21/meta-tagging-real-photos-made-with-ai)) |
| Apple (iMessage, iCloud) | Yes (iCloud Photos with Advanced Data Protection) | Dropped on-device CSAM matching in 2022; on-device nudity warnings (Communication Safety, Sensitive Content Warning), results never leave the device ([Apple](https://support.apple.com/105069)) | Children can tell a trusted adult | None |
| Telegram | Cloud chats not E2EE; secret chats are | Public content: AI plus manual moderation | Since Sep 2024, reports from private and group chats ([TechCrunch](https://techcrunch.com/2024/09/05/telegram-quietly-enables-users-to-report-private-chats-to-moderators-after-founders-arrest); [Telegram DSA](https://telegram.org/tos/eu-dsa)) | None known |
| Threema | Yes | None | Email to the abuse address; suspension for violations ([terms](https://threema.com/en/tos)) | None |
| Bluesky | Posts public; DMs not E2EE (not verified in this research) | Server-side plus stackable third-party labelers | Reports go to Bluesky or chosen labelers ([architecture](https://docs.bsky.app/blog/blueskys-moderation-architecture)) | Via labelers |
| Mastodon | Posts public or server-visible | Per-instance moderation | To the instance admins | Author content warnings |

Pattern: truly E2EE services rely on participant reports, metadata and on-device warnings; none
does mandatory pre-encryption cloud scanning. Automatic AI labels exist only where the service can
already read the content.

## 7. AI-generated labels on encrypted posts specifically

- **Value is lower than on public posts.** The audience knows the author personally; the main
  deepfake harm (a fake of a real person) targets someone often outside the audience, who is
  better served by a report path than by a label.
- **Detectors make mistakes that hurt in private settings.** Sightengine's `genai` is pixel-based
  and ignores metadata ([docs](https://sightengine.com/docs/ai-generated-image-detection)); edited
  photos get flagged. A detector calling a friend's real holiday photo "AI generated" is a visible,
  social false positive with no appeal, since the server cannot see the post.
- **Two labels:** "Marked as AI by the author" (local) and "AI generated, checked by SocialHub"
  (only after a report and human review). Never a detector-only label on private media.

## 8. Costs (estimates)

Sightengine: one operation is one model on one image, or on one video frame (default one frame
every two seconds) ([FAQ](https://sightengine.com/faq/what-is-an-operation)); confirm that `genai`
costs one operation. Plans: free 2,000 ops/month (500/day), Starter USD 29 for 10,000, Pro USD 99
for 40,000, then USD 0.002 per op ([pricing](https://sightengine.com/pricing)).

| Private media per month | B (check all) | D (reports only, ~1 % reported, est.) |
|---|---|---|
| 1,000 images | Free tier | Free tier |
| 10,000 images | USD 29 | Free tier |
| 40,000 images | USD 99 | Free tier |
| 100,000 images | USD 99 + 60,000 × 0.002 = USD 219 | Free tier |
| Plus 30 s videos | +15 ops each | +15 ops per reported video |

| Item | Estimate |
|---|---|
| Stateless proxy (B) | EUR 5–20/month hosting on existing infrastructure, plus signing-key management, a DPIA and processor contracts; the legal work costs far more than the hosting |
| Jev on reported text/images | Negligible (USD 0.042 per million input tokens) |
| On-device: Moderator / Toxic | 9 MB / 104 MB download; well under 100 ms per item; negligible battery |
| On-device: Shieldstral 3B | about 2.3 GB download; seconds of full CPU/GPU per post; noticeable battery and heat; not a default |
| On-device: Apple SensitiveContentAnalysis, C2PA reader | No model download; negligible |
| Human review (D) | 5–15 min per report. At 1,000 active users and 5–20 reports/month: 1–5 hours/month. Owner plus one trusted reviewer |
| Human review (B) | None possible for proxy flags (stateless); disputes would be unresolvable |

## 9. Recommendation

**Primary: Option E (report-first hybrid). Never B by default; no client-side CSAM scanning.**

**Now (before launch):**

1. Withdraw the "required AI analysis of private-post media" item in trust-moderation.md; state in
   the privacy policy that private posts are not scanned on servers or devices for SocialHub, and
   that a recipient's report discloses that one post.
2. **D:** run Sightengine `genai`, Jev and (once approved) server-side CSAM hash matching on reported
   private posts; results to the reviewer only; visible label or removal only after human review;
   Art. 17 statement of reasons to the author; outcome to the reporter (Art. 16).
3. Report reasons include "fake / AI image of a real person" and "intimate image shared without
   consent", with priority review. Add a web notice form for people outside the audience (NCII
   victims).
4. **Self-labelling:** a "Made with AI" toggle on private (and public) media; the client reads
   C2PA/IPTC AI metadata before stripping it and pre-selects the toggle, which the author can
   change. Nothing leaves the device.
5. **Structural limits:** cap met/close-friends audience size; no re-share or forward of private
   media; rate-limit new "met" connections; block and remove-from-audience everywhere.
6. Write the risk assessment and DPIA now (useful under GDPR and any CSA Regulation outcome).

**Later (next 3–6 months):**

7. Recipient-side nudity blur with "show anyway" (Apple SensitiveContentAnalysis on Apple devices;
   a local model on web for parity), default on for younger users.
8. Message franking so reported content is verifiable.
9. Optional local nudges for authors (Toxic/Moderator if the licence is accepted; Shieldstral only as
   opt-in on capable devices).
10. If ever wanted: an explicit, per-post "Check this photo with SocialHub before sending" (B as an
    author's choice), with a signed label bound to the media hash. Not default, not required.

## 10. Decision points for Marco

1. Withdraw the question-7 rule "required AI analysis/labels for private-post media"? (Yes recommended)
2. Run AI-generated detection (Sightengine) on reported private posts? (Yes)
3. Show "AI generated" on a private post only after human review, never from a detector alone? (Yes)
4. Add author self-labelling plus local C2PA/IPTC detection? (Yes)
5. Refuse client-side CSAM hash scanning? (Yes)
6. Never make a pre-encryption proxy check mandatory? (Yes)
7. Cap private audience size? (Yes; proposed number to be set, for example 150)
8. Block re-sharing of private media? (Yes)
9. Accept the Desert Ant source-available licence and telemetry for optional on-device nudges? (Open; not needed for launch)
10. Commission the lawyer review of the [Lawyer] points, in particular the ePrivacy/TDDDG classification? (Yes)
11. Set the minimum age (still "[minimum age]" in the draft terms)? (Needed; see below)

## 11. What would change the recommendation

| Trigger | Change |
|---|---|
| Minors allowed on the platform (minimum age below 18) | Recipient-side nudity blur and grooming nudges become launch requirements; no adult–minor "met" links without extra checks; reconsider default-on local nudity warnings for senders who are minors |
| CSA Regulation adopted with risk-mitigation duties | Re-run the risk assessment; likely age assurance and stronger reporting, not scanning, given the Parliament position; if a detection order regime for E2EE passes, get legal advice before any change |
| Lawyer says met/close-friends posts are telecommunications under § 3 TDDDG | Strengthens the case against B; D stays, since the participant discloses |
| Growth (for example over 50,000 users or large audiences) | Lower audience caps, behaviour/metadata signals (report rates, connection velocity), more reviewers; possibly online-platform duties if audiences become semi-open |
| Repeated incidents that reports did not catch | Revisit opt-in B or stricter structural limits, not mandatory scanning |
| A reliable open on-device AI-image detector appears | Move detector-based hints into C (author-side, local) |
| CJEU strikes down the DPF | Prefer EU-only processing: Sightengine Enterprise region pinning, an EU alternative to Jev, or local models for reported content |

## Sources

All sources are linked inline and were accessed on 2026-11-27. Earlier findings are reused from
[moderation-and-csam.md](moderation-and-csam.md).
