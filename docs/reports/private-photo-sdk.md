# Private profile photo SDK

The private profile photo uses Desert Ant Face Detector v1.0.0 and Moderator v1.1.0
through SDK 6.0.1. The source audited here is
[`4146b0a20b58fd0e722b1a6f76e62f3281396cdd`](https://github.com/Desert-Ant-Labs/desert-ant-core/tree/4146b0a20b58fd0e722b1a6f76e62f3281396cdd).
The detector reports face locations and does not run the embedding model. The only application
outputs are face present and nudity present. Public photos use the existing server checks.

## What goes over the network

| Destination | Request |
| --- | --- |
| SocialHub static assets, web | GET the two checksum-pinned TFLite models, SDK WASM and local LiteRT runtime. The check worker fetches and caches models on first use. |
| Hugging Face and listed Hugging Face CDNs, Apple | GET the nine checksum-pinned compiled Core ML files. SocialHub's downloader follows HTTPS redirects only to its listed hosts and writes them into the device cache. The SDK opens the local copies. |
| `events.desertant.com/api/v1/license` | `installId` (random per installation), `model`, `modelVersion`, `sdk.name`, `sdk.version`, `platform`, and `app.id`. The app identity is the web hostname or native bundle identifier. Platform is `web`, `ios` (including iPad) or the SDK's `server` label for macOS. The configured web key is `key` in JSON. The Apple key is an Authorization bearer header. |
| `events.desertant.com/api/v1/activate` | Vendor licence token, model, model version, and configured key as above. |
| Apple App Attest, supported Apple devices | A digest of a one-time registration challenge, independent of the picture. Assertion generation is local and binds a fresh challenge to the three picture digests. |
| SocialHub API and encrypted media store | The local check registration carries three SHA-256 digests and optional App Attest proof. Encrypted media uploads and the encrypted QR profile share carry the picture. Only recipients can decrypt it. |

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
- The previous `/images/check` route rejects legacy private-photo requests before decoding variants
  or passing them to a provider. Clients built with the new route send only digests for a private
  check. Existing client builds must be replaced to stop those clients attempting legacy plaintext
  requests.

The Apple SDK's local binaries and the App Attest acceptance path require verification with
Apple signing and real platform services. To update the vendor versions, repeat the source audit,
pin the assets, and rerun the network checks.
