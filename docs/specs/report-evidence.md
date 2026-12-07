# Report evidence: what is verified, and the key commitment ("seal")

Owner decision, 6 December 2026 (fix 1 of `docs/reports/misuse-threat-assessment.md`): a report
can only lead to moderation against an author when the evidence is verified to be the author's
content. A modified reporter client must not be able to frame anyone. Code: `reports.rs`,
`csam.rs`, `socialhub-crypto` (`post_key_commitment`), `socialhub-client-core` (`seal_post`,
`items.rs`, `post_key`, `check_key_commitment`). Tests: `crates/socialhub-server/tests/report_evidence.rs`.

## The rule

| Reported | Evidence | Verified? | Can lead to |
| --- | --- | --- | --- |
| Public post or comment | the plaintext the server stores | yes | removal, strike, CSAM suspension of the author |
| Met / close-friends post or comment, private event or project | the reporter discloses that one post's content key; the server checks it against the author's key commitment, then opens its own stored, author-signed ciphertext and media | yes | removal, strike, CSAM suspension of the author |
| Chat message, profile, message request | text and up to four pictures the reporter's device decrypted | no | an answer and a person's review only (never a strike, removal or suspension) |

- A **post report carries nothing else**: text or pictures sent with it are refused
  (`evidence_not_accepted`), before any check runs. Supplied content can never be mixed into an
  author's post (this was the bug: reporter pictures were appended to the post's real media).
- A **post key** is accepted only for a post report.
- **Unverified pictures with a known-CSAM match** (`csam::handle_unverified`): a person decides.
  - The `csam_reports` record names the **reporter first** (`account_id`, they supplied the
    material) and the reported account second (`related_account_id`); `verified = false`,
    `status = 'to_review'`, `context = 'report_unverified'`. As with every match, only hashes are
    kept.
  - **Nobody is suspended automatically**: a victim may be reporting what they received. The
    admin gets an URGENT email naming both accounts.
  - The report itself is stored (status `open`, verdict `unverified_match`, no pictures), so it
    shows in the review queue. A chat message report gets a record too (it has no server-side
    subject).
- A verified CSAM match in an author's own post works as before: blocked and purged at once,
  the author suspended pending review (`csam::handle_match`).

## The key commitment

XChaCha20-Poly1305, which seals post bodies, is not key-committing, so the author now commits to
the content key. This is the post form of message franking.

- **Commitment.** `key_commitment = base64(HMAC-SHA256(key = content key,
  "socialhub/post-key-commitment/v1\0" ‖ post_id))`.
- **What it reveals.** The content key is 32 random bytes that never leave a device except in a
  report, so the commitment reveals nothing about the content and can't be guessed from it.
- **Author.** The author's client computes it before sealing and puts it in the header (it is
  signed with the header) **and** in the encryption context of the body and key wrapper. Readers
  that strip only `payload_digest` and `key_digest` rebuild the same context, so older apps keep
  opening new posts. An edit keeps the content key and so the commitment.
- **Server, on publish.** It accepts `key_commitment` only on a private header, as 32 bytes of
  base64 (`gatherings::header_exact`). It can't check the commitment then, because it never has
  the key.
- **Readers.** A reader's client checks the commitment against the key it opens the post with
  (`check_key_commitment`, in `post_key` and when opening a share link). A post whose author
  committed to another key is refused like a broken signature. So an author can't plant a wrong
  commitment to make honest reports fail: nobody would see that post.
- **Report.** The reporter discloses the content key. The server checks it against the
  commitment, then opens the stored ciphertext and media with it. A swapped or made-up key gets
  `evidence_does_not_match`. The report stores how it was verified (`evidence.evidence`):
  - `stored_public`;
  - `key_commitment`;
  - `signed_ciphertext`, for posts sealed before 6 Dec 2026, which have no commitment. Their
    stored, author-signed ciphertext only opens with the author's honestly generated key, so they
    stay verifiable.

## Priority reports

Reports about intimate images shared without consent, threats to share them (sextortion), fake or
AI images, impersonation and child safety are priority reports (6 Dec 2026,
`docs/specs/removal-requests.md`). The evidence rules above do not change: a priority report on a
chat, profile or message request is still unverified and never leads to a strike, a removal or a
suspension by itself. What changes is the queue: the model never dismisses a priority report
(only a verified post can still be removed at once), it goes to the top of the human queue, and
the admin gets an email with ids only.

## Chats: plan (not built yet)

Chat messages are MLS ciphertext that the server deletes after 30 days (or the chat's timer), so a
report needs proof that outlives the stored row. This is Facebook Messenger's message franking.
It is a larger job than posts, so it comes next.

1. **Sender (core).**
   - Each application message body gets a random 32-byte franking key `fk` inside the MLS
     plaintext.
   - The core computes `c = HMAC-SHA256(fk, "socialhub/message-franking/v1\0" ‖ chat_id ‖
     sender_id ‖ canonical(body))` and sends `c` next to the MLS packet.
   - Chat media manifests in the body already carry each object's key; add the SHA-256 of the
     plaintext bytes.
2. **Server.**
   - Stores `c` with the message.
   - Issues a franking tag `t = HMAC(server franking key, c ‖ chat_id ‖ sender_id ‖ message_id ‖
     created_at)` and delivers it with the message.
   - The key is a new server secret (Vault), with a key id for rotation.
3. **Recipient (core).**
   - After MLS decryption, recompute `c` from the body and `fk`. A mismatch drops the message as
     invalid, so a sender can't evade.
   - Keep `fk`, `c` and `t` with the local message while it is kept.
4. **Report.**
   - The reporter sends the body, `fk`, `c`, `t` and the message metadata. The server recomputes
     `t` (this commitment came from that sender, in that chat, at that time) and `c` (this is the
     content).
   - Pictures are checked against the manifest hashes, or opened from the stored object while it
     exists.
   - Only then is the report verified, so a strike or removal becomes possible.
5. **Compatibility.**
   - The message format gets a version; older messages stay unverified.
   - Web and Apple both get this through the shared core.
   - Disappearing messages keep their tag on the device only as long as the message is shown.
6. **Tests.** Forged body, forged `fk`, swapped tag, replay into another chat, sender with a wrong
   `c` (dropped by recipients), groups, media.

Estimate: about 1–2 weeks (core message format, server column and secret, report verification,
tests).
