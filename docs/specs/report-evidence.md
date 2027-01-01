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
| Met / close-friends post or comment, private event or project | the reporter discloses that one post's content key; the server checks it against the author's key commitment, then opens its own stored, author-signed ciphertext and media | yes | removal or strike based on verified evidence after review of private media |
| Chat message, message request | the message with its key and tag (message franking, below) | yes | like a reported post: strike, notice, appeal; a threat freezes |
| Profile; a message that can't be proven (older app) | text and up to four pictures the reporter's device decrypted | no | an answer and a person's review only (never a strike, removal or suspension) |

- A **post report carries nothing else**: text or pictures sent with it are refused
  (`evidence_not_accepted`), before any check runs. Supplied content can never be mixed into an
  author's post (this was the bug: reporter pictures were appended to the post's real media).
- A **post key** is accepted only for a post report.
- **Private and unverified media reports** go to a person without hash matching or an automated
  media review. Reporter-supplied pictures are discarded, and the report keeps the reporter's
  text and the count of supplied pictures. A private post report can be enforced only when the
  author's evidence has been verified.
- A verified match on a public post blocks and purges the post and suspends the author pending
  review. The Shield request carries just PDQ hashes.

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
AI images, impersonation and child safety are priority reports (6 Dec 2026; threats and hate since
1 Jan 2027,
`docs/specs/removal-requests.md`). The evidence rules above do not change: a priority report on a
profile or an unproven message is still unverified and never leads to a strike, a removal or a
suspension by itself. What changes is the queue: the model never dismisses a priority report
(only a verified post can still be removed at once), it goes to the top of the human queue, and
the admin gets an email with ids only.

## Chats: message franking (1 Jan 2027, TASK-9117)

Chat messages are MLS ciphertext that the server deletes after 30 days (or the chat's timer), so a
report needs proof that outlives the stored row. This is Facebook Messenger's message franking.
The server still can't read a chat: it learns a message only when someone in the chat reports it.

1. **Sender (core, `franking.rs`).** Each message and each edit carries a random 32-byte key `fk`
   inside the encrypted body. The packet carries the commitment
   `c = HMAC-SHA256(fk, "socialhub/message-franking/v1\0" ‖ chat ‖ "\0" ‖ sender ‖ "\0" ‖ canonical(body))`.
   The commitment is part of the signed packet and covers both encrypted copies in it
   (chat-same-message.md). Every kind of message has one; only texts, media and edits are evidence.
2. **Server (`franking.rs`).** Delivers the message with the tag
   `t = HMAC(server key, c, chat, sender, message id, time)`, computed on reading, so nothing else is
   stored. `SOCIALHUB_FRANKING_KEYS` (`id:secret` pairs, the first signs, the others verify) allows
   rotation; without it the key `i1` is derived from the identifier key.
3. **Recipient (core).** Recomputes `c` after decrypting. A message whose body carries a key but whose
   commitment is missing or different becomes a notice (chat-same-message.md).
4. **Report.** Sends the message, its key and tag, and its newest edit if it was edited. The server
   checks that the reporter is or was in the chat, that the message is someone else's, and both
   MACs. Anything that doesn't add up is refused (`evidence_does_not_match`). Then it is verified:
   the text comes from the message, not from the reporter. Text alone is checked by the model;
   pictures, videos, files and stickers go to a person, with the media descriptions (and keys).
5. **What follows.** A proven message that breaks the guidelines gives its author one strike
   (`source = message`), a notice and an email, with the usual appeal; a threat freezes the account
   at once. The same when a person decides it. The message stays on the devices it reached. The
   author is never told which message it was, and gets a made-up id for it (app, push, export, appeal):
   in a chat of two the real one names the reporter. It gives
   one strike however often it is edited and reported.
6. **Message requests.** The same with the request id as scope, checked against the commitment
   stored with the request (no tag needed).
7. **Not proven** are messages without a key (sent by an older app, or by a changed one that leaves the
   key out), and messages whose tag key was retired. Those reports stay unverified: an answer and a
   person, never a strike, a removal or a freeze, also not by a person's decision. Once every
   supported app sends keys, messages without one can be refused.

"Report message" is in the message menu on the web, iPhone, iPad and Mac, for other people's messages,
view-once media included.

Tests: `crates/socialhub-server/tests/message_franking.rs` and the unit tests beside the code.
