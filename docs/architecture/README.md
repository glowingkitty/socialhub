# Architecture

The whole system on one page, with links to the details.

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="../pictures/overview-dark.webp"><img src="../pictures/overview-light.webp" width="600" alt="The apps for iPhone, iPad, Mac and Watch (SwiftUI), the web app (React, in the browser) and the terminal app for developers all use one shared core on your device, written in Rust: keys, encryption, sign-in and syncing. Private things are encrypted on your device. The server (Rust) handles accounts and public content and passes on encrypted data. The worker (Rust) sends reminders and deletes what has expired. PostgreSQL holds records, Dragonfly limits and short-term data, and file storage the encrypted and public files."></picture></p>

## The path of a message

1. You write. The core on your device encrypts the message for the people in that chat.
2. The server gets the encrypted message, stores it and passes it on. It can’t read it.
3. The other devices fetch it and decrypt it themselves.
4. The server deletes it after 30 days, delivered or not. Disappearing messages go earlier.

Photos, videos and files are encrypted on your device too. The server deletes them once every device has downloaded them, and after 30 days at the latest.

## When two people scan a code

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="../pictures/scan-dark.webp"><img src="../pictures/scan-light.webp" width="600" alt="Your code carries a fingerprint of your key. Our server hands over your key. Their device checks whether the two match. They match: you’re connected, right away. They don’t: the app stops, so our server can’t swap your key."></picture></p>

1. The code holds a link that works for about a minute, a fingerprint (a short check value) of your key, and the key to your private profile.
2. The other person’s device gets your key from our server and checks it against that fingerprint. If they don’t match, it stops.
3. You’re connected right away, both of you, and can write and call. Private posts and the full private picture follow once your devices have exchanged keys. This works without an account too.

Only the device that scans does this check. The one showing the code gets the other person’s key from our server. Showing a code works offline; scanning needs a connection.

A profile link you send is different: it only opens a chat. You count as having met once one of you asks and the other accepts. A personal invite link connects you right away, but works only once.

## The parts

| Part | Made with | In the code |
| --- | --- | --- |
| Core | Rust, MLS encryption | [`crates/socialhub-client-core`](../../crates/socialhub-client-core), [`crates/socialhub-crypto`](../../crates/socialhub-crypto) |
| Web app | React, TypeScript, the core as WebAssembly | [`frontend`](../../frontend), [`crates/socialhub-web-core`](../../crates/socialhub-web-core) |
| Apple apps | SwiftUI, the core as a native library | [`apple`](../../apple), [`crates/socialhub-apple-core`](../../crates/socialhub-apple-core) |
| Terminal | Rust | [`crates/socialhub-cli`](../../crates/socialhub-cli), [`crates/socialhub-tui`](../../crates/socialhub-tui) |
| Server and worker | Rust, Axum | [`crates/socialhub-server`](../../crates/socialhub-server) |

- **Server:** accounts, public content and its checks, and storing and passing on encrypted data. It also sends most notifications.
- **Worker:** jobs in the background, such as deleting what has expired, reminders and posts planned for later.
- **PostgreSQL:** accounts, connections, public content and encrypted records.
- **Dragonfly:** counters that slow down abuse, and short-term data.
- **File storage (S3):** encrypted files, and public pictures.

Call audio and video is encrypted outside the core, by the browser or the call library, with keys that come from the chat. Calls go directly between devices or through our own relay.

## Syncing and offline

The apps ask the server for what is new and keep an encrypted copy on the device. Without a connection you can read stored chats, see your newest posts and events, edit contacts and show your code. A message you write offline isn’t sent by itself: it’s marked as not sent, and you tap to try again.

Details: [syncing](../specs/sync-architecture.md), [offline](../specs/offline.md), [media](../specs/media-sync.md).

## Models on your device

These run on your device. What you give them isn’t sent anywhere for it.

| For | Web | iPhone, iPad, Mac |
| --- | --- | --- |
| Turning speech into text | Whistle, marked as rough | Voz, or WhisperKit for other languages |
| Finding pauses in speech | Silero | Silero |
| Checking private pictures | Desert Ant Face and Moderator | Desert Ant Face and Moderator |
| Reading messages aloud | The voices of your browser and system | Supertonic 3 |
| Summaries | The browser’s own model, where there is one | Apple’s model, or Gemma as a download |

Large models are only downloaded after you agree.

## Decisions

| What we chose | Why |
| --- | --- |
| [Rust for the server and the core](../reports/rust-migration.md) | One core for all apps, so encryption isn’t written several times |
| [MLS for chats](../reports/mls-comparison.md) | An open standard for encrypted groups |
| [Protection against quantum computers](../reports/post-quantum.md) | What is recorded today could be opened later |
| [AGPL-3.0](../reports/licence-agpl.md) | Whoever runs a changed version shares the changes |

## More pages

| Page | What’s in it |
| --- | --- |
| [Encryption and keys](../privacy/README.md#how-its-encrypted) | Chats, posts, several devices |
| [Outside services](../privacy/README.md#outside-services) | Which ones we use, and what each one gets |
| [Calls](../specs/calls.md), [groups](../specs/group-chats.md), [notifications](../specs/push-notifications.md) | Technical details |
| [All specifications](../specs) | Written while building. Some are plans or history, and say so at the top |
