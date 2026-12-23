# Project "SocialHub"

**"SocialHub" is a temporary name and will change.**

Project "SocialHub" helps you stay in touch with people you've already met in person and make new friends in person. Add someone after you meet, remember where you met, and find opportunities to see them again. Events and community spaces help you meet new people face to face. The feed is for keeping up with people you know or choose to follow. It isn't a feed of recommended strangers.

## Project status

**Early alpha.** Features, interfaces, and data formats change quickly. The hosted web demo uses fictional people and conversations stored in your browser. The native beta connects to a live API. The repository also includes a backend-enabled web build for development and testing.

## Try it

- **Web** — Explore the browser app with sample data. [Open the web demo](https://socialhub-ui-demo.vercel.app/#people)
- **iPhone and iPad** — Install Apple's TestFlight app, then open the beta invitation on your device. [Join on TestFlight](https://testflight.apple.com/join/fhNxjpA7)

## Architecture

- **Clients.** The native iOS, iPadOS, and macOS app uses SwiftUI. The installable web app uses React, TypeScript, and Vite. It renders in the browser. The Rust CLI provides a terminal client.
- **Shared Rust client core.** The core handles encryption, authentication, and synchronization. The Apple app calls it through native bindings, the backend-enabled web build uses WebAssembly, and the CLI calls it directly. The hosted web demo runs on local fixtures.
- **Rust server and worker.** The Axum API handles accounts, public content, and delivery of encrypted data. PostgreSQL stores records through SQLx, S3-compatible storage holds media objects, and Dragonfly provides caching. The worker handles jobs such as expiry and notification delivery.

## Privacy and safety

These protections describe the backend-enabled clients.

- **End-to-end encryption.** Private chats use Messaging Layer Security (MLS) groups. The core supports hybrid post-quantum X-Wing (X25519 plus ML-KEM-768) for MLS and for wrapping keys for recipients. It retains a classical MLS suite for compatibility. The server stores and relays ciphertext and cannot read end-to-end encrypted content. It can see metadata needed to operate the service, such as group membership, and can read public posts and material someone explicitly includes in an abuse report.
- **Private messages.** There is no client-side safety scanning of private messages or chat attachments. Transcription and summarization process audio and text on the device. Raw audio and transcripts are never uploaded for AI processing. Sent voice messages and shared call transcripts travel end-to-end encrypted. A user's saved voice-message transcripts can also sync between their devices as encrypted records.
- **Private profile pictures.** The app checks photos on the device before encrypting them for sharing. SocialHub receives the check result and SHA-256 digests, plus device attestation where applicable. These checks send no private image bytes to external moderation services.
- **Known CSAM checks.** When checking public images and sampled public video frames for known child sexual abuse material, the server sends Arachnid Shield only perceptual hashes (PDQ). Shield receives no images or video frames. Public media can separately undergo external moderation.
- **Contact discovery.** Discovery is opt-in. The client blinds eligible handles from saved contacts, fetches hash buckets, and finds exact matches on the device. It doesn't upload the raw address book.
- **Diagnostics.** Reports use a fixed schema for counters, timings, and other operational metadata. They exclude message content, files, cryptographic keys, and authentication tokens.

## On-device models

| Model or technology | Current use |
| --- | --- |
| Whistle | Speech-to-text in supported browsers. Results are marked as rough transcripts. |
| Desert Ant Voz and WhisperKit | Native speech-to-text. Voz is the default, with WhisperKit as a fallback. Both run through locally loaded models on Apple devices. |
| Desert Ant Face and Moderator | Local face and safety checks for private profile images where applicable. |
| Supertonic 3 | Optional text-to-speech download for reading chat messages aloud on web and Apple. |
| Apple Foundation Models | On-device summaries of voice messages and calls on supported Apple Intelligence devices. A downloadable fallback summary model is planned. |
| C2PA and IPTC | The device reads provenance metadata from the original media before preparing an upload. This is metadata inspection, separate from AI inference. |

Small model downloads of up to **30 MB** can start automatically when first needed. Larger optional downloads, such as read-aloud, ask for consent and remember the choice. Apple manages delivery of its system models.

## External services

Integrations depend on the client and deployment configuration.

| Service | Purpose and data it receives |
| --- | --- |
| Sightengine | Detects AI-generated imagery in public images and selected video frames. It receives image or frame bytes and no audio. |
| Arachnid Shield | Checks known-abuse fingerprints. It receives PDQ hashes only. |
| TypeSafe AI (Jev) and OpenRouter, when configured | Moderate selected public content and material explicitly included in reports. They can receive the text and images being evaluated. |
| Desert Ant Labs and model download hosts | Desert Ant's licence checks can receive a random installation ID, app and platform identifiers, model and SDK versions, and licence credentials. Asset hosts receive requests for model files and ordinary connection metadata. Neither receives the input to local inference. |
| Brevo or a configured SMTP provider | Delivers sign-in codes and other account email. It receives the recipient address and email contents. |
| Vercel, Apple Push Notification service, and browser push services | The web host receives normal page request data. Push providers receive device routing information and notification payloads. Browser push payloads are encrypted for the receiving device. |
| OpenStreetMap tile providers, Photon, Overpass, and Apple Maps | Provide map tiles and place lookup. Depending on the action, they receive a viewed map area, search text, or coordinates, along with connection metadata. |
| Telegram Bot API | Fetches a sticker pack when you request an import. Telegram receives the pack name and sticker file identifiers. |
| Call relays | STUN and TURN see connection metadata and may carry encrypted media for calls. |
| Discord, when configured | Receives a generic notification that a diagnostics report is ready for review. |
| Buffer | Receives public post text and media you choose to cross-post, with the Buffer credential needed to authorize the request. |

## Local development

Use the Rust toolchain pinned in `rust-toolchain.toml`, Node.js 24 and the pnpm version pinned in `frontend/package.json`. The API workflow also requires Docker with Compose. These commands use development defaults and synthetic data.

### Web demo

```sh
rustup show active-toolchain
cd frontend
corepack pnpm install --frozen-lockfile
corepack pnpm dev
```

Open [the local web app](http://127.0.0.1:5187/). Run `corepack pnpm check` for TypeScript and localization checks and `corepack pnpm build` for a static build. The scripts fetch pinned model assets as part of setup.

### API and Rust client

From the repository root in a separate terminal:

```sh
docker compose up -d --wait
export SOCIALHUB_DEVELOPMENT=true SOCIALHUB_ALLOW_DEVELOPMENT_FIXTURES=true
scripts/cargo.sh build --locked -p socialhub-server -p socialhub-cli
scripts/cargo.sh run --locked -p socialhub-server -- init-db
scripts/cargo.sh run --locked -p socialhub-server -- serve
```

The API listens on `http://localhost:8017` with local PostgreSQL, Dragonfly, and Garage S3 services. Development sign-in codes appear in `.local/development-mailbox/`. In another terminal, run `target/debug/socialhub --help` to explore the CLI. The `worker --interval 5` subcommand runs background jobs if your change exercises them.

### Apple kit

Build the shared Swift package with `swift build --package-path apple/SocialHubKit`. The native app uses Xcode, XcodeGen, and the Rust Apple bridge. [Apple development notes](apple/README.md)

## Contributing

For ordinary bugs or proposals, open an issue before starting a large change. Include the client, version or commit, and steps to reproduce with synthetic data. Keep pull requests focused and describe how you checked the change. Send vulnerabilities privately using the [security policy](SECURITY.md).

## License

SPDX-License-Identifier: AGPL-3.0-only

SocialHub's source code is licensed under the [GNU Affero General Public License, version 3 only](LICENSE). If you run a modified version as a network service, section 13 requires you to offer its users the corresponding source code. The apps link to the public source from Settings → About.

What the license does **not** cover:

- The name "SocialHub" (a temporary name), logos, the app icon, the mascot and other branding.
- People's photos and any user content, including content in the demo or beta.
- Third-party software, fonts, icons, models and trademarks, which keep their own terms. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Some are not AGPL: the Apple app links a proprietary, source-available speech SDK, and downloadable models carry their own licenses.

More detail: [license decision and dependency audit](docs/reports/licence-agpl.md).
