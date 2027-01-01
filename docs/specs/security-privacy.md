# Security and privacy

> **History.** This is the design discussion from before the app was built. For what the code does today, see [Privacy and encryption](../privacy/README.md).

Status: initial specification, awaiting interview decisions. Sources: [original notes](source-notes.md) and [decision log](README.md#interview-and-decision-log).

## Confirmed direction

Chats, owner-only contacts and private post text must be end-to-end encrypted. Encrypted private profiles are part of the requested backend/CLI capabilities. The service stores private ciphertext without routine decryption authority. The question 7 follow-up requires analysis of private-post images/videos before encrypted storage/distribution: that media is explicitly disclosed to the processor, so an unqualified endpoint-only claim for all private posts is not valid.

The OpenMates codebase may supply useful implementation patterns, but its trust boundary must be examined before considering reuse. No cryptographic protocol or library is selected by this document.

Question 2 confirmed an early incremental prototype with private profiles, one-to-one/group chats, private text posts, and a chronological feed. It is a milestone toward the full approved v1: validated account setup with Sightengine and LLM profile checks, People, public and private Posts, encrypted one-to-one and group Chats, and basic Events. The user explicitly requires security and audience/decryption implications to be worked through before implementation. Communities are outside v1, so their governance and membership design can wait; “we have met” connections and group-chat security remain in scope.

## Access model to establish during discovery

The user's request for maximum security needs an explicit threat model and discussion of tradeoffs, rather than an unqualified security promise. No decision has been made about whether the server may observe the social graph, post recipients, private circle labels, community membership, or read activity.

Define each of the following before choosing how keys and feeds work:

- Who qualifies to receive a post under its selected audience. Questions 3/8 establish that a community mention is a filter within the chosen audience and adds no cryptographic access boundary.
- What changes v1 access: mutual confirmation, in-person QR verification, addition to a private circle, group-chat membership changes, or device enrollment. Future community admission/removal semantics remain open outside v1.
- Who may decrypt past content versus new content after each change.
- What server-side delivery checks enforce, and what cryptographic checks still protect when ciphertext reaches an unintended recipient.
- What information a feed request and response disclose beyond encrypted post contents.

Question 3 example for a possible future community feature: Alex is both a met connection and a hiking member, while Sam is only a hiking member. A public post mentioning `@hiking` can be read by both. For a met-audience post, community membership alone must never grant Sam a decryption key or access. Question 8 confirms filtering inside the selected audience: another eligible met connection may be filtered out of that view but is not cryptographically excluded by the community tag. Communities remain beyond v1; a mention never shares an audience key with outsiders.

## Original data visibility proposals

| Data | Intended readers or treatment | Unresolved boundary |
| --- | --- | --- |
| Public profile | Everyone; creative, nonsexual avatar and username | Anonymous access, scraping controls, visibility options |
| Public posts | Public; plaintext or server-managed encryption; search indexing off by default | Indexing opt-in and access semantics |
| Private profile | Confirmed connections; required face image and chosen name | Minimal disclosure in requests, verification service access, per-field audiences |
| Met-circle posts | Accepted connections after key exchange | Connection versus confirmed-in-person relationship; historic access |
| Close-friend posts | Author-selected subset of met connections | Private circle membership and changes over time |
| One-to-one chat | Participating users and authorized devices | Requests from strangers, device enrollment, recovery |
| Group chat | Group participants and authorized devices | Join/leave history, administrator powers, key rotation |
| Shared meeting reminder/photo | Only the two people who connected; E2EE; never scanned | Editing, deletion, export, recovery |
| Imported/personal contact record | Only the owner and their authorized devices; E2EE | Import formats, local search, deduplication and linkage to SocialHub identities; never automatically shared |
| Phone/social links | Optional profile/contact fields | Default and per-field audiences |
| District/full address | District for met connections; full address for close friends | Explicit consent, updates and membership changes |
| Community mention | Access bounded by the explicitly selected post audience, per question 3 | Additional narrowing/discovery and membership are future work; communities are excluded from v1 |
| Location | Randomized on the client before sending by default | Precision, persistence, query leakage, visibility controls |
| Private-content report | Proposed disclosure for moderation | Exact evidence disclosed, user consent, retention, third-party access |

The original encryption section says met connections can decrypt “public posts”; this conflicts with the separate public-post definition. Interpret this as an unresolved wording issue, not a rule making public posts private.

### Home address audience (UI prototype, 2026-11-22)

The browser-local prototype applies this rule; the real backend must enforce it cryptographically:

- **Home address:** close friends only. End-to-end encrypted to the close-friends audience key; the server never sees it.

## Identifier, pseudonym and digest policy

Confirmed general requirement: use hashes or pseudonymous identifiers instead of actual user/post identifiers where doing so provides a reasonable security or privacy benefit with minimal performance and reliability impact. This is a design requirement to evaluate per use, not approval to hash every field or an implemented/benchmarked design.

- Prefer random, opaque, CSPRNG-generated resource identifiers, such as UUIDv4, for users/posts and other resources exposed through APIs, URLs and S3 object keys. Store UUIDs in a database's native UUID/binary representation where supported. Random identifiers reduce enumeration but are not authorization controls; every request must enforce its audience and ACL even when an identifier is difficult to guess. [OWASP IDOR prevention](https://cheatsheetseries.owasp.org/cheatsheets/Insecure_Direct_Object_Reference_Prevention_Cheat_Sheet.html), [RFC 9562 UUIDv4](https://www.rfc-editor.org/rfc/rfc9562.html#section-5.4).
- Plain SHA-256 of a sequential identifier, email address or phone number is deterministic, linkable and usually guessable by enumerating the small input space. A public salt does not fix those properties. Where a narrow operational need requires stable correlation in logs or between selected services, use a per-purpose keyed HMAC pseudonym, with explicit key custody/trust limits, versioned rotation and separation between purposes. This limits correlation outside that trust boundary; it does not make a person anonymous to a backend that has the key or an identity mapping. [RFC 2104 HMAC](https://www.rfc-editor.org/rfc/rfc2104.html).
- Store a hash or keyed verifier for high-entropy bearer tokens when the service only needs equality verification, so a storage leak does not expose immediately usable tokens. Do not replace encryption or decryption keys with hashes. Short OTPs and human passwords need their own rate-limited and password-specific protections, and a hashed identifier must never be accepted as authentication or bearer authority.
- Public-key fingerprints and signed ciphertext digests are useful for key comparison and integrity when their scope and canonical context are defined. Avoid publishing hashes of plaintext media or content in URLs, manifests or logs: predictable files and messages remain vulnerable to dictionary matching and cross-context correlation.
- Authenticate every reference and its context, including parent object and revision where applicable, and authorize the resolved object independently. A random ID, digest or HMAC does not make an object reference a bearer capability unless a separately designed capability scheme explicitly says so.

This policy does not decide whether the backend may observe the social graph, audience relationships or other metadata. That earlier metadata question remains open; question 9 selected the post envelope, and question 10 confirms independently selected reply-author audiences plus limited reply placeholders for parent-authorized readers. Candidate benefits and costs must be measured in the eventual design; no implementation or benchmark is claimed here.

### Mutual-connection hints (implemented, 2026-11-27)

"You've both met" is computed on the viewer's device from salted, truncated hashes of the
profile owner's active connections, sent inside the end-to-end encrypted peer card (format in
docs/specs/rate-limits.md, "Mutual connections").

- The server learns nothing new: the hints are sealed to the recipient, and it sees only a
  larger card whose size falls in a padded bucket (multiples of 32 hints).
- No one receives another person's contact list in the clear. The recipient learns the
  intersection with its own active connections and the padded size bucket. Because the
  recipient knows the salt, it could also test whether any account id it already knows is among
  the sender's connections; that is inherent to this simple scheme. A proper private set
  intersection (PSI) is the later upgrade that removes it.
- Only active connections receive hints; pending-request peers and strangers get none.
  Close-friend status is never included: close and met connections are treated alike.

### Private profile behind the QR code (implemented, 2026-11-28)

The connection QR code carries the issuer's id and a 32-byte profile key; the scanner fetches
the issuer's end-to-end encrypted private profile (photo, name, messengers, phone, email, home
city and address as the owner chose) and prefills the contact. Full design:
docs/specs/private-profile.md.

- The server stores one signed, padded ciphertext per owner and never holds the key; it learns
  the owner id, the version time, a 1 KiB size bucket and who fetched when.
- Readers: whoever holds the key and either a valid connection code or a connection/pending
  request with the owner. Active connections receive the key in their peer card. The owner's
  devices open a copy sealed with the master key (protected by the login method); guests keep
  it in the device journal.
- Revocation is limited: everyone who ever scanned keeps the key until the owner rotates it
  (`profile_key_rotate`), and what they already saved stays with them.

## Identity, authentication, and devices

Question 5 confirms mutual consent for “we have met” requests entered through QR scans, opened links, or in-app profiles. Remote profile requests must work without an in-person scan. Consent to share and verification that an encryption identity belongs to the expected person are distinct; accepting an account name alone does not establish the latter.

The user proposes encrypted key packages referenced by QR/link ID and a fragment secret, inspired by OpenMates sharing, and asks whether to use Signal instead. These proposals require comparison before protocol selection. The architecture recommendation must preserve the distinction between an invitation secret, public identity/key-verification material, recipient-bound encrypted content keys, and long-lived account/chat/post secrets.

Original proposals:

- Passkey or password; optional Apple sign-in.
- Prompt for stronger account security after signup.
- Users can create and switch between multiple accounts.
- A chosen/private name is supplied during minimal signup.

**Confirmed signup requirement, 2026-10-11:** Minimal account creation is free through CLI/web/Apple clients and requires confirmation of the account email during signup. For v1, send a random, short-lived, single-use code to that address and allow no active account or outbound requests until it is confirmed. Treat Apple sign-in as an additional authentication method, not an email-verification bypass. Code issue, resend and verification attempts need bounded limits and non-enumerating responses. A code proves inbox control, not that an account is human or unique. Public profile visibility begins only after paid, validated profile completion. The current API/CLI prototype already has email-code issuance and code-required signup, but real provider delivery and abuse controls remain release work. [OWASP email verification guidance](https://cheatsheetseries.owasp.org/cheatsheets/Email_Validation_and_Verification_Cheat_Sheet.html).

The question 6 follow-up confirms email/password support and recommends passkeys with PRF. Advise password-only users to add OTP 2FA; exact OTP enrollment/recovery details remain open. OTP verifies a login factor and must not be treated as the content-decryption secret.

### Password reset and encrypted history (December 2026)

**Policy.** The encrypted identity and account master survive a password reset. SocialHub
requires a recovery-specific email code plus proof of a recovery method that can unlock the
current master. A verified passkey uses PRF on the client to unwrap the master. An unused
backup code or the saved recovery key unwraps its own encrypted copy of the same master.
For TOTP, start on a signed-in device, or link a new device to an already signed-in one
through the encrypted pairing flow. Then use **Settings → Security → Reset with authenticator**
and give both the email code and the authenticator code. TOTP authorizes the operation.
The device supplies the encryption key.

| Recovery evidence | Outcome |
|---|---|
| Email code and a working PRF passkey | Replace the password wrapper. Keep the existing identity and recoverable encrypted data. |
| Email code and a saved recovery key | Rewrap the same master and replace the used recovery key. |
| Email code and one unused backup code | Rewrap the same master and consume that backup code as part of the update. |
| Email code and TOTP, with the master on this device or transferred by a linked device | Rewrap the same master. The TOTP time step is consumed. |
| Email code only, or all means of decrypting the master lost | Leave the old account and ciphertext intact. Explain that SocialHub cannot restore the encrypted history. |

Recovery accesses history that still has an encrypted copy and the necessary grants.
Messages that have expired, were deleted, or existed only on an unavailable device are
outside the guarantee. The account master and private signing keys never go to the
service in plaintext. Password reset preserves peer-verification pins and does not
replace the account identity or rotate the master. A manual remote sign-out stops a device's
service access under the device gate. Copies it already downloaded can still exist.

**Threat model.**

- **Mailbox compromise or address guessing.** A code is useful only for the operation
  that issued it. Forgot password reserves the same short-lived record and returns the
  same response for known and unknown addresses. Production delivery runs outside the
  response. Six-digit codes expire after ten minutes, have a five-attempt record limit,
  and are subject to address and network throttles. Their verifiers use a server-keyed MAC.
  A reset challenge on its own cannot become a login session. There is no email-only
  replacement of the password wrapper or permission to enroll factors.
- **Replay and races.** Passkey assertions must match the RP, challenge, account and
  enrolled credential. TOTP checks the last accepted time step under a database lock.
  Password reset grants expire, bind the factor and account revision, and require a
  signature from the current encrypted identity. The grant, password wrapper, password
  verifier and used backup code change in one transaction. Regenerating a batch invalidates
  all prior unused codes. A revoked passkey cannot finish a pending reset.
- **Database theft or credential theft.** Each backup code is independently random with
  256 bits of entropy. Separate derived values identify it, prove possession and open its
  wrapper. The provider receives only the short-lived email code. The server stores hashes
  of the backup proofs and the wrappers. It receives neither the backup codes themselves
  nor their decryption keys. A person with a backup or recovery code and an earlier copy
  of its wrapper may retain access to keys from that copy after revocation. A malicious
  endpoint or compromised application release can read plaintext on that endpoint.
- **Account takeover and impersonation.** Recovery uses the existing public identity.
  Reset and factor-change alerts notify the existing devices and mailbox. A waiting
  period improves detection, but an attacker with the only inbox can outwait it. SocialHub
  should decline recovery for an account with missing factors and no surviving encryption
  key. Support should have no manual bypass.

**Recovery key recommendation.** After three retained outgoing encrypted chat messages,
  offer a single dismissible card inside a chat. A recent notification prompt defers it
  for a day. The server records one claim per account. The same key remains available
  from Security settings at any time.

**Open decisions for Marco.** Decide whether to offer a separately named fresh-account
flow after explicit acknowledgement that the old encrypted history and verified
connections stay behind. This needs rules for the old email binding, username and
billing, public identity, peer warnings, and retention. Also decide whether to revoke
other devices automatically after a reset with theft indicators and whether to rotate
the master and device grants after confirmed compromise. A delay with device alerts, if
adopted, must have a cancellation path and must never grant the missing decryption key.
[NIST SP 800-63B-4, Account recovery](https://pages.nist.gov/800-63-4/sp800-63b.html#account-recovery).
[OWASP Forgot Password Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Forgot_Password_Cheat_Sheet.html).

### Signup, invitation and message-request abuse controls

**Confirmed product boundary, 2026-10-11:** A free email-confirmed account is absent from in-app people search/nearby/swipe/suggestions and cannot initiate a cold request from a directory profile. Its routes to a new connection are (a) a connection invitation issued by a paying member, scoped to that member, or (b) another member's SocialHub QR. The invitation or scan only starts a consent request; it does not create a met relationship, verify both identities, or release private profile/post keys. Free-to-free chat via QR and accepted conversations remain free. Only an active subscription plus completed/validated profile permits in-app discoverability and remote profile requests. Previously accepted chats and owner contact records persist if the subscription lapses.

The earlier five-new-recipient monthly cap for free cold requests is superseded because there is no free cold-request route. Recommended v1 controls:

1. Issue scoped, high-entropy, expiring connection-invite capabilities to paying accounts; bind each to the issuer and intended action, validate/redemption server-side, store only a token verifier and count issuance/redemption atomically in PostgreSQL. Keep bearer secrets out of URL query logs, referrers and analytics. A copied shareable invite or QR is a bearer locator, not proof of a real-world meeting. Prefer rotating or one-use QR tokens for chat initiation; an offline/static contact QR may save an owner-only contact, but later contact initiation still needs valid authorization and consent. Do not conflate a contact invite with an invite that sponsors a paid month.
2. Bound invite generation, redemptions, pending requests per sender/recipient and notifications. A payer must not be able to mint unlimited invitations for spam accounts; a free account cannot use a valid invitation to contact anyone other than its issuer. A QR request from a free account is allowed only for that QR's account, never as a general search privilege. After rejection, suppress repeat requests unless the recipient reopens contact. API checks, not a client `via_qr` flag, establish provenance. Dragonfly may cache limits but durable invite state and accepted request invariants belong in PostgreSQL.
3. Keep signup/OTP issue and verification budgets per account, network and short-lived coarse risk signal. Prefer risk-triggered step-up over universal CAPTCHAs or persistent tracking. Disposable email and payment are imperfect trust signals. Recipient controls (requests off, block/report, notification digest) apply to paid and free senders alike; a QR/invite never overrides them. First request text can remain E2EE and attachments can wait until acceptance. [OWASP anti-automation](https://cheatsheetseries.owasp.org/cheatsheets/Bot_Management_and_Anti-Automation_Cheat_Sheet.html), [business-logic abuse](https://cheatsheetseries.owasp.org/cheatsheets/Business_Logic_Security_Cheat_Sheet.html).
4. Measure reports per delivered request, accepted/rejected invitations, suspicious invite issuers, QR replay and false positives before choosing exact numeric limits. Paid discovery/request volume may still need a quota; payment and connection counts alone do not prove human behavior. Reports may disclose selected E2EE evidence with recipient action, while ordinary request bodies stay server-unreadable.

The current prototype has email-code required signup and mutual met requests, but it does **not** implement a separate E2EE message-request inbox, subscription-gated discovery or the scoped invite/QR request gate. Scope and numeric anti-abuse thresholds above are design recommendations, not tested controls.

Confirmed key lifecycle: generate a random account master once client-side during signup; credential-specific encrypted wrappers unlock that same master on subsequent devices/logins. It protects the owner vault, including independent audience keys and private receiving/signing keys, and is never exchanged with connections or disclosed to the backend in plaintext. Password/passkey changes rewrap the same master. Missing PRF, an unavailable wrapper or a failed key fetch must not silently create a new master. Deliberate compromise recovery is a separate migration. Password-derived wrapping needs reviewed memory-hard derivation and an authentication design that does not expose the vault-unlocking password to the service; [OPAQUE](https://www.rfc-editor.org/rfc/rfc9807.html) remains a candidate, not an adopted protocol/library. OTP does not prevent offline guessing of a copied weak-password wrapper.

If PRF is unavailable on a particular authenticator/client, offer the supported password unlock, existing-device approval or recovery route as applicable. Never silently generate new history/contact keys merely because a credential or PRF output is unavailable. Password reset without an existing unlock/recovery path cannot restore keys the service does not possess.

### Owner-only contact data

The private contact book uses its own account-data key scope, separately from keys/grants intentionally shared with chat peers or profile audiences. Imports and external QR parsing occur on the owner's device; payload fields and contact photos are encrypted before sync. Do not send them to profile-validation services, moderation models or bulk contact-discovery endpoints as part of ordinary import. Locally searching or merging records does not authorize external plaintext processing.

Contact-book entries, mutual connection state, shared profile fields and a two-person meeting reminder are different objects. Granting a connection/profile key must not disclose owner-only notes or imported phone numbers. Shared contact-field features, if later requested, need an explicit separate sharing operation.

The same approved-device/recovery flow should restore the contact book as well as chats, with atomic versioning, key grants and authenticated record integrity. The server may still observe account routing, ciphertext sizes and access timing unless a stronger metadata design is selected; it must not read contact payloads.

Open decisions:

- Whether accounts share a login identity, billing identity, device identity, or recovery method.
- How a new CLI, browser, or Apple device becomes authorized to decrypt.
- How account authentication relates to possession of content-decryption keys.
- Detailed credential-only recovery and live-device enrollment after all devices are lost; losing the credentials themselves is a different case.
- Device removal, stolen-device response, and offline-device behavior.
- Exact QR ceremony and independent-channel UI implementing the question 6 verification decision.

## Keys and audience changes

### Question 6 discussion: history, recovery and verification

The user requires new web/CLI/native Apple logins to restore chats and strongly prioritizes reliable key handling. Question 6 confirms verification through trusted QR exchange and an optional “Verify connection” action for other contacts. The latest history requirement is bounded server retention and recent-history recovery from retained supported login credentials even when all devices are lost.

**Recommended separation, pending design review:** account authentication; authorization of a specific device; live messaging state for that device; and the account's encrypted recoverable history. A server login token is not a decryption secret. New devices get their own messaging state rather than copying another active device's state. Existing-device approval or a user-held recovery/unlock credential supplies archive access through an authenticated encrypted provisioning flow.

Retaining readable history introduces a deliberate security tradeoff: compromise of the archive's unlock material can expose retained messages even after their live transport keys have been erased. The archive must not retain old live protocol state solely to restore history. Separate identity/device authorization, versioned history-encryption keys and recovery credentials. A stolen device must not retain authority to sign arbitrary new device enrollments merely because it could read history.

Required recovery outcome: an existing password or an available enrolled passkey with working PRF locally unwraps the encrypted account key material and restores the retained recent window, without an old device or a mandatory extra backup secret. An optional high-entropy recovery method is additional protection. An email-only password reset cannot reconstruct keys the server never possessed. The [WebAuthn PRF extension](https://www.w3.org/TR/webauthn-3/#prf-extension) can support local encryption, but the same credential and compatible PRF output must survive; a device-bound passkey lost with every device does not. A login-only passkey with no usable PRF needs an explicit alternate unlock route. Any password wrapper needs reviewed offline-guessing resistance, independent of OTP authentication.

The recent archive uses separately encrypted message records/key grants, not saved live MLS epoch secrets. Older messages/files live on user devices after service expiry; temporary device-transfer packages must be encrypted to the receiving authorized device, authenticated and resumable, with their own short expiry. No surviving copy means no recovery of expired history. Posts, profiles and the owner-only contact book do not inherit chat expiry. Question 7 confirms 30 days of messages and 7 days of attachments for free server recovery.

Recovery authority and routine device grants must be scoped separately. A shared archive key alone must not authorize arbitrary new device identities. Define credential-wrapper updates, archive-generation rotation, revocation, rollback detection and recovery enrollment as part of the reviewed design; do not assume adding MLS solves them. Credential-only recovery intentionally makes those credentials a route to retained plaintext, and the archive weakens forward secrecy for the content it retains. The service must never receive a usable password-derived wrapping key or PRF secret.

**Device revocation** (status 2026-12-07: authentication revocation, the device gate and
sign-out of push/notification registrations are implemented in docs/specs/account-security.md;
archive-key, audience-version and master rotation are a follow-up there): revoke authentication and live membership, stop future device grants, and rotate the affected account's archive-key generation. Rotating a login token alone does not revoke a copied archive key. Already retained plaintext/keys cannot be recalled. Root identity/recovery compromise may require a visible reset and renewed peer verification; ordinary authorized device additions should preserve stable account identity where the designed credential chain supports it.

**What a safety code checks:** whether the peer identity used for encryption is the identity obtained through an independently trusted channel. It is not a password, a decryption key, proof of face accuracy, proof of account ownership by a named real person, or proof that two people met. The attack is substitution of an identity key on first contact, so encryption could work while protecting data for the wrong endpoint. [PQXDH authentication](https://signal.org/docs/specifications/pqxdh/#authentication).

**Confirmed question 6 direction:** use “Verify connection,” separate from profile-image validation and “we have met.” Display it while the current connection identity has not been independently verified, or again after a relevant unexplained identity change. A verified status can remain visible without demanding repeated comparisons on every normal login. Exact URL-flow UI remains open.

- A QR scanned directly from the intended person's trusted app can carry/pin their public identity fingerprint and spare the scanner a manual long-number comparison.
- An ordinary profile URL, forwarded QR image, or fingerprint fetched only from the same directory is not equivalent independent verification.
- A one-way scan authenticates the displayed identity to the scanner; it does not automatically verify the scanner to the other person. For mutual verification, specify a reciprocal scan or a reviewed pairing ceremony that binds both identities. Do not label both sides verified merely because one QR was scanned.
- For online-only contacts, the action offers an independent check through an already trusted channel: for example, compare the same connection code during a known contact's call, or exchange/scan verification material over an existing trusted messenger. Merely exchanging a code inside the unverified SocialHub conversation does not independently authenticate it.
- New-account device pairing and verifying another person's connection use distinct protocol purposes and payload types; their QR codes must not be interchangeable.

Question 6 accepts optional independent verification for ordinary v1 use, automatic local fingerprint checking where a trusted scan provides it, and explicit handling of changed identities. A stricter user setting remains a candidate rather than an additional confirmed v1 feature.

### Question 5 research and recommendation

Separate invitations, public peer identities, and private-content grants, as described in [architecture](architecture.md#question-5-recommended-connection-and-encryption-architecture). Per-chat/per-user storage encryption alone does not specify a secure changing-membership messaging system. No Signal/MLS library or key format is selected.

**URL fragments:** browsers exclude the fragment from the initial request, but JavaScript can read it. Thus `#key` avoids ordinary request-path exposure; it does not guarantee that the key never reaches a server or another party. A copied full link remains a capability. [MDN fragments](https://developer.mozilla.org/en-US/docs/Web/URI/Reference/Fragment), [Location.hash](https://developer.mozilla.org/en-US/docs/Web/API/Location/hash).

Candidate rule: invitations contain a locator, public verification information and optionally a narrowly scoped invitation secret. Full private-content keys are granted after consent to specific identities/devices and content scopes. This preserves consent even if an invitation is copied; it does not recover keys already shared with an approved recipient.

**Remote identity verification:** a signed prekey proves consistency with the supplied identity key, not that the directory supplied the expected person's identity. [PQXDH authentication](https://signal.org/docs/specifications/pqxdh/#authentication) treats identity authentication separately. First-key pinning and later change detection do not detect a substituted initial identity.

Question 6 decision: permit consent-based private sharing before optional independent comparison, with explicit verification state and key-change handling. A fingerprint in a link is independent evidence only if its delivery channel is independently trusted. Scanning one person's fingerprint must not imply both peers independently verified one another; account/device-roster authorization also remains open.

[Signal safety numbers](https://support.signal.org/hc/en-us/articles/360007060632-What-is-a-safety-number-and-why-do-I-see-that-it-changed) illustrate fingerprint comparison and key-change handling. [Signal key transparency](https://signal.org/blog/automatic-key-verification/) addresses inconsistent key-directory answers, not proof of real-world identity or every account takeover. Importing libsignal does not provide that hosted infrastructure to SocialHub.

The web app also has a trusted-code boundary: a compromised host can serve changed JavaScript capable of reading browser-held keys/plaintext. Keeping keys on the client alone does not defeat malicious client code. Native/CLI release integrity and endpoint compromise need their own threat-model treatment.

Candidate checks: copied/expired/replayed invitations, initial key substitution, unexpected identity/device changes, cross-account acceptance replay, grant scope/version confusion and local/browser secret leakage. Unverified first contact accepts initial-directory-binding risk under question 6; do not assert unconditional protection.

### Remaining audience/history decisions

The original notes suggest key exchange on accepted connections and group-like encryption for private post audiences. These are desired behaviors, not a protocol design.

Question 8 settles new met connections' historical access: enabled by default, configurable by the author. Open details include close-friend promotion history, grant/rotation transactions, device compromise, old-content retrieval after removal, and whether the service may learn relationships/audience metadata (the original question 9, retained as open). Close-friend labels and other recipients' rosters must not be displayed; key/content patterns can still reveal selective sharing by inference.

Distinguish stopping future access from removing copies already decrypted by a recipient. Deletion and blocking requirements must describe both server behavior and client behavior without assuming that a recipient's stored copy can be recalled.

### Persistent private-post encryption and access — questions 7–10

Confirmed direction: separate author-specific met and close-friend audience keys, exchanged only after the applicable authorization; public posts remain server-readable. Per-post-per-recipient grant fan-out is excluded. Question 9 selects one independently random post key wrapped once under the author's audience version. Direct encryption remains only an unselected comparison. Both expose obtainable covered posts if the audience key is compromised. Question 10 confirms that replies independently select their own author's public, met or close-friend audience, with public as the default. A private reply uses the same fresh-key and single author-audience-wrapper pattern; it does not inherit or cryptographically intersect the parent's audience. See the selected envelope design in architecture.

[HPKE, RFC 9180](https://www.rfc-editor.org/rfc/rfc9180.html), is a candidate reviewed building block for recipient audience-key grants, not a complete permission, identity, replay or recovery protocol. The author keeps historical versions in its recoverable encrypted account vault. Readers restore their own private account keys, unwrap durable authorized audience versions and decrypt persistent posts without an author device online. Do not use live MLS epoch state as this retained post archive or claim transport-style historical forward secrecy for retained readable content.

Rotation rules are security requirements for the recommended composition:

- Joining with history enabled (default) grants the permitted old met versions plus the current version. Joining with history disabled starts a new version shared with the whole now-eligible met audience; withholding older version numbers while giving the old current key would not enforce the cutoff.
- Removing/blocking an account rotates met access and, when applicable, close-friend access before more publication. Demoting a close friend rotates only the close-friend stream if they remain a met connection. Promotion history needs its own policy; met consent alone never supplies close-friend keys.
- Setting changes are recommended to affect subsequent admissions. Already released keys/plaintext cannot be recalled. Backfilling existing future-only connections requires a separate deliberate grant operation. A later history-enabled admission can share all old met posts; the off setting is not a permanent per-post exclusion marker.
- Generate fresh independent versions, not future keys derivable from a removed reader's old secrets. Keep old grants for legitimately retained access, subject to service deletion/revocation policy; do not place future secrets in an unbounded archive readable under a previously shared key.

Authenticate author/commenter, post owner, object type, opaque audience ID/version, membership sequence, recipient/account-key version, post/comment/parent ID, revision and media manifest as applicable. Authors/commenters must sign independently: every audience-key holder could otherwise forge valid symmetric ciphertext. Private signing keys must never be distributed with audience keys. Preserve unique nonces and versioned serialization across devices and commenters; per-device counters starting at zero under a shared key are unsafe. Require an explicit nonce/volume policy for the selected AEAD. Domain-separated derived keys isolate contexts but still need safe retries/revisions within a context.

Selective reports must not disclose an audience root. A signature over ciphertext plus an unverified plaintext claim is insufficient to prove which plaintext was authored. Candidate: sign canonical plaintext and bound context, then encrypt that signed payload; a reporting client discloses the selected content/context/signature for verification against authenticated historical signing authority. This creates transferable evidence and does not prove full context, latest revision or server publication. An individually derived object key with signed ciphertext is another candidate for narrow verification, never a reason to expose a shared root. Final reporting format remains subject to review.

Serialize membership transitions and publication; use accepted sequence rather than device clocks for history cutoffs. Persist new version/grant readiness atomically, reject stale-author-device publication and retry safely after synchronization. Rollback/equivocation by a malicious service requires explicit detection and trust assumptions beyond normal server transactions. An initial substituted public key remains a risk for unverified contacts under question 6; signatures under that substituted key do not establish the intended person.

Revoking a recipient device that held shared audience secrets requires more than rotating that account's wrapper: affected authors' audience versions must also advance for future content, with new grants encrypted only for renewed authorized recipient keys/devices. Coordinate this through authenticated revocation/key-version events and reject publication against known stale versions. This larger rotation cost is part of the chosen audience-key tradeoff. Historical keys/plaintext copied by the removed device remain exposed.

Server ACLs still protect feed entries, ciphertext, grants and media URLs. They may filter more narrowly than encryption, but must not be described as cryptographically denying an audience-key holder access to obtainable same-version content. Keep close-friend labels and other reader rosters out of client-visible manifests; do not promise that recipients can never infer selective sharing.

Comments are required. Each reply starts with the explicit public default and may instead select its author's met or close-friend audience. Each private reply has a fresh random content key wrapped once under that author's selected audience version. Public replies remain server-readable. Public replies beneath private parents and private replies beneath public roots are both allowed; co-participation grants no private-profile or contact access.

This composition deliberately does not enforce an ancestor-audience intersection. A reader eligible for Bob's audience can decrypt Bob's private reply ciphertext if obtained even when that reader cannot decrypt Alice's parent. Server authorization must still prevent unauthorized retrieval and avoid disclosing parent content, but it must not be described as cryptographic ancestor confidentiality. No strict-intersection, exact-cohort or per-post-per-recipient grant system is required. Validate immutable root/parent chains and bind author, audience, parent/root, revision and media references to signatures and AEAD.

Example: Alice publishes a met-only root; Bob, who has met Alice, publishes a met-only reply. James has met Alice but not Bob, so he decrypts Alice's root, sees a placeholder containing Bob's public username and the reply timestamp, and cannot decrypt Bob's reply body. If Bob publishes the reply publicly, James can read it and access only Bob's public profile. The placeholder intentionally discloses reply activity but never body/media previews, private profile fields, audience labels, recipient rosters or keys.

Only readers authorized for the parent receive its unreadable-reply placeholders or thread activity notices. Do not expose the private root, its existence through these notices, or its content to outsiders. Whether a public reply beneath a private parent may be discovered or opened independently outside the thread remains unresolved; this follow-up does not block account/chat work. Because public reply plaintext can reveal context, show a conspicuous audience notice before publication beneath a private parent and never auto-quote or preview private parent content into the public reply. Public remains the default.

Reply history and revocation follow the reply author's chosen audience versions. After removal, later private replies, edits and media revisions need fresh keys under rotated versions that exclude the removed reader; updating a wrapper cannot revoke a copied content key. Historical post keys and authorized unwrap paths persist for credential recovery and missed-feed synchronization according to that author's history policy. An author-only recovery wrap grants only that author's content, not ancestor access. Cached key possession is not proof of current service entitlement, and an uncached key is not proof of ineligibility.

Persist authenticated author-audience policy evidence so valid existing grants do not depend on a live author. Ordinary version checks must exclude removed members from that author's future publications; future-only admission withholds old versions. Test rollback, stale writes, forged candidates and offline pending states; independent freshness/equivocation defenses remain a review topic. The proposed service sees routing/access metadata needed for the confirmed public-username/timestamp notices; the broader social-graph retention/visibility decision remains open. Reader-facing payloads keep other recipient rosters and close-friend labels undisclosed. No cryptographic design can stop an authorized endpoint copying plaintext/keys or recall copies already disclosed.

Lazy grant fetching does not change key authority: authors encrypt audience grants to authenticated recipient public receiving keys. Recipient credentials unlock their own master-key vault, which protects the corresponding private receiving keys. Senders and the backend never need the recipient's secret master key. Fetch distinct missing grants/envelopes for authorized feed pages and protect durable local caches; avoid cross-account cache reuse, N+1 requests, and silent generation of replacement historical keys. Opaque references still expose post-to-audience/recipient routing to the server; that metadata decision remains open.

New grant creation/rotation needs an authorized key-bearing author client or correctly precomputed recipient-specific grants. Pending key setup while that author is offline must be explicit; a ciphertext-only service cannot invent encryption authority. This is separate from reading already stored posts/grants, which never depends on the author's availability.

Recommend stopping further service retrieval after disconnect/block, while acknowledging existing copies cannot be erased. Narrowed audiences/revised content need fresh scoped keys rather than rewrapping an already exposed content key and claiming confidentiality was restored. Making public content private cannot undo publication; making private content public requires an explicit client publication operation.

### Optional recovery requiring an independent secret

The user proposes an advanced option; default credential-based recovery remains confirmed. Candidate modes must have honest semantics:

- Default: password/PRF wrappers recover the private-data keys locally. An additional user-held recovery secret may provide another unlock route without being mandatory.
- Independent-secret mode: login credentials authenticate the account but do not decrypt the protected archive. A high-entropy user-held secret or an already unlocked authorized device supplies that capability. Store encrypted key packages on the server, never the independent secret itself, even wrapped under a login credential.

Adding an extra recovery wrapper while retaining password/PRF wrappers improves recovery availability, not protection against compromise of those existing unlock routes. Removing weaker wrappers is necessary for the stronger separation, but is not sufficient to erase historical exposure: rotate/migrate affected keys and account for retained device copies, snapshots and exports. A high-entropy PRF wrapper already has different guessing properties from a weak password wrapper; the independent-secret option changes trust/recovery assumptions rather than universally guaranteeing maximum security.

Exact scope remains open. Recommendation is one clearly described private-vault policy with separate contacts/posts/profile/chat subkeys, rather than a misleading account-wide security label over chat-only changes. If only chat recovery becomes stricter, say so explicitly. Persistent contacts are not deleted in either mode, but cannot be decrypted after loss of every applicable key. Do not force users of the default mode to save a separate recovery key or silently move them into the advanced mode. Prove an alternate unlock works before removing the last usable wrapper; warn in the relevant opt-in flow that credential-only recovery will cease.

### Post-quantum state in the UI (implemented, 2026-12-06)

Chats and calls describe their real encryption state. On the hybrid suite for every member they say "Post-quantum end-to-end encrypted"; otherwise they say "End-to-end encrypted" with a hint that the chat upgrades automatically. The flag comes from the shared core (`post_quantum`), never from a fixed string. Details, sources and tests: [post-quantum report §8](../reports/post-quantum.md#8-showing-the-state-6-dec-2026). The privacy policy lists what is covered and the gaps (Web Push, email).

## Verification and private-content processing

Private face-picture verification and reverse-image search still require a defined disclosure policy. The latest user direction explicitly requires AI analysis for images/videos in nonpublic posts. That media is disclosed to the chosen processor; later encryption does not make its full lifecycle endpoint-only. Do not give a processor account root keys, private-text keys or blanket access to the archive.

Profile media checks (owner decisions of 6, 11 and 12 Dec 2026): the public profile picture and the public background are checked on the server (Jev, Sightengine, known-CSAM hashes). The private profile picture, the private background and group photos are checked **only on the uploader's device** (Desert Ant face and nudity models; only basic licence telemetry leaves the device, enforced in code) and reach the server as SHA-256 digests, an optional App Attest proof from the official Apple apps, and end-to-end encrypted media. No server-side model, moderation provider or CSAM service ever receives them, and there is no client-side scanning. Web uploads stay unverified until peer confirmation. Details: [profile images](profile-images.md#private-picture-and-background-checked-on-the-device).

Reported private content requires an explicit evidence-disclosure design. Requests for server-side filtering, feed optimization, reminders, and summaries similarly need a defined data boundary. Meeting photos are specifically proposed to remain encrypted and never scanned.

Current upload boundary: chat files, owner-only contact media and shared meeting photos have no automatic content scans and are encrypted locally before storage upload. Public-post media is scanned for safety/moderation and AI generation before publication. Private-post images/videos are also disclosed for required AI analysis, then stored/distributed encrypted; separate safety pre-screening of those private media remains a policy recommendation to resolve, while report processing remains an explicit disclosure. Private text/captions and unrelated records are not included merely because a media file is checked. Original filenames, private thumbnails and other sensitive metadata remain encrypted in durable storage, with opaque object IDs.

Manual chat AI analysis is an explicit endpoint disclosure of the selected decrypted image/video. Explain the processor and data sent before submission, enforce usage authorization, and send no conversation history or content keys. Default results are visible to the requesting user. Reporting content likewise discloses selected evidence, not keys for an entire chat or post collection. A separate container/VM reduces operational exposure but does not conceal plaintext from its processor.

A signed scan result must be bound to the actual scanned rendition, object/revision, policy/model version and integrity digest. It does not by itself prove to the storage service that an opaque ciphertext encrypts those bytes. Candidate approach: recipients decrypt, verify the signed result and scoped digest, and withhold display on mismatch. This enforces matching labels in conforming clients while preserving client-generated media keys; it does not prove arbitrary ciphertext compliance to the server. Scanner-produced final ciphertext is another design but gives the scanner that media key and is not selected. Do not expose global plaintext hashes in public URLs/manifests. Provider classification still has false positives/negatives even when byte binding is correct.

See [trust and moderation](trust-moderation.md) for proposed policies and unresolved enforcement behavior.

## Reference review

OpenMates review is tracked in [architecture](architecture.md#openmates-reference). Source observations do not establish SocialHub's security properties or replace a threat model and protocol review.

Additional findings from the bounded local review on 2026-09-27:

- Recovery can wrap the same account master key under a locally generated recovery secret, with local unwrapping during recovery: RecoveryKeyTopContent.svelte (`OpenMates/frontend/packages/ui/src/components/signup/steps/recoverykey/RecoveryKeyTopContent.svelte:88`) and EnterRecoveryKey.svelte (`OpenMates/frontend/packages/ui/src/components/EnterRecoveryKey.svelte:189`). This is a candidate pattern to examine, not a selected SocialHub recovery policy.
- Web key storage distinguishes memory-only use from persistence when staying logged in: cryptoKeyStorage.ts (`OpenMates/frontend/packages/ui/src/services/cryptoKeyStorage.ts:66`). SocialHub still needs a device-storage threat model.
- The CLI prefers an OS keychain but includes a final plaintext-session fallback if other storage methods fail: keychain.ts (`OpenMates/frontend/packages/openmates-cli/src/keychain.ts:48`). That fallback should not be copied into a design relying on protected local key storage.
- OpenMates documents recovery without an available unlock path as destructive to client-encrypted data: account-recovery.md (`OpenMates/docs/architecture/core/account-recovery.md:49`). Its normal password and PRF wrappers can restore the master key on a fresh client when that credential survives. SocialHub explicitly requires this for retained recent chats; email-only reset is a separate case.

Rechecked CLI-pairing finding: the browser derives its bundle key from a short PIN and known token, then sends plaintext PIN, IV and ciphertext to the backend; the encrypted bundle contains the exported account master key. The backend therefore can decrypt ordinary data protected by that master key. No backend execution of the decryption was observed, and this does not establish access to separately protected hidden-chat data. This is a specific pairing-path defect, independent of the intentional AI/Vault processing path. See browser pairing (`OpenMates/frontend/packages/ui/src/components/settings/security/SettingsSessionsConfirmPair.svelte:127`) and backend storage (`OpenMates/backend/core/api/app/routes/auth_routes/auth_pair.py:312`). SocialHub must authenticate and encrypt provisioning to a new device's locally held private key using a reviewed construction; a server-known confirmation PIN cannot be its sole wrapping secret.

OpenMates is evidence that a CLI can perform local decryption against encrypted backend storage, not evidence that its current design supplies authenticated user-to-user key exchange, group E2EE, or SocialHub's desired private-post access semantics.

## Acceptance areas to refine

Candidate checks, pending agreed scope:

- Authorized devices can decrypt intended content; unrelated accounts cannot.
- The server can deliver private ciphertext without plaintext or usable content keys in its storage or logs.
- A changed or substituted sender/device key cannot silently defeat the chosen verification policy.
- Group membership changes, disconnects, blocked contacts, and removed devices behave according to an explicit history/revocation policy.
- Tampered, replayed, duplicated, and out-of-order encrypted messages have defined outcomes.
- Recovery and device enrollment preserve the agreed privacy boundary.
- Report submission discloses only the evidence selected under the agreed reporting policy.

These are candidate acceptance areas, not proof that an implementation is secure.
