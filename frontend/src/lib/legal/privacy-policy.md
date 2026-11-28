**DRAFT for legal review. Not legal advice. Not yet in force.**

Version: 2026-11-28-draft

Last updated: 27 November 2026

# Privacy Policy

This policy explains what data SocialHub processes, where it is kept, who can read it and what rights you have. SocialHub is a preview. Features, providers and retention periods may change before launch, and this policy will be updated when they do.

SocialHub is built so that most of your data stays on your device or is end-to-end encrypted before it leaves it. The service still needs some data to work, and this policy is honest about that.

## Who is responsible

The controller under the EU General Data Protection Regulation (GDPR) is [Company name], [Postal address], [Country].

Privacy questions and requests: [privacy@example.org]. General contact: [contact@example.org].

[Data protection officer: name and contact, or a statement that none is required.]

[EU representative, if the controller is outside the EU: name and contact.]

## The short version

- No ads, no advertising trackers, no analytics scripts and no tracking cookies.
- You can use SocialHub without an account ("guest"). A guest gives us no email address or phone number.
- Chats, your contact book and private posts are end-to-end encrypted. We cannot read them.
- Our servers still see some metadata: device and account IDs, who is connected to whom, when and how much data is sent, and your IP address while you are connected.
- Public profiles, public posts, events and places you publish are readable by us and by other users, because they are meant to be public. Public posts are checked automatically against the [Community Guidelines](/legal/guidelines) before others can see them.
- Your close-friends list is end-to-end encrypted. We cannot see who your close friends are.
- If you report an encrypted post or message, your device sends that one item's content to us so it can be checked (see "Moderation and reports").
- Map and place search on the web contact OpenStreetMap-based services directly from your browser (see "Maps and place search").

## What stays on your device

The app stores the following on your device only. We do not receive it unless a section below says so.

- Your device keys (identity, signing and receiving keys). Private keys never leave your device unencrypted.
- An encrypted device journal with your contacts, your local username, your chat state and your access to end-to-end encrypted chats. On the web it is kept in the browser's IndexedDB, encrypted by the app's core, with the main key wrapped by a non-extractable browser key.
- Your record that you accepted these terms and this policy: the date and the document versions.
- Display preferences, such as appearance, colour palette, recently used emoji, the people view (list or map), video mute state and whether demo media is shown.
- Photos and posts you create in the demo, kept in local browser storage.
- On Apple devices: app files in the app's private Application Support folder, temporary media files, and preferences in the system's app settings.
- Contact imports from a chat-app export file are read and processed on your device. The export is not uploaded.

This is strictly necessary storage for the app to work. It is not used for tracking, and we set no cookies for tracking or advertising.

If you are a guest, this device storage is the only copy of your contacts and keys. Clearing your browser's site data or removing the app deletes them, and we cannot restore them. There is no backup or sync without an account. Some browsers (for example Safari) may delete site data of websites you have not used for a while; installing the web app to your home screen reduces this risk.

## What our servers process

### For every device, including guests

- A pseudonymous device identity: a random ID and your public keys. We never receive private keys.
- Short-lived registration and login challenges, including a small proof-of-work, to prevent automated sign-ups. These expire after about two minutes.
- Login sessions, stored only as a hash of the session token. Sessions expire after one day.
- Rotating connection codes for QR or NFC exchange (valid for about 25 seconds plus a few seconds of grace), and the resulting connection requests and accepted connections.
- Daily usage counters for guest devices (for example new connections and profile card views per day) to enforce fair-use limits. They are deleted after the day ends.
- Encrypted chat packets and the routing data needed to deliver and order them: conversation ID, sender and recipient device or account IDs, sequence numbers, times and sizes.
- Encrypted chat attachments with their size and a checksum of the encrypted file.

### Additionally for accounts

- Your email address, to verify sign-up and to send login and security codes. Verification codes expire after 10 minutes.
- Your username and the profile fields you choose to publish.
- Encrypted key wrappers so you can restore your keys on a new device. We cannot open them without your password or passkey, and your password is never sent to us.
- Passkey data: the credential ID, public key, signature counter and an encrypted key wrapper.
- If you enable an authenticator app: the authenticator secret, encrypted at rest.
- An audit log of key releases to your devices (method, outcome, time and up to 120 characters of the app's user agent), so you can review sign-ins.
- Encrypted records that sync your contact book and settings between your devices.
- Throttling data for failed login attempts, to slow down guessing.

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
- **Known child sexual abuse material.** To find known abuse material, we compare public post photos and video frames, reported content and profile photos (the private one at the upload check) with lists of known material from Microsoft PhotoDNA and the Canadian Centre for Child Protection (Arachnid Shield), and may use Google's Content Safety service to prioritise review. If there is a match, the content is blocked, preserved securely as evidence and reported to the competent authorities as the law requires, and the account is suspended. [Not active yet: the providers must approve SocialHub first.]
- **Automatic check provider.** The automatic check uses a moderation model run by TypeSafe AI (USA), "Jev". It receives the text and images to check, not your identity. [It is not active yet: until it is, every public post is reviewed by a person. A data processing agreement and transfer safeguards must be in place before it is switched on.]
- **Retention.** The content attached to a report is deleted 90 days after the report is decided; the record of the decision is kept for one year. [Durations to be confirmed.] Content that must be reported to the authorities by law is kept as long as the law requires.

### Rate limiting and abuse protection

To protect the service from abuse, we keep short-lived counters in a cache. A counter may be keyed by your IP address, your device or account ID, a hash of your email address, or the type of action. Counters expire automatically after windows of between one minute and 24 hours. They are not used for profiling.

### Server logs

Our servers write technical logs (for example time, request path, status code and errors). Logs are configured not to contain message content, email addresses, codes or tokens. We plan to keep them for about 14 days. [Confirm whether IP addresses appear in web server or reverse-proxy logs, and the exact retention.]

### Usernames between connected people

An upcoming change exchanges usernames and similar details between connected people as sealed, end-to-end encrypted "peer cards". After that change the server only forwards them and cannot read them.

## What is end-to-end encrypted

End-to-end encrypted, unreadable by us: chat messages and chat attachments (using Messaging Layer Security), your contact book, synced records, private posts and their media, your close-friends list, and your key backups. The only exception is content you choose to report (see "Moderation and reports").

Not end-to-end encrypted, readable by us: your email address and username (accounts), public profile fields, public posts, events, places, likes and follows.

Metadata we can always see: device and account IDs, which devices and accounts are connected, which conversations a device belongs to, when messages are sent, their sizes, and your IP address while your device is connected. Encryption does not hide this.

No encryption can stop a person you chat with from copying or forwarding what you send them.

## How long we keep data

- Chat messages: deleted from our servers 30 days after sending. Your devices keep their own copies.
- Chat attachments: deleted from our servers 7 days after upload.
- Posts: until you delete them. Media of a deleted post: about one day.
- Reports: the reported content 90 days after the decision, the decision record one year. [To be confirmed.]
- Rejected public posts: 90 days, or longer while a strike or suspension they caused is active. Strikes: 30 days.
- Profile photo checks: the result and a fingerprint of each photo, as long as the account exists. Evidence of known child sexual abuse material: as long as the law requires (by default one year).
- Unfinished uploads: deleted after about one day.
- Registration and login challenges: about 2 minutes. Email codes: 10 minutes. Login sessions: 1 day.
- Connection codes: seconds. Guest daily counters: until the end of the day (UTC).
- Rate-limit counters: up to 24 hours.
- Deleted synced records: a deletion marker is kept for 180 days so your other devices can catch up.
- Account data, public content and accepted connections: as long as the account or device identity exists. [Retention for unused guest identities, pending connection requests and deleted accounts to be confirmed.]
- Backups: about 14 days, encrypted. [To be confirmed.]

## Deleting your data

- Guest: clear the site data in your browser or remove the app. This deletes your keys and contacts on that device. Your pseudonymous device identity and connections remain on our server until [retention for unused guest identities]; encrypted chat packets expire as described above. You can ask us to delete the server-side identity by contacting [privacy@example.org].
- Account: you can disconnect from people and delete synced records in the app. Full account deletion is currently handled by request to [privacy@example.org]. [An in-app deletion function is planned.]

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
- Legal obligations (Art. 6(1)(c) GDPR), where the law requires us to keep or disclose data.

Storage on your device is limited to what is strictly necessary for the service you requested (Art. 5(3) ePrivacy Directive and its national implementations, such as § 25 TDDDG in Germany).

## Push notifications

The app does not collect push notification tokens today. We will update this policy before system notifications are introduced.

## Automated decisions

We do not make decisions with legal or similarly significant effects based solely on automated processing. Automatic limits (rate limits, daily guest limits) only slow down or pause actions. The automatic check of public posts can keep a post from being published or hide a reported post until a person reviews it; you are told the reason and can ask for a person to look at it again. Three rejected public posts within 30 days suspend the account for 30 days; a person then reviews it and can lift the suspension or remove a strike. Accounts are never closed by an automatic check alone.

## Your rights

You have the right to access, correct, delete, restrict and port your data, and to object to processing based on legitimate interests. Where processing is based on consent, you can withdraw it at any time. Contact [privacy@example.org].

Because we cannot read end-to-end encrypted content, we cannot hand it out or correct it. You can export or delete it on your own devices.

You also have the right to lodge a complaint with a data protection supervisory authority, in particular in the EU country where you live or work. [Name the lead supervisory authority.]

## Children

SocialHub is not meant for people under [minimum age]. [Confirm the minimum age and any parental consent rules.]

## Changes

When this policy changes, its version changes. The app will show the new version and ask you to read and accept it before you continue.

## Source code

SocialHub's source code is planned to be published under the GNU Affero General Public License v3.0, so anyone can check how the app handles data.
