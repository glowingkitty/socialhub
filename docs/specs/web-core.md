# Web app and shared Rust client core

> **Partly out of date.** The limits and gaps in the table below have changed since. For today’s system, see [Architecture](../architecture/README.md).

The public Vercel demo uses browser-local fixtures. The hidden `VITE_BACKEND_MODE=real` build runs in E2B and compiles the Rust client core to WebAssembly. The fixture build resolves the real entry point and WASM module to stubs.

## How the real build works

React calls `backend()`. In real mode, the data adapter calls the worker through `WebCore.call(op, args, bytes?)` and maps decrypted results into the same observable data the fixture UI uses. The Rust core signs and encrypts records, opens messages and posts, and handles contact synchronization. The page handles WebAuthn, QR display, file selection, maps, and rendering.

The device has an encrypted IndexedDB journal. A non-extractable WebCrypto key wraps the account master key, and a Web Lock limits the journal to one active tab. The worker commits the core's journal record before returning success. Passkey PRF results stay on the device. Contact photos and chat attachment downloads are handed back as bytes after decryption.

## Coverage

| Area | Real-mode behavior | Fixture-only or open |
| --- | --- | --- |
| Accounts and devices | Signup and login by email code, WebAuthn passkeys, journal restore, device pairing QR and approval | Account-free mode and rotating contact QR have no corresponding backend on this revision. The device-pairing QR is a separate function. |
| Contacts and People | Create, edit, delete, photo transfer, phone, email, notes, linked accounts, meeting place, home cities/address, close-friend state, and contact sync. People shows saved contacts, accepted connections and follows. | Sample population, interest discovery and location-sharing profiles |
| Conversations | Create one-to-one conversations, send and receive encrypted text, reopen history, upload and download encrypted files up to 4 MiB. | Stickers, reminders, pins, archive/mute and unread preferences are local. The legacy attachment endpoint retains chat files for seven days. Browser group membership management and streamed media are open. |
| Timeline | Public, met and close-friend posts, location, paginated feed, likes, comments, search and sort of loaded pages. The shared core rotates close keys on the next close-friends post after removal. | Server-side search and post media controls are open. |
| Events and spaces | Create and list public events, join and reload attendance. Create and list spaces, save and unsave, and display stored coordinates when present. | Event venues, attendee identities, event leave, space visitors and related projects lack UI/API integration. |
| Profile and sharing | Account identity read from the server. Passkey enrollment and the setting controlling past met posts for future connections are real. | Public profile editing, profile sharing presets and linked-profile content remain fixture features. |

The feed is scoped to your own posts, accepted connections and followees. Audience and text filters operate on loaded pages. Comments open on demand and retrieve up to 50 replies. Real mode uses the existing paid-profile restrictions for posting and community writes. E2B grants test entitlement to synthetic accounts.

## Run the isolated tests

Follow the [staging and E2B recipe](staging-deploy.md). The suite includes signup, login, pairing, contact photos and edits, bidirectional Browser/CLI sync, encrypted browser-to-browser chat, rotation and grant exclusion, event and space persistence, and browser feed timing with signed fixture posts.
