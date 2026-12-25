# Do we match Signal? An honest comparison (23 Dec 2026)

This compares SocialHub's privacy **design with every stage (a to e) switched on** against Signal.
Today none of it is live in production: a and e run on staging only, b, c and d are built but
switched off, and the old readable connection data still exists on the server. SocialHub facts come
from this repo ([privacy-architecture.md](../specs/privacy-architecture.md) and the code named
below). Signal facts are what Signal has published; anything marked "to be checked" is as published
by Signal up to 2026, to be checked in the review. Nobody outside has reviewed SocialHub's design.

Verdict is about the server and the people around it (database thief, operator, push services,
network observer), the threat model of the spec.

| Point | Signal | SocialHub | Verdict | Depends on |
| --- | --- | --- | --- | --- |
| Safety numbers | 60-digit number per pair | Same published construction (`socialhub-crypto/src/safety_number.rs`: 5200 rounds, 60 digits) | Equal | e |
| Key verification | Compare number or scan QR; warning on key change. Key transparency: to be checked | Number for remote contacts; contacts added by QR in person marked verified automatically | Equal | a, e |
| 1:1 encryption, forward secrecy | PQXDH plus Double Ratchet; post-quantum ratchet (SPQR) announced 2025, to be checked | Each 1:1 chat is a two-person MLS group (OpenMLS, RFC 9420; `sealed_sender.rs`); old message keys are deleted as in MLS | Equal (different protocol) | c |
| Healing after a key theft (post-compromise security) | Heals with every reply (new DH step in the ratchet) | Heals only when the group makes a new MLS epoch, which the code does only on member changes (`groups.rs`), not regularly | **Weaker** | c |
| Lost or stolen device | Unlink it; keys change | Remove it with an MLS commit in every group; the device keeps what it already had | Equal | c |
| Post-quantum | Hybrid ML-KEM + X25519 (PQXDH, SPQR to be checked) | Hybrid X-Wing (ML-KEM-768 + X25519) suite for new chats, draft code point; older chats stay classical until upgraded (`mls.rs`, `pq.rs`) | Equal | existing |
| Sealed sender | Sender hidden inside the envelope; access key from the profile key | Same idea; per-contact delivery tokens, anonymous one-time tokens for strangers (VOPRF), no session on sends | Equal | c |
| Who receives, when, how big | Server sees recipient, time, size | Same: recipient mailbox (random per device), day, padded size; a group send shows one sender posting N envelopes at once | Equal | c |
| IP addresses, network | Server sees IPs; says it keeps no logs; proxy support | Server sees IPs; no access log, rate limits keep a keyed IP hash for 24 h; far fewer users, so timing is easier to match | **Weaker** | 0, c |
| Message padding | Pads messages (exact scheme to be checked) | Every envelope padded to 1, 2, 4 … 64 KiB buckets (`pad.rs`) | Stronger (on paper) | c |
| Contact discovery | Phone numbers matched inside a hardware enclave (SGX), server can't see the query | Device-side match by VOPRF plus bucket download with decoys; server sees which bucket was asked for (`contact-discovery-retrieval.md`) | **Weaker** | existing |
| Sign-up identifier | Phone number required; usernames let you hide it | Email required; no phone number | Equal (different identifier) | — |
| Contact list | On devices, encrypted copy in Signal's storage service | On devices, one master-sealed padded blob; no server row links two accounts | Equal | b |
| Group membership | Server keeps encrypted member list, checked with zero-knowledge credentials (zkgroup) | No member list on the server at all; members fan out themselves. Open point: invite links still use the old routes that name the joiner and the group (`group_links.rs`) | Stronger (on paper) | c |
| Calls | Signalling inside sealed messages, relays | Same; TURN credentials by anonymous token, no call row | Equal | c |
| Push notifications | Empty wake-up; app fetches | Generic "New message" with no ids; VoIP push is a fixed-size sealed blob | Equal | a |
| Profile keys | Profile encrypted with a key only contacts get; stored by account | Same, but stored under an address made from the key (not the account), rotated when a contact is removed | Stronger (small) | b |
| Account key backup | PIN, guessing limited by enclave (Secure Value Recovery) | Random 256-bit recovery key, passkey or another device; no password wrap; no enclave needed | Equal (different trade-off) | e |
| Message backups | Opt-in, encrypted with a recovery key (to be checked) | Automatic: last 30 days sealed with the account key on the server (`mailbox.rs`) | **Weaker** | c |
| Review, maturity, operator | Years of public study, published code, reproducible Android builds | No independent review yet; Postgres and Dragonfly operator trusted for availability and routing data; old readable data not yet deleted | **Weaker** | all |
| One-time QR codes | No equivalent | Code works once and expires in about 25 s; whoever redeems first sees the private profile once (accepted by Marco) | Not comparable | a |
| Public profiles, posts, directory | None | Public by choice; directory is opt-out, so visible by default | Not comparable | — |
| Events | None | Public events show counts; host-approved events keep per-account RSVPs; hosts see hidden answers | Not comparable | d |
| Spaces, communities | None | Admins get the account id of members (for bans and roles) | Not comparable | d |
| People nearby | None | Server sees your location while you are visible | Not comparable | — |

## Notes on the weaker points, with a fix each

1. **Healing after a key theft.** Signal heals at the next reply; we heal only at the next member
   change. Fix: send an MLS self-update after every N messages or every few days per chat.
2. **IP addresses.** The operator can still match a sender's IP and timing to a delivery. Fix: add
   an optional proxy or relay mode, and batch or delay sealed sends slightly.
3. **Contact discovery.** The server sees which bucket a lookup asks for. Fix: two-server PIR with
   an independent second operator, or a reviewed enclave; until then don't call it private.
4. **Message backups.** History of 30 days sits on the server under the account key, so a stolen
   recovery key plus a database copy reads it. Fix: make it a setting (on by default if Marco
   wants), say so in the Learn more sheet, and keep it as short as possible.
5. **No outside review.** Fix: the independent attack review in the rollout gates, with no open
   serious finding, before any public privacy claim.
6. **Old readable data.** The old `connections` tables and their backups still exist. Fix: after
   the stage b switch has run cleanly, delete every copy with Marco's dated yes.
7. **Operator trust.** A curious operator can read live routing data and change server code. Fix:
   publish the server code and the allowlist, and look at reproducible client builds (now out of
   scope in the threat model).
8. **Group invite links** (open point in a stronger row): joins still go through routes that name
   the joiner and the group. Fix: move link joins onto the sealed mailbox before c goes live.
9. **Key transparency.** If Signal has shipped it (to be checked), we fall behind on spotting a
   swapped key without comparing numbers. Fix: plan a key-transparency log for identity keys.

## Verdict

- On paper, with every stage on, SocialHub uses the same ideas as Signal and is equal on most
  points, slightly stronger on padding, group lists and profile addresses.
- It is weaker on healing after a key theft, IP and timing, contact discovery, automatic message
  backups and, above all, on review: none of it is live, reviewed or proven yet.
- The public layer (posts, events, spaces, people nearby) is extra and leaks by design.

**Wording rule:** until the independent attack review is done and the old data is deleted, public
text says "built on the same ideas as Signal", never "matches Signal".
