# Saved-contact discovery

Marco chose plain prefix buckets on 11 December. The candidate contains a credential-free
development bucket endpoint and an interchangeable Rust client transport. The apps do not start
live discovery traffic.

## Consent and enrollment

The optional setting is off on existing accounts and at signup. Direct signup and signed guest
upgrade can store consent transactionally. Signed-in accounts change it under Settings → Privacy.
The preference is included in account data export and removed with the account. The separate
People directory preference remains independent.

Verified enrollment must publish entries only with explicit consent and proof of handle ownership.
The owner device obtains a VOPRF result (RFC 9497 ristretto255-SHA512) by sending freshly blinded
group elements and checking the proof against the pinned registry key. It uses separate derivations
for the 32-byte public digest and the AES-256-GCM key. HKDF derives the box key from the canonical
handle and the nonpublic VOPRF output. The 44-byte box carries a random 12-byte nonce, the account
UUID encrypted as 16 bytes, and the 16-byte authentication tag. The digest is authenticated as
associated data. A copied registry or bucket response alone gives neither the box key nor a way
to compute it offline from a guessed handle.

Marco chose a first-party deployment on 11 December. The service that holds the VOPRF seed
can evaluate guesses. A party that can both compute the VOPRF result and read a bucket can open
a box after guessing its handle. A party handling ownership proofs or linked publication receipts
may also know the owner independently. Verified enrollment and revocation are pending.

## Plain bucket reads

Each real read requests three distinct prefixes in random order, including two uniformly chosen decoys. The same device keeps each prefix’s decoy set while the geometry is unchanged.
Prefixes are unsigned 16-bit integers. Snapshot geometry permits 4–1,024 buckets and each served
bucket must contain 2,000–8,192 distinct correctly routed digests. The development file holds a
one-byte prefix width followed by each bucket in prefix order. A bucket contains a 16-bit count
and fixed 76-byte digest-and-box entries sorted by digest. Responses contain the three requested
buckets in request order. At load time the server pads every bucket to the same entry count
with random prefix-matching dummy entries that cannot produce a valid match. The client shuffles
the real reads and plans them all before sending requests. Earlier decoy responses do not decide
which prefixes it requests later in the check.

Fixed three-prefix requests hide which of those buckets the client needed. They disclose all
three possible prefixes to the bucket service. At 10,000 entries the test registry has four
buckets, so a response carries roughly three quarters of its opaque entries. Repeated reads can
collect most or all of an index. Keeping the same decoys for a repeated read prevents those reads
from revealing the real prefix by their set intersection. Timing correlation remains possible.
Permission budgets limit collection. Uniform response sizes
hide which bucket populations were returned.

An account session and a registered device can issue blinded one-use permits. The issuer has a
separate VOPRF seed and charges three quota units per permit. Each hour has a distinct private key.
The issuer accepts requests for the current or next epoch and evaluates using that epoch's key.
The client pins the expected keys from trusted configuration. Public bucket metadata supplies
only geometry and the current epoch. The nonce and epoch are also local inputs to blinding. The
bucket request is 78 bytes with the epoch, fresh nonce, privately verifiable tag and three prefixes. The read endpoint rejects query strings, referrers, session, cookie and device headers, consumes each
nonce once and charges a site-wide window atomically. Only the replay nonce and aggregate count
go into the temporary cache. Responses carry `Cache-Control: no-store`. The app adds no lookup
content to logs. The permit mechanism uses the Privacy Pass separation of issuance and redemption
with a SocialHub-specific binary token format.

Cryptographic blinding keeps the account out of the redemption token. The first-party ingress
can still see network addresses and timing. It uses short-lived, keyed per-source counters and an
aggregate limit before permit verification. Keep account identity, prefixes, credentials and
request bodies out of lookup logs. Staging does not provision a discovery registry or live keys.
The snapshot and permit issuer currently require development mode.

## Local checks and connection

The shared core reads committed saved handles from the encrypted journal. Phone input must use an
explicit international country code. Saved WhatsApp and Signal phone handles share the phone
namespace. Instagram, Signal and Telegram usernames use separate namespaces. Opaque contact links
cannot be matched as usernames. The import write marks a check due in the same journal commit.
A completed check schedules the next one after seven days. The client must defer when offline
or unable to run and retry without moving the successful-check timestamp.

The `BucketLookup` interface accepts bucket indices and returns bucket entries. Exact digests
are matched and boxes opened locally. A match can link back to the original saved contact.
The apps still need to run the check when due and present the result using the local saved name.
A live **Connect** action must recheck enrollment and use the existing consent-based request.
Discovery conveys no proof of meeting and never includes a profile-link secret.

## Limits

Per request, evaluate at most 64 items or issue at most 21 permits at three units each. Charge
each unit against a device, the associated account and a shared global fixed window atomically.
Defaults are 256/min, 1,024/h and 4,096/day per device, 512/min, 2,048/h and 8,192/day per
account, and 20,000/min globally. Before permit verification, ingress limits attempts to 256/min per source and 20,000/min across
the service. Redemption separately charges three units per request to the service-wide minute limit. A quota rejection includes `Retry-After` and leaves the counters
unchanged. The endpoints fail closed when the shared counter is unavailable.

References: [RFC 9497](https://www.rfc-editor.org/rfc/rfc9497.html),
[Privacy Pass architecture](https://www.rfc-editor.org/rfc/rfc9576.html),
[Oblivious HTTP](https://www.rfc-editor.org/rfc/rfc9458.html),
[proof-of-concept transport comparison](../reports/contact-discovery-retrieval.md).
