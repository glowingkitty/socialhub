# Trust and moderation specification

**Status:** Initial draft; feature details remain proposals pending clarification.

**Update 27 Nov 2026:** public-post moderation (text, images, video keyframes; Jev as in OpenMates, held for a person while no provider runs) and reports (a private post's report discloses only that post's key) are implemented; see [posting.md](posting.md), the draft [Community Guidelines](../legal/community-guidelines.md) and the [moderation and CSAM report](../reports/moderation-and-csam.md). Automatic account sanctions remain unapproved and are not implemented.

This document organizes the trust, safety, moderation, and anti-advertising ideas from the [original SocialHub notes](./source-notes.md). The actions and thresholds below are user proposals awaiting product, privacy, and operational decisions; recording them does not endorse or authorize automatic punitive action.

## Confirmed v1 scope and future communities

The approved v1 includes validated account setup with profile-image checks through Sightengine and an LLM, People, public and private Posts, end-to-end encrypted one-to-one and group Chats, and basic Events. Communities are excluded from v1 and may be considered later. Community governance is outside v1; the enforcement behavior of v1 profile validation and content moderation still needs to be defined.

Reference: Reddit assigns community-rule enforcement to moderators while retaining platform-level enforcement and responses to moderator misconduct. Its [Moderator Code of Conduct](https://redditinc.com/policies/moderator-code-of-conduct) is an example of distributed human moderation with platform oversight, not evidence that volunteers remove the platform's workload or guarantee healthy communities.

Communities are deferred beyond v1 while the already scoped group chats remain. Community creation, membership, rule setting, moderator appointments, and community-level disputes are therefore future work. Public profiles/posts and any public event surfaces still need their own moderation/reporting design. Group membership/admin tools also remain necessary under the group-chat scope.

Sightengine plus LLM profile-image validation is an approved v1 capability. Exact checks, provider capabilities, privacy disclosures, error handling, and enforcement outcomes remain unconfirmed. The external-processing privacy boundary is explicitly open; provider configuration and actual image processing are outside the current specification exercise. Adding validation does not confirm the original automatic account-deletion proposals.

## Content boundaries

The service is proposed for human members and would prohibit company accounts, paid advertising, sexual harassment, spam, hate, racism, sexism, intolerance, criminal content, and violent media. Precise policy definitions and contextual exceptions have not been supplied.

AI is proposed as a moderation and labeling tool. Uploaded images, videos, and linked-video thumbnails could be checked and visibly labeled as AI-generated, and members could hide such media. This conflicts with the broader “humans only, no AI” promise and needs a policy decision.

Interest tags (docs/specs/interests.md, implemented 2026-11-28): curated interests are
pre-approved; every custom tag, public or private, is checked by Jev (context `interest_tag`)
before it is saved. Only a clear block of a public tag counts, as a rejected attempt (three
within 7 days are a strike, posting.md "Strikes"); uncertain answers and private tags are rejected
without one. Results: docs/reports/interest-tags-moderation.md.

## Public and private handling

**Current rule (owner decisions up to 19 Dec 2026; supersedes the original question 7 follow-up, which also proposed AI analysis of private-post and selected chat images):** only **public** post, event and project media go to an outside service (Sightengine and Jev for safety, nudity and AI detection), and only once Post is pressed with Everyone as the audience, never while drafting. Posts for people you met or close friends, chats and **every profile picture, background and group photo (public or private)** are never sent to any outside service: private media are end-to-end encrypted and checked only on the device where noted; public profile pictures and backgrounds get only the known-CSAM fingerprint lookup (PDQ computed on our server, docs/specs/profile-images.md). Private and chat content is handled through reports.

| Surface | Visibility/encryption proposal | Moderation proposal | Proposed consequence |
|---|---|---|---|
| Public posts | Public; cleartext or server-encrypted | Scan all text, image, video, link, and open-graph content before publication. A lightweight screen would escalate suspected harm to a more capable check. | Detected harm blocks and flags the post, notifies the member, and issues one strike. Three strikes automatically block the account. |
| People-I-met and close-friend posts | End-to-end encrypted, text and media | Superseded: no AI analysis, no labels and no safety scan; nothing is disclosed to a processor. Report-based only (a report discloses that one post's key). | Original strike/removal proposal remains unapproved; detector scores alone do not establish harmful intent. |
| Group chat | End-to-end encrypted | Admins may delete messages/remove members. An admin report would submit the relevant material for anonymized AI safety processing. | The notes propose an automatic strike when the scan finds a violation; no separate confidence threshold or review is specified. |
| One-to-one chat | End-to-end encrypted | No routine content scan is proposed. A participant may disconnect and block the other member. | No strike path is specified. |
| Unknown-person message request | Sender may have to reveal a private profile if the recipient enables that setting | Earlier automated-screening proposal is superseded for v1 by no automatic chat scans; any future opt-in design needs an explicit disclosure policy. | Do not automatically delete the message. Recipients may disable requests or restrict them by age range. |

The public-post pipeline mentions checking whether content is designed to provoke or anger people, but gives no enforceable definition. Any such signal remains a proposal and must not be treated as proof of a violation.

### Revised public-post and request ideas — 2026-10-11

The revised mindmap proposes running Jev over every public post to flag possible hate, harassment, illegality, inflammatory framing, ads or promotion, and potentially misleading claims. It suggests rejecting obvious ads, allowing personal project promotion, tagging possible promotion for reader-controlled hiding, and offering further research for disputed claims. None of these is a settled policy or a validated classifier. A topic preference must not silently become viewpoint suppression. A public post's original text, any machine translation and any model-generated tags must remain distinguishable; translations and claims checks can be wrong. Before launch, define which findings merely label, which block publication, and which require human review and appeal.

The notes also ask whether private E2EE posts need broader routine moderation to reduce misuse. That is unresolved and cannot be implemented by silently uploading private captions, audience keys or whole threads to Jev. Current confirmed boundary remains: required AI-origin analysis of selected private-post images/videos before distribution, report-triggered disclosure for private text, and no automatic chat scans. If local inference is explored, model size, update integrity, device capability, bypasses and what the service can actually enforce need evaluation.

For unknown-sender chat requests, an optional video challenge (read prompted text and move one's face) is proposed as an additional trust signal. It cannot prove identity or eliminate synthetic-video risk. The request UI may communicate completion status only after the member has chosen the disclosure; raw video handling, deletion, appeals and accessibility alternatives are open. Age-range request gates and daily/weekly digest notifications are product controls, not substitutes for report/block tools.

An outer Fediverse feed would import remote content and identities with different moderation and deletion controls. Treat federation as a separate later policy surface, not as a way around SocialHub public-post checks or the no-company/no-ads promise.

## When to specify and implement the processing pipeline

Latest sequencing recommendation: decide architecture-affecting privacy and publication boundaries now; implement the account/chat foundation first, and finish the full post-processing/moderation pipeline before enabling posts. Real profile checks are an earlier exception because validated profile completion is already in scope. This does not authorize a provider integration or complete the ten-question interview.

The small contract needed before foundational work is:

- Confirm what each processor may receive for public media, private-post media, profile images and explicit reports/manual scans. Chats, owner-only contact media and shared meeting photos do not enter an automatic scanning path. Private-profile verification disclosure is still a decision to settle before real-image processing.
- Keep processing status separate from policy outcome and AI-origin label. Candidate processing states are queued/running/succeeded/retryable-error/terminal-error; candidate policy outcomes are pending/allowed/review/rejected. AI-origin probability is separate: a likely AI-generated social image can be allowed and labeled rather than automatically treated as unsafe. Exact enums are not selected.
- Decide which required checks block publication/profile completion and what a user sees while processing is unavailable. Recommendation: required checks remain pending/error with retry; an outage is neither approval nor proof of a violation.
- Bind policy/model version, exact rendition, object/revision and integrity evidence to results. Resizing, transcoding or thumbnail generation after a check may invalidate that result for changed bytes. Public and private finalization must preserve the agreed receipt-verification boundary.
- Define isolated processing permissions, temporary plaintext retention/deletion, authenticated callbacks, idempotency and bounded retry/quota charging. The processing service must not receive account, audience, scope or whole-discussion keys.

CLI/minimal-web account and chat tests may initially use clearly marked adapter test doubles. Real Sightengine/LLM checks must replace them before validated profile completion is considered implemented. Final provider thresholds, escalation queues, appeals and operational moderation tools can follow the chat core, but must be decided before the affected production enforcement or post publishing starts. Original automatic account-deletion and strike proposals remain unapproved; introducing provider calls does not authorize them. See delivery/testing for the proposed phase order.

## Face and identity proposals

A private profile would require a visible photo of the member’s human face. That photo would remain encrypted and visible only to people the member has confirmed meeting, with separate proposed request-time disclosures. How the checks operate, and whether they involve any separate disclosure to a server or provider, is unresolved.

The proposed checks are:

- AI-generated-image detection on the face photo.
- Reverse-image search to find a photo already available on the internet.
- Comparison of four uploaded face photos as a possible trust-level signal.
- Face or video detection to confirm that a photo is accurate.
- Three trusted connections confirming that they met the member in real life as another possible trust-level signal.

The notes propose immediate account deletion, email blocking, and a refund if AI generation is detected. For a reverse-image match, the first upload would be rejected with a clear warning; a second matched upload would trigger account deletion, email blocking, and a refund. These are unapproved punitive proposals. Confidence standards, human review, consent, retention, accessibility, lawful exceptions, impersonation handling, and appeal/reinstatement paths are all unresolved.

“Reverse-image match” is not necessarily proof of fraud: the member may own or have legitimately published the image. The product specification must define how such cases are handled before enforcement is considered.

## Trust levels

The source suggests a level-based system but does not settle its structure. Candidate signals are a paid account, three trusted real-world connections, four photos of the same face, and face/video verification. It is unresolved whether these signals produce separate badges, cumulative levels, access rights, ranking effects, or simply internal risk indicators.

Payment and social endorsements do not by themselves establish identity or good behavior. The meaning shown to members must be defined to avoid implying guarantees the system has not established.

## Spam and automated enforcement

A daily post limit is suggested but has no value. A spam-report option could trigger automated analysis after multiple reports, but “multiple,” the analysis threshold, and the resulting action are unspecified.

The only numeric safety thresholds proposed in the notes are separate:

- Public posts: each detected harmful post yields one strike; three strikes automatically block the account.
- Reported private posts: each confirmed harmful post yields one strike; the third strike automatically blocks the account; strikes expire after two years.
- Reverse-image face checks: reject the first matched upload; a second matched upload after warning would trigger account deletion, email blocking, and refund.
- Public profile promotion checks: reject a violating image or description; the fifth attempted violation would trigger account deletion.
- Accounts confirmed as promotional: hide them from search and nearby discovery until they comply; no response within one month would trigger account deletion and refund.

Decided since (owner decisions, 30 Nov 2026; docs/specs/posting.md "Strikes" is the current
rule): strikes are shared across surfaces and last 30 days; a single public post rejected before
publishing gives no strike (three within 7 days give one, a threat at once); a confirmed report
gives one at once with an email and in-app notice; three strikes suspend the account until a
person reviews it, and no account is ever deleted automatically.

The notes do not say whether strikes are shared across surfaces, what “blocked” means, who can reverse it, or whether enforcement occurs only after a human review. No threshold should be merged with another by implication.

## No-ads and promotion policy

The proposed baseline is no paid ad posts, no advertiser influence over feed placement, no company accounts, and no company logos or products in public profile images. Public images may instead contain art, design, wallpaper, faces, photography, buildings, and similar personal imagery. Private profile images must show the member’s face.

Members could report an account as promotional. Automated analysis that confirms the report would hide the account from search and nearby discovery and notify the member. Visibility would return after compliance; the notes propose deletion and a refund if the member does not respond within one month.

Public profile images and descriptions would also be screened before acceptance. A rejected member could revise them, but the proposed fifth violating attempt would delete the account.

Explicit exceptions are known-person/influencer profiles and project posts containing text, images, or video that may resemble advertising. The dividing line among personal promotion, commercial influence, a project, a creator, and a company is unresolved. Sponsorships, affiliate links, fundraising, event promotion, marketplace activity, and repeated self-promotion are not addressed.

## Evidence and privacy model

Private content is proposed as end-to-end encrypted, while report-triggered moderation requires a participant to submit some content or evidence. The system must define exactly what a report contains, who can decrypt it, whether surrounding context is included, how the reporter and accused person are identified, how evidence is protected and retained, and whether “anonymized” processing is technically and operationally possible.

Comments are confirmed as required during question 9 discussion. Their report evidence must distinguish the reply author from ancestor authors and bind the exact selected post, revision, parent and policy. Recommend selected plaintext plus verifiable authorship and, where needed, narrowly scoped context; never disclose ancestor keys, another post key, or an audience key. One candidate is a canonical signed payload carried inside normal encryption and selectively revealed on reporting. A ciphertext signature alone does not authenticate arbitrary supplied plaintext. Because the latest proposal already gives every private post/reply an independent random key, a narrowly authorized report may disclose only the selected post key when that evidence format is approved. These constructions need review and imply transferable evidence; neither a signature nor AI analysis proves complete context or the latest revision. Comment removal powers, visibility after membership changes and enforcement remain open.

The unified post/reply proposal reuses moderation and media pipelines according to each record's actual visibility. It does not authorize routine plaintext scanning of private reply text. Reporting one reply must not disclose a discussion-root or ancestor key, and report processing does not change the private-media disclosure rules above. Normal thread/feed views must not expose unauthorized content to provide a report button. Reporting already-held evidence after losing ancestor or membership access is a separate intake-policy decision, not automatically prohibited. Root-owner thread controls, commenter deletion rights, per-user blocking and descendants of removed posts remain separate unresolved policies. Thread participation alone never discloses private profiles or owner-only contact records.

Connection notes and their optional photos are described as never scanned and always end-to-end encrypted. They should therefore remain outside moderation scans unless a later, explicit reporting design changes that requirement.

Location, age, orientation, face data, social graph, and trust signals are sensitive inputs in the proposed discovery and verification systems. Collection, access, retention, deletion, and inference boundaries are unspecified.

## Decisions still required

Required media analysis does not authorize blanket private-content access. Public and private-post media take explicitly disclosed analysis paths; chat/contact data does not. Manual chat scans disclose only the selected media after an informed action. A scanner outage leaves required media publication pending; it is not evidence that the image is safe or human-made. A signed result must match the exact media a recipient decrypts; see [the security boundary and receipt limitations](security-privacy.md#verification-and-private-content-processing).

Current primary-source findings, checked 2026-09-27:

- Sightengine's [AI detector](https://www.sightengine.com/docs/ai-generated-image-detection) returns a score, not proof of origin. Preserve uncertainty and evaluate false positives/negatives; user-declared AI content may be labeled as such independently of detector confidence. Do not advertise perfect detection or automatically delete accounts solely from this result.
- Its [retention policy](https://sightengine.com/faq/data-retention-after-processing) deletes normal inputs after processing, but some features retain files; Upload API inputs persist for up to 14 days. Do not promise every private scan is immediately erased. Select the processing route deliberately and establish SocialHub's temporary-file cleanup separately.
- Default [processing locations](https://sightengine.com/faq/data-processing-location) can include the EU, Canada and US; regional selection is an Enterprise feature. Any stronger location/retention promise needs verified provider configuration.
- [Operation accounting](https://sightengine.com/faq/what-is-an-operation) counts `genai` as five operations per analyzed image/frame, and video usage scales with sampled frames. The original notes specify message/upload limits but no numeric manual-scan allowance. Define scan budgets using duration/model cost, not a claim that every file costs one operation. Provider facts require rechecking before implementation.

- Write enforceable definitions for prohibited harm, harassment, spam, provocation, advertising, company identity, and AI-generated content.
- Decide whether automated systems may block content, issue strikes, hide accounts, or delete accounts without human review, and set confidence/escalation thresholds for each action.
- Define notice, evidence access, appeals, reinstatement, refund timing, strike visibility, strike expiry, and remedies for false positives.
- Define how reports from encrypted surfaces disclose content and context while limiting access and preventing fabricated or selectively cropped evidence.
- Decide how compromised admins, coordinated reporters, malicious connections, and repeated false reports are handled.
- Reconcile encrypted private face photos with server-side AI detection, reverse-image search, face comparison, and video verification.
- Define the approved Sightengine plus LLM checks for v1 account setup. Exact provider roles and the LLM provider/model are undecided; Gemini and Jev remain original candidates. Reverse-image provider selection is also open. Do not submit real user images or configure providers until the external-processing privacy boundary is agreed.
- Define model evaluation, bias/error measurement, age/accessibility accommodations, audit records, and operational review queues before enabling automated enforcement.
- Resolve whether linked content and thumbnails are scanned, cached, labeled, blocked, or merely linked.
- Specify AI-crawling protection and how it interacts with opt-in search-engine indexing of public posts.

Question 10 confirms public replies as the default, including beneath private parents. Apply processing based on the reply's own selected audience: public reply text/media follow public-post rules; private reply text is not routinely disclosed, and private media retains the agreed AI-analysis boundary. A public reply must not automatically attach private parent text/media or private profile fields as moderation context. A generic username/time notice contains no reply evidence for a notice-only reader. Parent readers may see these notices without body access, as explicitly confirmed; this is not authorization to disclose the body in report, notification or preview paths. Recommend a conspicuous public-audience indicator and no automatic private-parent quotation. Detailed moderation outcomes/appeals remain unselected and need resolution before real enforcement.
