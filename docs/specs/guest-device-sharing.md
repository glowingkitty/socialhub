# Guest device sharing and account login

## Browser and server boundaries

The web app loads from Vercel and talks over HTTPS to the SocialHub Rust API. A signed-out visitor can browse without creating a server account. The top-right profile shows a local guest identity. Choosing Share opens the same QR exchange used by People → Add Contact. A new guest device registers with the API when it first needs to connect.

React renders the UI and QR. A dedicated Web Worker runs the shared Rust core compiled to WASM. Rust owns identity keys, the protocol, signing, encryption, and message validation. It writes its encrypted device journal through the worker, which commits to IndexedDB before reporting success. A browser Web Lock keeps the journal to one writer.

## Local profile and consent

A visitor browses without any identity. The first action that needs one opens a compact sheet: tapping the profile button or Share, sending a connection request, starting a chat or saving a contact. The sheet asks for a username and the required "I accept the Terms of Use and the Privacy Policy" checkbox. Only after Continue does the Rust core create the device keys. The browser stores the username and the consent record locally: the acceptance time and the versions of both documents (`frontend/src/lib/local-profile.ts`). A newer document version asks for acceptance again. Local usernames use the account format but need not be unique. Signup checks the name globally and suggests free alternatives when it is taken. The drafts live in `docs/legal/`, and `scripts/sync-legal.sh` copies them into the web and Apple apps.

Guests and accounts use the same own-profile screen and the same Share panel. The header Share button and the own profile's Share both open it. For guests it shows the rotating connection QR.

## From QR to chat

1. The Rust core creates the anonymous device's authentication, signing and receiving keys locally. It submits only the public keys. The server issues an expiring registration challenge bound to those keys. The client solves the registration proof of work and signs the challenge. The server verifies both before issuing a session for the pseudonymous device.
2. Share requests an expiring QR token. The token has a version, issuer device ID, expiration, public-key fingerprint, and server HMAC. It carries neither a session bearer token nor a private key. The QR refreshes while the panel stays open.
3. The QR text is the server token, optionally followed by `#u=<username>` (`frontend/src/lib/connection-qr.ts`). The suffix lets the scanner's confirmation screen name the person. It never reaches the server. The other device scans the QR through People → Add Contact and sees the confirmation screen. Nothing is sent until the scanner taps "Send connection request". The receiving core asks the server to inspect the token, compares the returned public identity against the fingerprint from the QR, and signs a connection request. The issuing device sees an in-app banner, a badge on the People tab and one slim row above the People grid. It accepts or declines there. A pending request alone does not establish a chat.
   Each side seals its username to the other side's receiving key in a signed "peer card", end-to-end encrypted. Cards go out after the scan, after acceptance and after every rename. Both sides then show the other's username in People and Chats.
4. The accepted connection gives the clients the verified recipient identities for the messaging protocol. The clients initialize or join a Messaging Layer Security group, using the recipient device’s encrypted welcome and membership information. The server stores and delivers encrypted chat packets and the metadata used to route and order them. The recipients decrypt locally. The server can see network and delivery metadata, including device IDs, relationship and timing.
5. The device journal stores the guest's contacts and access to encrypted chats. Clearing site data removes this device's keys. Signing up from the same device upgrades its existing server identity and keeps its connections and chat access. Account key wrappers and device linking let an authorized device restore access.

The web app and CLI use the shared Rust messaging core. The SwiftUI Apple client still uses its local fixture repository and requires a live Rust binding to offer this server-backed guest flow natively.

## Signup, passkeys and authenticator login

- Signup verifies an email code before creating or upgrading the account. It preserves the same device identity on guest upgrade.
- Passkey login starts without an email address. The browser obtains a discoverable WebAuthn assertion, and the server verifies that assertion against an enrolled credential. A second assertion requests that credential's PRF output to unlock its existing wrapper. The PRF output remains on the device. The server releases encrypted key material after the authenticated assertion.
- Password login uses an account email and a six-digit authenticator-app code. Signed-in users enroll an authenticator in Account settings. The server checks the code, expiration window and last consumed time step before releasing the encrypted bundle and a short-lived challenge. The device unlocks the bundle with the password locally and signs the login challenge. The password is not sent to the API.
- Authenticator seeds are encrypted at rest and bound to the account ID. A dedicated `SOCIALHUB_AUTHENTICATOR_KEY` can be configured at deployment. The staging fallback derives the storage key from the existing Vault-provisioned secret with a separate context. Preserve that key when rotating deployment credentials or migrate the stored seeds first.
