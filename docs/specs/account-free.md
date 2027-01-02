# Account-free contacts and chat

Confirmed by Marco on 23 November 2026.

A device can keep a private contact book and use end-to-end encrypted chat after connecting in person by QR or NFC. Its local identity keys authenticate it to the service. The service routes ciphertext by opaque ID and needs neither email nor phone. It still sees routing metadata and the accepted connection graph. Warn prominently at onboarding, in settings, and when reminding the user to secure their data: “There’s no backup or sync without an account. Create an account to protect your contacts and chats.” If local keys are lost, there is no account-free recovery.

Creating an account on that device verifies an email and wraps the existing keys. The device retains its ID, contacts, chat state and keys. Account features can then synchronize data under the existing encrypted storage policy. Merging into an already existing account is a separate migration.

Username search, public profile links and unsolicited public-profile requests require an account with a subscription. Free accounts and account-free devices can establish connections only via in-person exchange. An accepted peer’s identity remains available for contacts and chat. The anonymous profile-view budget applies to limited cards for already accepted peers with public profiles. It does not authorize opening public profile links or browsing strangers.

The in-app QR or NFC payload contains a server-authenticated token that rotates every 60 seconds, with 15 seconds of grace for the outgoing token. An account-free issuer’s code permits one scan. An account-free scanner can redeem an unused code from a registered account and exhausts that code. Codes for registered accounts otherwise allow ten scans per rotation. The payload includes the issuer’s key fingerprint, which the scanner uses to check the identity returned by the server. Scanning creates a pending request. The person displaying the code must explicitly accept before either can chat. Static codes and permanent connection links are reserved for subscribers.

Initial limits are twenty accepted new or renewed connections per account-free device per UTC day (all numbers live in `crates/socialhub-server/src/limits.rs`, see [rate limits](rate-limits.md)), five members in any group that includes one, and ten public profile card views per account-free device per UTC day. A scan is never an acceptance. Web registration uses a configurable, short-lived, single-use proof-of-work challenge bound to the device keys. Set `SOCIALHUB_ANONYMOUS_POW_BITS` to configure the work factor (default 18, production 12–24). Non-attested clients share the device quotas. A QR token limits forwarding and replay but cannot prove physical presence on its own.

## App Attest

The iOS verification path is fail-closed until configured and implemented. Bind Apple's attestation challenge to the registration nonce, product environment and proposed SocialHub public keys. Validate Apple's certificate chain, nonce, app identifier hash, credential key ID, environment and initial counter. Check the validation category and bundle-version extensions against the allowed distribution and release policy. Persist the verified credential key and counter with the device, isolate development attestations, and bind subsequent assertions to the operation and server challenge. Verify signatures and advance counters atomically. Associate bans and quota state with the verified credential and plan for reinstall and key rotation. A key tied to an installation is only one signal. Evaluate Apple's receipt risk metric and reinstall handling before relying on durable bans. Marco's Apple team configuration and a real iOS device are needed for verification. [Apple’s App Attest verification procedure](https://developer.apple.com/documentation/devicecheck/validating-apps-that-connect-to-your-server)

## Web and Apple follow-ups

Implement matching onboarding, repeated warnings, QR refresh/scan, acceptance and account upgrade in web and Apple. The web client requests persistent storage with `navigator.storage.persist()`, strongly suggests installing to the home screen, and explains the risk of Safari evicting script-written storage after seven days of Safari use without interaction with a non-installed site. Offer QR as the common path. iOS Safari lacks Web NFC, which is limited to supported Chrome Android configurations. The web client runs the registration challenge off the UI thread. Validate both clients against the shared Rust core before rollout. [WebKit storage policy](https://webkit.org/tracking-prevention/), [Chrome Web NFC support](https://developer.chrome.com/docs/capabilities/nfc)

## Thursday moderation discussion

- What must the service retain for abuse investigation, how long, and who can approve access or deletion?
- How should reporting, blocking, appeals, and bans work without contact details or server access to plaintext? What evidence may a reporter choose to share?
- Which age, consent, jurisdiction and safety obligations apply to anonymous one-to-one and group chat?
- What metadata and App Attest signals may be retained, and how should reinstalls, shared devices and accessibility exceptions be handled?
- What are the default expiration and deletion rules for unused registrations, pending requests and undelivered ciphertext?

## Guest data, backups and expiry (28 Nov 2026)

- A guest's contacts, notes, chats and keys exist only on that device, in the encrypted core
  journal. The Apple app excludes its files from device and iCloud backups (nothing unencrypted
  leaves the device). **Restoring a phone or Mac from a backup, clearing browser data, removing
  the app or signing out loses a guest's contacts**; only an account syncs them.
- The guest's server identity (device registration, connections, codes, requests) is deleted after
  90 days without the device connecting (`accounts.last_seen_at`, refreshed at most daily). Guests
  are told once, when the device first registers with the server. Someone who signed up since is not
  a guest any more and is never deleted this way.
- The server takes a limited number of guests: [guest-limit-and-numbers.md](guest-limit-and-numbers.md).
