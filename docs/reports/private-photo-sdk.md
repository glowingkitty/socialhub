# Private profile photo SDK

The private profile photo uses Desert Ant Face Detector v1.0.0 and Moderator v1.1.0
through SDK 6.0.1. The source audited here is
[`4146b0a20b58fd0e722b1a6f76e62f3281396cdd`](https://github.com/Desert-Ant-Labs/desert-ant-core/tree/4146b0a20b58fd0e722b1a6f76e62f3281396cdd).
The detector reports face locations and does not run the embedding model. The only application
outputs are face present and nudity present. The private profile picture uses both (face and no
nudity); since 12 Dec 2026 the private background and group photos use the Moderator (no
nudity) the same way.
Public photos use the existing server checks.

## What goes over the network

| Destination | Request |
| --- | --- |
| SocialHub static assets, web | GET the two checksum-pinned TFLite models, SDK WASM and local LiteRT runtime. The check worker fetches and caches models on first use. |
| Hugging Face and listed Hugging Face CDNs, Apple | GET the nine checksum-pinned compiled Core ML files. SocialHub's downloader follows HTTPS redirects only to its listed hosts and writes them into the device cache. The SDK opens the local copies. |
| `events.desertant.com/api/v1/license` | `installId` (random per installation), `model`, `modelVersion`, `sdk.name`, `sdk.version`, `platform`, and `app.id`. The app identity is the web hostname or native bundle identifier. Platform is `web`, `ios` (including iPad) or the SDK's `server` label for macOS. The configured web key is `key` in JSON. The Apple key is an Authorization bearer header. |
| `events.desertant.com/api/v1/activate` | Vendor licence token, model, model version, and configured key as above. |
| Apple App Attest, supported Apple devices | A digest of a one-time registration challenge, independent of the picture. Assertion generation is local and binds a fresh challenge and a purpose (picture or background) to the picture's digests. |
| SocialHub API and encrypted media store | The local check registration carries the SHA-256 digests (three for the picture, two for the background) and optional App Attest proof. Encrypted media uploads and the encrypted QR profile share carry the picture. Only recipients can decrypt it. |

Licence requests expose the connection's IP address and ordinary browser or OS protocol headers.
They contain no image, face landmarks, detector scores, message content, account ID, device
advertising identifier, audio or transcript.

## Code and enforcement

- The pinned Swift source's [licence client](https://github.com/Desert-Ant-Labs/desert-ant-core/blob/v6.0.1/Sources/Usage/Licensing.swift) serializes the licence records above. The
  [browser binding](https://github.com/Desert-Ant-Labs/desert-ant-core/blob/v6.0.1/Sources/PlatformSupport/HTTPClient.swift)
  uses the worker's fetch. The worker installs a URL and JSON field allowlist before importing the SDK,
  strips caller headers and cookies, disables redirects, and does not expose XHR, WebSocket, EventSource
  or WebTransport. The hosted worker response applies a separate Content Security Policy.
- The same Swift HTTP source uses `URLSession.shared` for the two licence calls. The Apple app
  checks their destination, headers, exact JSON properties and values against local licence data
  before forwarding via an ephemeral session with redirects disabled. The native model downloader
  is separate, content-addressed and invoked before a JPEG is passed to the SDK. It uses no app
  data in model URLs or request bodies. The licence guard also accepts the existing Voz licence
  metadata. [Voz integration audit](voz-evaluation-2026-12.md)
- The browser policy test rejects substituted photo data in the URL, inside allowed licence fields,
  in an added JSON property, and in a new POST to an asset or third-party URL. The server regression
  observes the requests on a successful private photo save and inspects the stored ciphertext.
- The previous `/images/check` route rejects legacy private-photo and private-background requests
  before decoding variants or passing them to a provider. Clients built with the new route send only digests for a private
  check. Existing client builds must be replaced to stop those clients attempting legacy plaintext
  requests.

- `crates/socialhub-server/tests/private_media_providers.rs` points the real Jev, Sightengine and
  Arachnid clients at a capture server: saving a private picture and background, and every legacy
  attempt, makes no request to any of them.

App Attest assertion fix (12 Dec 2026): the server verified the assertion signature over
`authenticatorData ‖ clientDataHash` hashed once. Apple's devices sign
`nonce = SHA-256(authenticatorData ‖ clientDataHash)` with ECDSA P-256/SHA-256, so the nonce is
hashed once more; real assertions would all have been refused (and every Apple upload would have
failed instead of being "attested"). The unit test now signs like a device and checks that the
single-hash form is refused. The attestation checks follow Apple's "Validating apps that connect to
your server" (chain, nonce extension 1.2.840.113635.100.8.2, key id, RP ID, counter 0, production
aaguid, credential id, and on macOS the fixed ACL extension 1.2.840.113635.100.8.6).

The Apple SDK's local binaries and the App Attest acceptance path still require verification with
Apple signing and real platform services (a TestFlight build on a real device). To update the vendor versions, repeat the source audit,
pin the assets, and rerun the network checks.
