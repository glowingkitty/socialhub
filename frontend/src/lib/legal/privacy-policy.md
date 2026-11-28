**DRAFT for legal review. Not legal advice. Not yet in force.**

Version: 2026-11-28-r2-draft

Last updated: 28 November 2026

# Privacy Policy

This policy explains what data SocialHub processes, where it is kept, who can read it and what rights you have. SocialHub is a preview. Features, providers and retention periods may change before launch, and this policy will be updated when they do.

SocialHub is built so that most of your data stays on your device or is end-to-end encrypted before it leaves it. The service still needs some data to work, and this policy is honest about that.

## Who is responsible

The controller under the EU General Data Protection Regulation (GDPR) is Marco Bartsch, Sorauer Str. 19, 10997 Berlin, Germany (see the [Imprint](/legal/imprint)).

Privacy questions and requests: [contact@openmates.org](mailto:contact@openmates.org). [Confirm a dedicated privacy address for SocialHub.]

[Data protection officer: not required for a controller with fewer than 20 people regularly processing personal data (§ 38 BDSG). Confirm.]

## The short version

- No ads, no advertising trackers, no analytics scripts and no tracking cookies.
- You can use SocialHub without an account ("guest"). A guest gives us no email address or phone number.
- Chats, your contact book and private posts are end-to-end encrypted. We cannot read them.
- Our servers still see some metadata: device and account IDs, who is connected to whom, when and how much data is sent, and your IP address while you are connected. We do not log IP addresses.
- Chat messages are stored on our server, end-to-end encrypted, for 30 days after sending, so all your devices can fetch them. They are not deleted earlier when they have been delivered.
- You can export all your data and delete your account in the app's settings menu, as a guest or with an account.
- Public profiles, public posts, events and places you publish are readable by us and by other users, because they are meant to be public. Public posts are checked automatically against the [Community Guidelines](/legal/guidelines) before others can see them.
- Your close-friends list is end-to-end encrypted. We cannot see who your close friends are.
- If you report an encrypted post or message, your device sends that one item's content to us so it can be checked (see "Moderation and reports").
- Map and place search on the web contact OpenStreetMap-based services directly from your browser (see "Maps and place search").
- Profile verification is optional. The face check runs only on your device; no video, photo or face data is saved or sent to us (see "Profile verification").

## What stays on your device

The app stores the following on your device only. We do not receive it unless a section below says so.

- Your device keys (identity, signing and receiving keys). Private keys never leave your device unencrypted.
- An encrypted device journal with your session, your contacts, your local username, your chats and your access to end-to-end encrypted chats. On the web it is kept in the browser's IndexedDB, encrypted by the app's core, with the main key wrapped by a non-extractable browser key. On Apple devices it is a file in the app's private folder, encrypted the same way, with the key in the system keychain.
- Your local username and your record that you accepted these terms and this policy (the date and the document versions), in the browser's local storage or the app's settings. They stay after you sign out, so the app knows you already accepted; "Delete account" removes them.
- Display preferences, such as appearance, colour palette, recently used emoji, the people view (list or map), video mute state and whether demo media is shown.
- In the public demo: the sample data, your contacts (with notes, messenger accounts, home city or address and where you met), chats, photos and posts you create, kept unencrypted in the browser's local storage and IndexedDB. On Apple devices, contacts you add and their photos are kept in the app's private folder (protected by the device's file encryption on iPhone and iPad).
- On Apple devices: temporary media files, decrypted copies of post photos and videos while you browse, and chat reminder notifications, which show the last message on the lock screen.
- Contact imports from a chat-app export file are read and processed on your device. The export is not uploaded.

This is strictly necessary storage for the app to work. It is not used for tracking, and we set no cookies at all.

If you are a guest, this device storage is the only copy of your contacts and keys. Clearing your browser's site data, removing the app or "Delete account" deletes them, and we cannot restore them. There is no backup or sync without an account. Some browsers (for example Safari) may delete site data of websites you have not used for a while; installing the web app to your home screen reduces this risk.

## What our servers process

### For every device, including guests

- A pseudonymous device identity: a random ID and your public keys. We never receive private keys.
- Short-lived registration and login challenges, including a small proof-of-work, to prevent automated sign-ups. These expire after about two minutes.
- Login sessions, stored only as a hash of the session token. Sessions expire after one day.
- Rotating connection codes for QR or NFC exchange (valid for about 25 seconds plus a few seconds of grace), and the resulting connection requests and accepted connections.
- Daily usage counters for guest devices (for example new connections and profile card views per day) to enforce fair-use limits. They are deleted after the day ends.
- Encrypted chat packets and the routing data needed to deliver and order them: conversation ID, sender and recipient device or account IDs, sequence numbers, times and sizes. Each message is stored for 30 days after sending, so every device of every member can fetch it, and then deleted. It is not deleted when it has been delivered.
- Encrypted chat attachments with their size and a checksum of the encrypted file.

### Additionally for accounts

- Your email address, to verify sign-up and to send login and security codes. Verification codes expire after 10 minutes.
- Your username and the profile fields you choose to publish.
- Encrypted key wrappers so you can restore your keys on a new device. We cannot open them without your password or passkey, and your password is never sent to us.
- Passkey data: the credential ID, public key, signature counter and an encrypted key wrapper.
- If you enable an authenticator app: the authenticator secret, encrypted at rest.
- An audit log of key releases to your devices (method, outcome, time and up to 120 characters of the app's user agent), so you can review sign-ins. It is kept for 90 days.
- Encrypted records that sync your contact book and settings between your devices.
- Throttling data for failed login attempts, to slow down guessing. It is deleted one day after the last failed attempt.

### Content you publish

- Public profile fields, public posts and their media, likes, follows, events (title, description, times, link) and places (title, category, description, address, hours, city) are stored so other users can see them. We can read this content.
- Private posts ("met" and "close friends") and their photos and videos are stored encrypted. The server sees the author, the time, the size, whether a post is for people you have met or for close friends, and which audience key version it uses, but not the content.
- Your list of close friends is stored only as an end-to-end encrypted record. Everyone you have met receives an encrypted key package of the same size for your close-friends posts, so the server cannot tell who your close friends are. It can still see when you change your close-friends list (not who changed), how many people you have met, and, when someone likes, comments on or opens the photos of a close-friends post, that this person could read it.
- You can delete your posts. A deleted post's text, key and media references are removed at once; its encrypted media files are deleted by maintenance within about a day.

### Moderation and reports

- **Public posts** are checked automatically before anyone else can see them: the text, the photos and, for videos, the poster frame and a few still frames. A post is published, not published (you see the reason) or held until a person reviews it. If the automatic check is unavailable, the post waits for a person.
- **Rejected public posts and strikes.** A public post the automatic check rejects is never published. We keep a record of it (its text and media, the category and the check's result, the time and your account) so a person can review mistakes, together with the strike it caused. We keep this record for 90 days, or longer while the strike or a suspension it caused is still active. Only SocialHub's moderation staff can access it. Strikes count for 30 days; after three strikes in 30 days the account is suspended and our administrator is told by email.
- **Encrypted posts are not scanned.** We never check met or close-friends posts, chats or your contacts automatically.
- **Reports.** When you report a post, a profile or a chat message, we store the report, your account ID, the reason and your optional note. For an encrypted post your device sends that one post's content key, so we can decrypt and check exactly that post (its text and photos) and verify that the author really posted it. No other keys or posts are disclosed. For a chat message or a profile, your device sends the text you see. A reported post is hidden for you at once. The reported content is checked automatically and reviewed by a person; the person you reported is not told who reported them.
- **Profile photos.** Only accounts can add profile photos. Each photo is checked once when you upload it: for the community guidelines, nudity, whether it looks AI-generated and, for your private photo, whether it clearly shows a face. Your **private photo** is sent to our check over an encrypted connection **before** your device encrypts it; we keep only the result of the check and a fingerprint (SHA-256 hash) of the photo, never the photo in readable form. Your device then encrypts it, and only people you've met receive the key. Your **public photo** is stored readable, like public posts, and shown to everyone.
- **AI-generated and nudity checks.** Public post photos and videos (still frames) and profile photos are sent to Sightengine (Sightengine SAS, France; processing may happen in the EU, Canada or the USA) to detect nudity, AI-generated pictures and faces. Sightengine deletes them after processing. [Confirm the data processing agreement and region.]
- **Known child sexual abuse material.** To find known abuse material, we compare public post photos and video frames, reported content and profile photos (the private one at the upload check) with lists of known material from Microsoft PhotoDNA and the Canadian Centre for Child Protection (Arachnid Shield), and may use Google's Content Safety service to prioritise review. If there is a match, the content is blocked and deleted at once (we keep only its fingerprint and the report details), it is reported to the competent authorities as the law requires, and the account is suspended. [Not active yet: the providers must approve SocialHub first.]
- **Automatic check provider.** The automatic check uses a moderation model run by TypeSafe AI (USA), "Jev". It receives the text and images to check, not your identity. [It is not active yet: until it is, every public post is reviewed by a person. A data processing agreement and transfer safeguards must be in place before it is switched on.]
- **Retention.** The content attached to a report is deleted 90 days after the report is decided; the record of the decision is kept for one year. [Durations to be confirmed.] Content that must be reported to the authorities by law is kept as long as the law requires.

### Rate limiting and abuse protection

To protect the service from abuse, we keep short-lived counters in a cache. A counter may be keyed by your device or account ID, a hash of your email address, a hash of your IP address (guests and sign-up only), or the type of action. Counters expire automatically after windows of between one minute and 24 hours. They are not used for profiling.

### Server logs

Our API server does not write request logs: it records no IP addresses, user agents, account IDs or email addresses in logs. It only logs technical errors without personal data. Your IP address is used while your device is connected and, for guests and sign-up, as a hashed rate-limit key (see above); it is not stored in our database. Container logs are rotated by size (at most three files of 10 MB per service) and are not sent anywhere else. [Confirm that the hosting provider's front proxy does not keep access logs, or name its retention.]

### Usernames between connected people

An upcoming change exchanges usernames and similar details between connected people as sealed, end-to-end encrypted "peer cards". After that change the server only forwards them and cannot read them.

## What is end-to-end encrypted

End-to-end encrypted, unreadable by us: chat messages and chat attachments (using Messaging Layer Security), your contact book, synced records, private posts and their media, your close-friends list, and your key backups. The only exception is content you choose to report (see "Moderation and reports").

Not end-to-end encrypted, readable by us: your email address and username (accounts), public profile fields, public posts, events, places, likes and follows.

Metadata we can always see: device and account IDs, which devices and accounts are connected, which conversations a device belongs to, when messages are sent, their sizes, and your IP address while your device is connected. Encryption does not hide this.

No encryption can stop a person you chat with from copying or forwarding what you send them.

## Profile verification (optional)

You can choose to verify that your private profile photo really shows you and is recent. People you have met then see a small badge next to your name. Nobody has to do this, and nothing else in the app depends on it. We never ask for an ID document.

**What happens on your device.** After you agree on the consent screen, your camera opens. You move your head around and then follow a few head movements in a random order (left, right, up, down), so a photo or a recorded video can't pass. The app compares a few still images of your face from the camera with your private photo, using face-recognition software that runs inside the app on your device (in the browser or the Apple app). This is processing of biometric data, a special category of personal data (Art. 9 GDPR).

**What is never saved or sent.** The camera video, the still images, the facial landmarks and the face "fingerprints" (embeddings) the software computes stay in your device's memory only for the few seconds of the check and are then discarded. They are not stored on your device, not uploaded, not sent to us or to anyone else. The face-recognition models are downloaded from our own servers (web) or come with the app (Apple); no third-party service takes part in the check.

**What we receive and store.** Only the result, signed by your device: that you verified, the date and time, which method was used (app and model version), how many head movements you completed, and a fingerprint (SHA-256 hash) of the private photo you were verified against. This is not biometric data: it cannot be turned back into your face. We use it to show the badge to people you have met (never on your public profile and never to strangers).

**How long.** The badge ends automatically when you change or remove your private photo (we then delete the result) or 12 months after the check. You can remove it at any time in the settings menu ("Profile verified" → "Remove verification"); this deletes the result from our server. It is also deleted with your account and included in your data export.

**What it means and what it doesn't.** The badge means your app confirmed a live face matching your private photo. It is not an identity check, does not confirm your name or age, and can be wrong in rare cases. Because the check runs on your device, a manipulated app could fake it; please don't treat the badge as proof of identity.

**Legal basis.** Your explicit consent (Art. 9(2)(a) and Art. 6(1)(a) GDPR), given on the consent screen before each check. You can withdraw it at any time by removing the verification; this does not affect checks done before. [For legal review: whether on-device processing that never reaches the controller still counts as processing by the controller; we treat it as such to be safe. A data protection impact assessment (Art. 35) is prepared in docs/specs/profile-verification.md.]

## How long we keep data

- Chat messages: deleted from our servers 30 days after sending, whether or not they were delivered. Your devices keep their own copies.
- Chat attachments and chat media: deleted from our servers 7 days after upload.
- Posts: until you delete them. Media of a deleted post: about one day.
- Reports: the reported content 90 days after the decision; the report itself one year after the decision. Undecided reports lose their content after one year.
- Rejected public posts: 90 days, or longer while a strike or suspension they caused is active. Strikes: 30 days.
- Profile photo checks: the result and a fingerprint of each photo, as long as the account exists.
- Profile verification: the signed result and a fingerprint of the verified photo, until you change or remove that photo, remove the verification or delete your account; it is not shown after 12 months. No video, images or face data are ever stored. Reports of known child sexual abuse material: only fingerprints and report details, as long as the law requires (by default one year); the material itself is never stored.
- Unfinished uploads: about one day. Records of expired files: 30 days.
- Registration and login challenges: about 2 minutes. Email codes: 10 minutes. Login sessions: 1 day.
- Connection codes: seconds. Declined connection requests: 30 days. Unanswered requests: 90 days.
- Guest daily counters: until the end of the day (UTC). Rate-limit counters: up to 24 hours.
- Failed-login throttling: one day after the last failed attempt. Key-release log: 90 days.
- Deleted synced records: a deletion marker is kept for 180 days so your other devices can catch up.
- Account data, public content, connections and guest device identities: until you delete them in the app. [An expiry for guest identities that are not used for 12 months is proposed.]
- After a deletion: a marker with your random ID only (no name, email or content) for 90 days so your other devices and connected people learn about it, and a log entry with only the number of deleted items for one year.
- Backups: [none yet. Planned: encrypted, kept 14 days. Deleted data is not restored from a backup; it disappears when the backup rolls over.]

## Deleting your data

You can delete your data yourself in the settings menu with "Delete account", as a guest or with an account. Before you delete, you can export your data ("Export my data").

- **Guest:** we delete everything this device stored (keys, contacts, chats, posts, settings, your local username and consent record) and, if your device went online, its registration on our server with its connections, connection codes and requests, usage counters, the names you shared with connected people and the messages still waiting on the server.
- **Account:** you confirm with your passkey, your authenticator app or a code we email you. We then delete your account, email address, username, passkeys, authenticator, sessions, devices and keys, your encrypted contacts and settings, your connections and requests, your profile and profile pictures, your posts with their photos and videos (from our file storage too), likes, follows, events, places, saves, reports you filed, and the messages you sent that are still waiting on the server for others. Group chats you started are closed. Your other devices are signed out and clear themselves the next time they connect. We send a confirmation to your email address.
- **What others keep:** messages you already sent stay on the devices of the people who received them; we cannot delete them there. Connected people see that you deleted your account and lose access to your posts. Their replies to your posts stay.
- **What we keep, and why:** records about reports concerning you and moderation decisions for their retention period (Art. 17(3)(b) and (e) GDPR, and our legitimate interest in preventing abuse); if your account was suspended when you deleted it, a hash of your email address until the suspension ends (at most 90 days) so it cannot be lifted by signing up again; evidence that the law requires us to preserve and report, such as child sexual abuse material, for as long as the law requires.

You can also ask us at [contact@openmates.org](mailto:contact@openmates.org).

## Who else receives data

We do not sell your data and we do not share it with advertisers. We use these service providers (processors), bound by data processing agreements:

- Web hosting of the app's files: Vercel Inc. (USA). When you open the web app, Vercel receives your IP address and standard request data.
- Server hosting for the SocialHub API, database, cache and encrypted file storage: [Hosting provider, location]. [Planned: an EU provider and region.]
- Email delivery: Brevo (Sendinblue SAS, France), which receives your email address and the content of verification and security emails.
- Automatic moderation of public posts and reported content: TypeSafe AI (USA), receiving the text and images being checked. [Not active yet; see "Moderation and reports".]
- Apple (App Store, TestFlight) and your device's operating system, under their own terms, when you use the Apple app.

### Maps and place search

- Web: map tiles are loaded directly from OpenStreetMap's tile servers (tile.openstreetmap.org). Place and address search uses Photon (photon.komoot.io), and "places near me" uses the Overpass API (overpass-api.de). These services receive your IP address, the map area you view, the text you type in a place or address search, and, if you allow location access, your approximate coordinates when you ask for nearby places. They are run by independent third parties with their own privacy policies. [Confirm whether to proxy these requests or list the providers as independent controllers.]
- Apple app: maps, place search and address lookup use Apple Maps (MapKit), under Apple's privacy policy.
- Location is used only when you choose to look up a place, and only with your permission. We do not store your location on our servers unless you publish it, for example as a place or a meeting location.

### Links to other apps

Contact links (for example to messaging or social apps) open those apps or websites only when you tap them. Nothing is sent to them before that.

## International transfers

Some providers (such as Vercel) are based in the USA. Where personal data is transferred outside the EU/EEA, we rely on the EU-US Data Privacy Framework or the European Commission's Standard Contractual Clauses. [To be confirmed per provider.]

## Legal bases

- Providing the service you asked for (contract, Art. 6(1)(b) GDPR): device identity, connections, message delivery, account, sign-in, sync and publishing.
- Our legitimate interests in security and abuse prevention (Art. 6(1)(f) GDPR): rate limiting, proof-of-work, login throttling, key-release audit log and server logs.
- Your consent (Art. 6(1)(a) GDPR): device location for place suggestions, camera, photos and NFC. You can withdraw consent at any time in your browser or device settings.
- Your explicit consent (Art. 9(2)(a) GDPR) for the optional profile verification, which compares your live camera image with your private photo on your device (see "Profile verification").
- Legal obligations (Art. 6(1)(c) GDPR), where the law requires us to keep or disclose data.

Storage on your device is limited to what is strictly necessary for the service you requested (Art. 5(3) ePrivacy Directive and its national implementations, such as § 25 TDDDG in Germany).

## Push notifications

The app does not collect push notification tokens today. We will update this policy before system notifications are introduced.

## Automated decisions

We do not make decisions with legal or similarly significant effects based solely on automated processing. Automatic limits (rate limits, daily guest limits) only slow down or pause actions. The automatic check of public posts can keep a post from being published or hide a reported post until a person reviews it; you are told the reason and can ask for a person to look at it again. Three rejected public posts within 30 days suspend the account for 30 days; a person then reviews it and can lift the suspension or remove a strike. Accounts are never closed by an automatic check alone.

## Your rights

You have these rights under the GDPR, and this is how you use them:

- **Access and portability (Art. 15 and 20):** "Export my data" in the settings menu downloads a ZIP with all data on your device and, with an account, everything our server holds about you, decrypted on your device, in a machine-readable format (JSON) with the original files and a readable overview.
- **Rectification (Art. 16):** edit your profile, username, contacts, posts and settings in the app, or write to us.
- **Erasure (Art. 17):** "Delete account" in the settings menu (see "Deleting your data"). You can also delete single posts, contacts and connections.
- **Restriction (Art. 18) and objection (Art. 21):** write to [contact@openmates.org](mailto:contact@openmates.org). We answer within one month.
- **Withdrawing consent:** turn off location, camera, photos or NFC in your browser or device settings at any time.

We may ask you to confirm it is you before we act on a request by email. Because we cannot read end-to-end encrypted content, the export decrypts it on your device.

You also have the right to lodge a complaint with a data protection supervisory authority, in particular in the EU country where you live or work. The authority responsible for us is the Berlin Commissioner for Data Protection and Freedom of Information (Berliner Beauftragte für Datenschutz und Informationsfreiheit). [Confirm.]

## Children

SocialHub is for people aged 16 and older. [Confirm the minimum age: 16 matches the German age of digital consent (Art. 8 GDPR) without parental consent; a lower age needs a parental consent process.] If we learn that a younger person uses SocialHub, we delete their account. Parents can contact us at [contact@openmates.org](mailto:contact@openmates.org).

## Cookies and local storage

SocialHub sets no cookies and uses no tracking, analytics or advertising technology. The local storage described in "What stays on your device" is strictly necessary for the service you asked for, so no consent banner is needed (§ 25(2) No. 2 TDDDG).

## Data breaches

If a breach of personal data is likely to put your rights at risk, we report it to the supervisory authority within 72 hours and tell you without undue delay if the risk is high (Art. 33 and 34 GDPR).

## Changes

When this policy changes, its version changes. The app will show the new version and ask you to read and accept it before you continue.

## Source code

SocialHub's source code is planned to be published under the GNU Affero General Public License v3.0, so anyone can check how the app handles data.
