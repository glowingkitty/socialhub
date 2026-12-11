# Saved-contact discovery

The lookup transport is pending. The opt-in preference, blinded evaluation, local matching and
quota policy are implemented independently in the candidate branch. The current app does not
publish enrolled handles or start discovery traffic.

## Consent and enrollment

The optional setting is off on existing accounts and at signup. Direct signup and signed guest
upgrade can store consent transactionally. Signed-in accounts change it under Settings → Privacy.
The preference is included in account data export and removed with the account. The separate
People directory preference remains independent.

Only publish a handle after ownership verification and explicit consent. At enrollment the
server derives a 32-byte digest from an RFC 9497 ristretto255-SHA512 VOPRF with a dedicated secret
seed, then applies domain-separated SHA-256. A device obtains the same value by sending freshly
blinded group elements to the evaluator and checking the proof against the pinned registry key.
The evaluator does not receive normalized handles, full hashes or local contact IDs. A leaked
registry alone does not let someone compute the digests of guesses without the key or evaluator.
Authorized users can still test known handles within the applicable lookup budget.

The evaluator is unavailable without `SOCIALHUB_CONTACT_DISCOVERY_SEED` and requires an
authenticated account and device. An activated release needs a pinned public key and registry
epoch, verified enrollment and prompt removal on revocation, key rotation and a bucket transport.
No seed or registry is configured for this candidate.

## Local checks and connection

The shared core reads committed saved handles from the encrypted journal. Phone input must use an
explicit international country code. Saved WhatsApp and Signal phone handles share the phone
namespace. Instagram, Signal and Telegram usernames use separate namespaces. Opaque contact links
cannot be matched as usernames. The import write marks a check due in the same journal commit.
A completed check schedules the next one after seven days. The client must defer when offline
or unable to run and retry without moving the successful-check timestamp.

The `BucketLookup` interface accepts bucket indices and returns bucket entries. A transport can
pad plain prefix requests with decoys or hide indices using private information retrieval. Exact
digests are matched locally, and notices use the saved name. A live **Connect** action must
validate an explicit, revocable discovery capability and use the existing consent-based request.
Discovery conveys no proof of meeting and never includes a profile-link secret. The live
notice, Connect routing and background execution depend on the published registry and transport.

## Limits

Per request, evaluate at most 64 items. Charge each work unit against a device, the associated
account and a shared global fixed window in one atomic cache operation. The defaults are
256/min, 1,024/h and 4,096/day per device, 512/min, 2,048/h and 8,192/day per account, and
20,000/min globally. These are bounded candidate values. The bucket transport will need to
charge the number of requested buckets, including decoys, and may need a higher cost per PIR
query. A rejected request includes `Retry-After` and leaves all quotas unchanged. The service
fails closed if the shared counter is unavailable.

See [the E2B comparison](../reports/contact-discovery-retrieval.md) for measured CPU and body
sizes and the residual privacy risks of each transport.
