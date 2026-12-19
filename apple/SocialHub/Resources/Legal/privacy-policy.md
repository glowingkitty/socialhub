**DRAFT for legal review. Not legal advice. Not yet in force.**

Version: 2026-12-07-draft

Last updated: 7 December 2026

# Privacy Policy

This page explains, in plain words, what SocialHub keeps about you, where, for how long, who can see it, and what you can do about it. SocialHub is a preview, so details may change before launch. When they do, we update this page and ask you to read it again.

## Who we are

SocialHub is run by Marco Bartsch, Sorauer Str. 19, 10997 Berlin, Germany (see the [Imprint](/legal/imprint)). He is responsible for your data under the EU General Data Protection Regulation (GDPR).

Questions and requests: [contact@openmates.org](mailto:contact@openmates.org). Authorities and anyone with a legal request: [legal@example.org](mailto:legal@example.org), in English or German. [Marco: confirm both addresses. A data protection officer is not required for a team of this size; confirm.]

## The short version

- No ads, no tracking, no analytics and no cookies.
- You can use SocialHub as a guest, without an email address or phone number. Guests can send text in chats and can play or download media they receive. Sending voice messages, photos, videos, files or stickers that include files requires an account.
- Your chats, your contact book, and posts, events and projects for people you have met are end-to-end encrypted: only you and the people you share them with can read them. We can't.
- Voice and video calls are end-to-end encrypted too: we and our relay pass on scrambled audio and video only. We see who called whom and when, not what you say.
- Chats and calls between people who all use the current app are also post-quantum end-to-end encrypted, and the app says so for each chat and call. Some things are not covered yet, such as notifications and emails; see "Post-quantum encryption" below.
- Only what you publish for everyone is readable on our side: public posts, public events and projects, places, your public profile, and your username.
- We keep as little as possible, and delete it as soon as we no longer need it.
- In the settings menu you can download all your data ("Export my data") and delete everything ("Delete account"), as a guest or with an account.
- No profile picture, background or group photo ever goes to a moderation, AI or other outside service, public or private. Your device checks your private profile photo and private background before encrypting them; neither goes to us unencrypted. People you've met can privately confirm that a picture looks like you.

## What stays on your phone or computer

Most of SocialHub lives on your device:

- your keys, which lock and unlock your encrypted data;
- your contacts, notes, where you met people, your chats and messages, kept in an encrypted store;
- a copy of your chat list (each chat's name, small picture, last message, unread count and order), encrypted with a key that stays on that device, so Chats opens at once; nothing in it is sent to us, and signing out deletes it;
- your username and the date you accepted these terms;
- your display settings, such as light or dark mode.
- if you turn on the app lock (it is off unless you do): when to lock, and on the web a check value of your PIN, never the PIN itself. On iPhone, iPad and Mac the lock uses Face ID, Touch ID or your device passcode, which stay with your device's system; we never see them.
- reminders: on Apple devices, the reminder notifications the app schedules, which show only the chat's or person's name ("Chat with Christopher is waiting for your reply"), never the message. On the web, if you allow notifications, a small reminder helper (a "service worker") and an encrypted list of your chat names, so a reminder can say who is waiting while SocialHub is closed. Signing out deletes them.

On iPhone, iPad and Mac, this data stays inside the app, encrypted, and is not included in device or iCloud backups. On the web it stays in your browser. Signing out removes all of it from that device.

As a guest, your device holds the only copy of your contacts. If you clear your browser's data, remove the app, sign out, or restore your phone from a backup, they are gone and we cannot bring them back. Create an account to keep them in sync.

## Problem reports

The app keeps recent technical logs on this device for 30 minutes by default. In Settings → Privacy and security → Diagnostics you can change the retention, view the logs, delete them or turn collection off. The logs hold app and connection information, error and call states, and storage counts and sizes. They exclude your communications, file contents and names, contacts, keys and credentials.

If you choose Report a problem, you can review the description you wrote, a screenshot you chose to attach and recent device logs. On Apple devices you can also choose whether to include a crash summary. The app sends this information when you select Send report. We encrypt the report at rest, keep it for up to 90 days and use it to investigate the problem. Authorized support operators can read it. A private notification announces that a report arrived without sharing its contents.

## What our server keeps

### For everyone

- **A private profile picture for signed-up accounts.** Your device checks it before encrypting it. Once both people confirm that they’ve met, their devices automatically share their current private pictures with each other using end-to-end encryption. The pictures update when either person replaces theirs. A public picture is optional.
- **A random identity for your device**, so others can connect and chat with you. A guest identity is deleted when your device hasn't connected for 3 months. We tell you this once when it is created.
- **Who you are connected with**, because the server needs it to deliver messages and to let only the people you have met see your private posts.
- **Your messages, encrypted, for 30 days**, so all your devices can pick them up. We can't read them. After 30 days they are deleted from our server, delivered or not. Files, photos, videos and voice messages you send in chats are kept, encrypted, only until every device they were sent to has downloaded them (including your own other devices), and at most 30 days; after that they exist only on the devices. For this, each of your devices tells us once a day that it exists and whether it is the app or a browser, and tells us which encrypted files it has downloaded (random numbers only). When you get a new phone, your other device sends it your chats and files end-to-end encrypted through our server; we pass on pieces we can't read. Your device makes the small previews of photos and videos and removes their location and camera details before encrypting them, so we never see them. Files can be up to 100 MB each and are encrypted on your device before they are uploaded in pieces; we can't open or check them, so the app warns you before opening apps, scripts and archives. A voice message's waveform (the bars you see) is made on the sender's device and travels encrypted with the message. While you record a voice message, what you've recorded so far is kept only on your device, so it isn't lost if you move around the app or the page or app closes; it is removed when you send or delete it, sign out or delete your account.
- **Voice messages are transcribed on-device.** *Draft — for lawyer review (§201 StGB, GDPR).* The Apple apps make transcripts on-device using installed speech models. The web uses Whistle by Cactus Compute in your browser and marks the result as rough. Your browser downloads the model once from SocialHub and caches it. When a voice message has no transcript, an eligible device in the chat can transcribe it automatically. The first valid transcript is shared with the chat using end-to-end encryption, linked to the original message. Chat participants can read it. SocialHub and the speech providers cannot read the audio or transcript.
- **The speech model download.** *Draft — for lawyer review (GDPR).* The app doesn't include the model (about 337 MB). Your device downloads it from Hugging Face (Hugging Face, Inc., USA) after you confirm the size, using Wi-Fi or an unmetered connection. Hugging Face sees your IP address and which model files are requested, nothing else. For languages this model doesn't cover, the app downloads a different on-device model (Whisper, through WhisperKit) from Hugging Face the same way. You can remove the model in Settings → Storage. The app asks for consent to download it again.
- **The model's licence check.** *Draft — for lawyer review (GDPR).* About once a month per device, and when the model is first used, the speech model's software asks its maker, **Desert Ant Labs** (the Netherlands), for a licence over the internet (`events.desertant.com`). The request contains only: a random number the software creates on your device for this app (not linked to your account, your name or Apple's device identifiers), the model's name and version (`voz`, `v0.5.0`), the software's name and version, the platform (`ios`; on a Mac `server`), and the app's identifier (`dev.socialhub.app`). Desert Ant Labs also sees your IP address, as with any internet request; it says it doesn't store it, and it is responsible for this data itself (an independent controller under its terms). No audio, no text and no transcription results are ever part of it. Transcribing works without it, also offline.
- **Call transcripts and summaries are made only on a device, and only when everyone in the call allows it.** *Draft — for lawyer review (§201 StGB, GDPR).* In a voice or video call (one-to-one or group), anyone can tap "Transcribe". Everyone else in the call is then asked "Allow this call to be transcribed on device?" with Allow and Decline. Nothing is transcribed until **everyone** has allowed it; if anyone declines, it doesn't start and the person who asked sees that. Someone who joins a call that is being transcribed is asked too, and transcription pauses until they allow it. **One** device in the call does the transcribing for everyone: the devices tell each other only what they can do (whether they have downloaded speech and summary models, and whether they are a Mac, charging or low on battery), and all of them pick the same one: the most capable, then the one with the most power. If it leaves or fails, the next one takes over. That device listens to its own microphone and to each other person's call audio it already receives (one stream per person, so each line names who said it), with the same on-device speech model as voice messages. A browser on a computer can do it roughly with a small speech model that runs in the browser, only when no app in the call can; phones' browsers can't. When the call ends, the same device writes a short AI summary of the transcript on the device, when an optional local summary model is installed and selected. If the device has no summary model, another participant’s app can make one later. The selected model’s weights are downloaded from the model host on request. The model host receives no messages, transcripts, summaries or license telemetry. No audio and no text leaves a device unencrypted, and nothing is sent to us, to Apple, to Desert Ant Labs or to anyone else. While it runs, the Transcribe button glows for everyone in the call and a line says which device transcribes and whether that device can make a summary, as a constant reminder. **Anyone** can stop it at any moment: it stops at once, and what was transcribed until then is kept, so you can talk off the record without ending the call; turning it on again asks everyone again and starts a new section. When the call ends, the sections (who said what, and when) and the summary (marked with the AI sparkle) are sent end-to-end encrypted into the chat, like messages, for the people in the chat; we can't read them, and anyone in the chat can delete them like other messages.
- **Delivered and read receipts**, encrypted. *Draft — for lawyer review (GDPR).* Each of your devices keeps one small record per chat with us: how far it has received the chat and, only while read receipts are on for everyone in that chat, how far you have read it, plus (in one-to-one chats) whether you turned read receipts on. It is encrypted so only the people in the chat can read it; we see only when your device updated it. Read receipts are off unless you turn them on; in a one-to-one chat they show only when both of you have them on, and in a group an admin turns them on or off for everyone. Your choices are kept in your encrypted settings. Only the chat's current members get them; they are deleted with the chat or your account.
- **"Active today" for people you've met**, encrypted. *Draft — for lawyer review (GDPR).* People you've met in person (by scanning each other's code, or by confirming "We've met") see a rough "Active today", "Active this week" or "Active over a week ago" in your one-to-one chat and on your profile, and you see theirs; never an exact time, never in groups or for anyone else. Your device works out the day itself and adds it to the encrypted receipt record above, only when the day changes and after a random delay, so we can't read it and learn nothing new: we already see when your devices connect. We store no new data for it. It is on unless you turn off "Show when I was last active" in Privacy settings; then your contacts see nothing at once, and you don't see theirs either. Your choice is kept in your encrypted settings.
- **Group chats**: which chats are groups,
 who is in each group, who its admins are, when people joined, and who left (until their devices are removed from the group's encryption), because we need this to deliver messages and to let only admins add or remove people. A group's **name and photo are encrypted**: only its members can see them, and someone who leaves or is removed can't see later changes. When you name a group, the name is sent to us once to check it against our [Community Guidelines](/legal/guidelines) (see "Keeping SocialHub safe"); we don't keep it. A group photo is checked like a profile picture before your device encrypts it; we keep only the result and a fingerprint. New members can read messages from when they join, not earlier ones.
- **Calls**: who called whom (as random numbers, not names), in which chat, when the call started, was answered and ended, and how it ended (for example "missed"), for 30 days like messages. We need this to ring the right devices, to send "missed call" notifications and to limit how many calls someone can start. Everything that sets up the call (the technical details your devices exchange to connect) is encrypted on your device before it reaches us, and we delete it after two minutes. The sound itself is encrypted end to end: only you and the person you call can hear it. Your call history in the chat ("Voice call · 4:12") is an encrypted message like any other.
- **Who can call you:** for one-to-one calls, only people you have marked as met (by scanning each other's code, or by confirming "We've met"). Someone who writes to you through your profile link or a message request can't call you until you have both confirmed that you've met in person.
- **Group calls.** *Draft — for lawyer review (GDPR).* In a group call every device connects directly to every other device in the call (or through our relay, see below); there is no media server, and we never receive the audio or video. To let up to 6 people in (3 with video), we keep, while the call runs, which devices are in it (random numbers), whether each sends video, and when each last checked in; after the call only the same records as for other calls stay (who started it, in which group, when, how it ended), for 30 days. Every member of the group can join; people you haven't met in person are always connected through the relay, so they don't learn your IP address. A group call says "Post-quantum end-to-end encrypted" only when the whole group uses the post-quantum keys; otherwise it says "End-to-end encrypted".
- **Our call relay** passes on calls when a direct connection between the two devices is not possible, and always for connections you haven't met in person (or for everyone, if you turn on "Always relay calls to hide my IP address"). This keeps your IP address hidden from the other person. The relay sees the IP addresses of the two devices while the call runs, and only scrambled audio; it keeps no records of calls. Its access codes contain no account or name. Calls with people you met in person may connect directly, which lets the two devices see each other's IP address; turn on "Always relay calls" to avoid that.
- **Incoming calls while SocialHub is closed**: on iPhone and iPad, Apple delivers a wake-up to the app that holds only a random number for the call and, sealed to your device so Apple can't read them, the chat, whether it is a video call and the caller's name; we keep that device's push address (from Apple) until you sign out or delete your account. In a browser, the push address you allowed for notifications is used the same way.
- **Calls in your iPhone's Recents.** *Draft — for lawyer review (GDPR).* On iPhone and iPad, SocialHub calls use the system call screen. They are not added to the Phone app's Recents unless you turn on "Show calls in iPhone Recents" (Settings → Privacy and security, off by default). If you turn it on, iOS keeps the chat's name, the time and the length of each call in Recents and syncs that list to iCloud with your other Apple devices, under Apple's privacy policy; we receive nothing from it.
- **Notifications about messages, calls, likes and comments** (accounts only). *Draft — for lawyer review (GDPR).* Each of your devices makes its own notification key; the private part never leaves the device (on Apple devices the Keychain, in a browser its storage). We keep each device's public key until you sign out there or delete your account. When someone writes to you, calls you, likes or comments on your post, their device encrypts a short preview (their name, the group's name, and the first 140 characters of the message or comment) separately for each of your devices; we pass these sealed previews on with the notification and can't read them, and we don't keep them. Your device opens the preview and shows it; if it can't, it shows a general text ("New message"). We keep which kinds of notifications you turned off and which chats you muted (as random numbers, until you unmute or delete your account), so no notification is sent for them. Apple's push service (Apple devices) and your browser's push service (Google, Mozilla, Apple or Microsoft) deliver the notifications; they see the sealed preview, which they can't read, and random numbers for the chat or post.
- **Short-lived security data**: one-time sign-in codes (10 minutes), sign-ins (1 day), and counters that slow down abuse (at most 24 hours).
- **What chat reminders need** (accounts only), never your messages or names: for reminders about chats waiting for your reply, we use what we already keep to deliver messages (someone else wrote, you haven't written since), plus the delay you chose (2 days unless you change it or turn it off) and up to which message we already reminded you. A reminder you set yourself is encrypted with your other data, so we can't see which chat it is for; we only keep a random number and when it is due, and that reply reminders are paused for that chat. If you allow notifications in a browser, we keep that browser's push address (at Google, Mozilla, Apple or Microsoft) to send it a wake-up that holds only encrypted random numbers; your browser writes the reminder text itself. Signing out removes the push address; deleting your account removes all of it.
- **Cleared chats**: when someone clears a chat for everyone, the clear is an encrypted message; we delete the encrypted messages, photos, videos and files of that chat up to that point from our servers, and keep only which chat (a random number) and up to which message it was cleared, so the clear doesn't count as a message waiting for a reply.
- **Deleted chats**: when you delete a chat, we keep which chat (a random number) and up to which message you deleted it, so it stays deleted on all your devices and no reminder comes for it. Your devices delete their copies of those messages. The chat comes back only when someone writes to you again, and then only with the new messages. Deleting your account removes this too.

### Additionally with an account

- **Your email address**, to send you sign-in codes and important messages about your account.
- **Your username and your public profile.**
- **Your encrypted keys**, so you can sign in on a new device. We cannot open them without your password or passkey. We never receive your password.
- **Your encrypted contact book**, so it syncs between your devices.
- **Your encrypted sticker packs**, the ones you made or imported, so they sync between your devices. We see how many packs and stickers you have and how much space they take, not their names, pictures or where they came from. Stickers you send in a chat are encrypted for that chat like photos and deleted from our server after 7 days.
- **A list of when your keys were sent to a new device**, with the kind of device (for example "iPhone"), so you can check your sign-ins. It is kept for 90 days.
- **Your signed-in devices**, so you can see them in Settings > Security and sign any of them out: for each, the kind of device (for example "iPhone" or "Browser on Mac"), when it signed in and when it was last used. We do not keep IP addresses, locations or browser details for this. A device's entry is deleted 30 days after it was signed out, or 90 days after it was last used.
- **Security events**, so we can send you alerts and not too many of them: what happened (a new device signed in, your password, passkeys or recovery key changed, your recovery key was used), the kind of device and the time. They are kept for 90 days. We email you each alert and send it to your devices as a notification; these alerts can't be turned off.
- **How much you posted and uploaded this month and today** (counts only), so your plan's limits can be applied. Older counts are deleted after two months.
- **If you received the launch offer** (a free month of Plus for the first sign-ups): only your account, when it started and when it ends. It is deleted with your account.
- **The open beta's limit on accounts** is checked by counting the accounts that exist; we keep nothing extra about you for it.

### What you publish

- **Public posts, public events and projects, places, and your public profile picture** are readable by everyone, and by us, because they are meant to be public. A public event shows its title, description, time, address (and its place on the map) or online link, cover picture and any link you added. Public posts, events, projects and pictures are checked before others see them (see "Keeping SocialHub safe").
- **Posts for people you have met or close friends**, with their photos and videos, are encrypted. We see who posted, when, how big the post is and whether it is for people you met or for close friends, but not what it says. We can't see who your close friends are. The same goes for **events and projects** for people you have met, close friends or, for events, people you invite: we can't read their title, time, address or pictures. For an invite-only event we do see whom you invited.
- **Changing who can see a post and share links.** You can change who sees a post at any time. Making it public means it is checked first, like a new public post; making a public post private removes the public copy. You can share a post for people you have met or close friends by link: the key to read it is only in the link, never sent to us. We keep only a scrambled form of the link's code so we can hand out the encrypted post, and we don't keep a record of who opens it. Anyone with the link can read the post until you stop sharing; then the post is encrypted again with a new key and old links stop working.
- **Answers to events** (going, interested, not going): we know who answered, also for private events, so we can show how many are going. Everyone who can see the event sees only the numbers. People you are connected with see that you are going. The host sees who said "going" or "interested". Nobody gets a list of strangers. Leaving an event removes your answer.
- **Joined community events** (imported listings): the list of what you joined is end-to-end encrypted in your synced settings, so we cannot read it. Reminders for events you joined are made on your device. Events you are **interested in** and the events you are going to are kept the same way (end-to-end encrypted, unknown to us). You choose who sees them: only you, people you've met (default) or close friends; they get it inside their encrypted card, and we cannot read it.
- **Addresses of public events.** When you create a public event you choose who sees the address: everyone, or only people who sign up. With "only people who sign up", everyone else sees an area of about 500 m on the map instead. Its centre is moved at random away from the real place, once, so it can't be narrowed down. We store the exact address to show it to you and to the people who signed up (and, if you approve sign-ups, the ones you accepted), and it is checked against the Community Guidelines like the rest of the event.
- **Sign-ups and sign-up questions.** A host can approve each sign-up and ask questions. We know whether a sign-up is waiting, accepted or declined. Your answers are encrypted on your device for the host: only the host's devices can read them, we can't. They are deleted when you leave, when the event is deleted, and 30 days after the event ends. For a private event, your device tells us when that is (the date only, so we can delete them).
- **Links to other platforms.** If you add an event that lives elsewhere (for example a ticket page), we keep the link you paste. Neither our server nor the app ever opens or previews it; it opens only when someone taps it.
- **Likes and the number of followers** are visible. We do not keep a readable list of whom you follow: it is stored in a form only our server's secret key can link to you.
- **Your photos and videos: no originals, no hidden details.** Your device makes a copy of each photo and video in the sizes the app shows (photos at most 2560 pixels on the long side, videos at most 1080p) and uploads only those copies. The original file you picked is never uploaded and we never keep it. Before anything is uploaded, your device removes the details hidden in the file: where it was taken, the camera or phone, the date and time, editing software and comments. This applies to posts, chats, profile pictures, group photos and stickers. Files and voice messages you send in a chat are not shrunk, but your device removes their hidden details too before encrypting them: the author, company and editing history of PDFs and Office documents, the tags of music and voice recordings, and the location and camera data of photos and videos sent as files. A few kinds of files can't be cleaned safely and are sent as they are, for example password-protected documents and archives. The only detail ever added is a marker that a picture is AI-generated, and only when the check of a public post found it to be (see "AI labels before you post"); other pictures carry no marker at all. You can download your own posts' photos and videos from the post's menu, and they are in your data export, in the same quality and with the same removed details as everyone else sees them.

### How we protect the data that is not encrypted

We store email addresses for sign-up approval, and the list of whom you follow, only as scrambled values made with a secret key that is not in the database. A copy of the database alone does not reveal them. Our server keeps no logs of your IP address or your browser.

### Post-quantum encryption

Future quantum computers could break some of today's encryption methods, and encrypted data recorded now could be opened later. SocialHub therefore combines the usual methods with newer ones designed to resist known attacks by quantum computers. Someone would have to break both to read your data. No encryption can promise to stay unbroken forever, and we don't claim that it does.

What it covers:

- **Chats, one-to-one and in groups**, when everyone in the chat uses the current app. The chat's keys are set up with X25519 together with ML-KEM-768 (the standard FIPS 203). The chat then says "This chat is post-quantum end-to-end encrypted." If someone in it still uses an older app, it says "This chat is end-to-end encrypted." and switches to the post-quantum method by itself once everyone has updated.
- **Calls.** One-to-one call keys come only from post-quantum chats, and audio and video are encrypted with AES-256. The call screen says "This call is post-quantum end-to-end encrypted." Group calls use the group's keys: post-quantum when the whole group is, otherwise end-to-end encrypted, and the call screen says which.
- **Posts, events and projects for people you have met or close friends**, and the keys that bring your data to a new device: their keys are shared with the same combined method. Your account's identity is signed with ML-DSA-65 (the standard FIPS 204) as well as the usual method.

What it doesn't cover yet:

- **Notifications.** A browser wake-up (Web Push) is encrypted with the browser's push standard, which uses only the usual methods. On iPhone, iPad and Mac, Apple's push service delivers the wake-up. A wake-up holds only random numbers and, for messages, calls, likes and comments, a preview sealed to your device with the usual methods (X25519), never a readable message or name.
- **Emails** (sign-in codes and messages about your account) are ordinary emails. They are not end-to-end encrypted.
- **Chats with someone on an older app** stay end-to-end encrypted with the usual methods until everyone has updated.
- **The connection to our server** uses whatever your browser or device supports. End-to-end encryption doesn't depend on it.

## Keeping SocialHub safe

- **Checking public content.** Before a public post, event or project is shown, and after every edit of an event or project, it is checked automatically against our [Community Guidelines](/legal/guidelines): its text and pictures, and for videos a few still frames. We also check whether the pictures of public posts look AI-generated and show a label where appropriate. Profile pictures and backgrounds are not checked this way (see "Private profile photo checks"). If a check can't run, a person reviews the post instead. If an edit isn't allowed, the previous version stays.
- **Group names and photos.** A group's name is checked once against the guidelines before your device encrypts it. A group photo is checked for nudity only on your device, then encrypted for the group's members; it never goes to us unencrypted or to any moderation or AI service. We keep only the result (and for a photo, its fingerprints), never the name or the photo.
- **We never scan** your chats, your contacts or posts, events and projects for people you have met. They can only be reported.
- **Reports.** If you report something, we keep your report, the reason and your note. For an encrypted post, your device shares the key of that one post with us, so we can read exactly that post and nothing else. The person you report is not told who reported them. Reports about intimate images, threats to share them, fake or AI images of you, impersonation and child safety go to a person first.
- **Removal requests.** Anyone, with or without an account, can ask us to remove content with the form at /removal-request (also in Settings). We keep what you write in it and your email address, which we use only to confirm that we received your request and to tell you our decision.
- **Nude image warnings on iPhone, iPad and Mac.** If you turned on Sensitive Content Warning in your device settings, the app asks your device whether an image you receive may contain nudity and blurs it. This check runs only on your device: no image and no fingerprint of it is sent to us or anyone else.
- **Rejected posts and strikes.** A public post, event or project (or an edit of one) that breaks the guidelines is not published. We keep a copy for 90 days so a person can correct mistakes. A single rejected post gives no strike; we note only when it happened and which rule it broke (for 30 days), because three within 7 days count as one strike, and a threat of violence counts at once. A reported post that breaks the guidelines counts as a strike, and we tell its author by email and in the app (without saying who reported it). A strike counts for 30 days. After three strikes in 30 days the account is suspended until a person has reviewed it; it is not deleted.
- **Who made a decision.** When someone on our team makes a moderation decision, lifts or extends a suspension, or looks at reported material, we record who did it, what they did, why and when. This protects your appeal: you see that a person decided and when, but not who.
- **AI labels when you post.** Nothing is checked while you write a post. Only when you press Post with Everyone as the audience is each photo or video checked for AI generation (and against the guidelines, as above). Posts for people you have met or close friends are never checked, also if you first chose Everyone and then switched. We keep only the result for that photo or video (AI or not, and a score), never the picture. When a picture or video is found to be AI-generated, your device writes one marker into it saying so (the standard IPTC "digital source type", nothing else) and uploads it again, so the marker stays with the file when it is shared or downloaded. Posts for people you have met or close friends are never checked and never get this marker.
- **What the checks send, and to whom.** Nothing that identifies you (no name, email address or account details) goes to these services; only what is being checked:
  - **The moderation model** (Jev, run by TypeSafe AI): the text of a public post, event, project, group name or tag, and smaller copies (at most 960 pixels) of its pictures: every size of each photo and, for a video, its poster frame and four still frames.
  - **Sightengine**: one copy of each public post's photo (the feed size), or a video's poster frame and four still frames, to check for AI generation and nudity.
  - **Never sent to any of these services:** any profile picture or background, public or private, and group photos (see "Private profile photo checks").
- **What we keep from the checks.** The result of each check (allowed, held, blocked or labelled, with its category and score) as long as the post, picture or account exists; a rejected post for 90 days (see above); a picture's fingerprint where noted above; nothing of known abuse material except what the law requires for the report. The services themselves may keep what they receive only as their agreements with us allow. [Retention per provider to be confirmed in the data processing agreements.]

### Known child sexual abuse material

[SocialHub] accesses Shield by Project Arachnid (https://projectarachnid.ca), a program of the Canadian Centre for Child Protection Inc., to facilitate the detection and removal of child sexual abuse material and harmful-abusive material of children and survivors of child sexual abuse on its services.

Before publication, our server computes fingerprints (PDQ hashes) of public post images, sampled stills from public videos, and public profile images. Only those hashes are sent to the Canadian Centre for Child Protection in Canada. We use EU Standard Contractual Clauses for this transfer where required.

Private profile media, end-to-end encrypted posts for people you have met or close friends, and chat messages are never scanned for known abuse material. People can report private content for human review, and we verify the evidence against the original where the service can do so. We act against an account only on verified evidence.

If we confirm a match, we block and delete the content and suspend the account pending review. We keep only the fingerprint and the details needed for the report, for as long as reporting obligations and any applicable legal hold require. We never use match data for AI training.

## Private profile photo checks

No profile picture, background or group photo, public or private, is ever sent to a moderation, AI or other outside service, and none gets an "AI generated" label. Your public picture and public background are stored on our server, because everyone can see them; our server computes their fingerprints itself, and only those fingerprints go to the known-abuse check above, never the picture. What keeps profile pictures real is a check on your own device and people who have met you in person.

Your device checks your private profile photo (a face is visible, no nudity) and your private background (no nudity) before encrypting and saving them. The check runs on your device using Face and Moderator by [Desert Ant Labs](https://desertant.com). We receive only fingerprints (SHA-256) of the prepared images, the result that the check passed, and the encrypted pictures that only you and the people you've met can open. Neither picture, nor anything worked out from it, goes to us unencrypted or to any moderation, AI or abuse-detection service, and we don't scan them. The SocialHub app for iPhone, iPad and Mac adds proof from Apple (App Attest) that the check ran in the official app; that proof concerns the app, not you or the picture. A check from a browser can't carry that proof and is marked unverified.

Your browser downloads the models from SocialHub on first use. The Apple app downloads the model files from Hugging Face when needed. Desert Ant Labs receives basic licence information, including a random installation ID, model and SDK versions, the app or website identifier, platform, and the licence key or token. It receives the connection's IP address and ordinary network headers. It receives no photos, detector results, messages or audio.

When your private photo was checked without Apple's proof (for example in a browser), we can ask up to the first five people you met by QR, at a random time 12 to 72 hours later, whether it looks like you. This is always a routine check: who is asked and when never depends on reports, moderation, strikes or anything else about you, so being asked says nothing about the person in the photo. A new picture can get a new question. We send at most one such question to a person per week, and only a silent wake-up to the Apple app, with no name or text. Their own device writes the question from what only it knows (who you are to them, where and when you met), never shows it between 21:00 and 08:00, and counts it towards its limit of reminders. Each person can answer once for that picture: Yes, No or Not sure ("Not sure" counts for neither side). Your profile shows the overall status. You never receive a list of voters or individual answers. Three Yes answers with at most one No confirm the photo. Two No answers mark it as unconfirmed and we invite you to choose a more accurate photo.

## How long we keep things

- **Messages:** 30 days on our server. **Chat files, photos and videos:** until every device they were sent to has downloaded them, at most 30 days. After that they are only on your devices.
- **Calls:** who called whom and when, 30 days; the encrypted call set-up, 2 minutes. The relay keeps nothing.
- **Posts, events and projects:** until you delete them. When you delete a post, it is removed at once with its comments, likes, photos and videos. A post that someone has reported is hidden and kept only until the report has been handled.
- **Answers to events:** until you leave, the event is deleted or you delete your account. **Answers to sign-up questions:** also deleted 30 days after the event ends. **The exact address of a public event** shown only to people who sign up: with the event. **Event notices** (invited, changed, cancelled, sign-ups and the host's decisions): 30 days.
- **Reports:** 6 months after the decision, the period in which you can ask us to look at a decision again. Content of reports not decided after 6 months is deleted. For an unchanged post, a minimal receipt keeps the date and outcome so you can see your result and avoid reporting the same version again. The receipt has no reporter identity, report text, or evidence and is cleared when the post changes or is deleted.
- **Removal requests:** 6 months after the decision (or after you sent it, if it is still open), then deleted with your email address.
- **Strikes and suspensions:** 90 days after they end.
- **Our record of moderation decisions** (who decided, what, why, when): at least one year, and as long as the account it is about is suspended.
- **Signed-in devices:** 30 days after a device was signed out, or 90 days after it was last used. **Security events:** 90 days.
- **Profile picture checks:** one day, unless the picture is in use.
- **Private profile photo confirmation:** we store the question and answer with that photo’s check record. We remove them when we clean up the check after the photo is replaced or removed, or when either account is deleted.
- **Connection requests:** a declined request is deleted at once; an unanswered one after 30 days.
- **Guest identities:** 3 months after the device last connected.
- **Your account and what you published:** until you delete it.
- **After you delete your account:** for 90 days, only a random number that tells your other devices and your contacts that the account is gone; and for one year a note that "an account was deleted", without any detail about you.
- **Backups:** [none yet. Planned: encrypted, kept 14 days. Deleted data is never restored from a backup; it disappears when the backup is replaced.]

## Your rights

You have these rights, and this is how you use them:

- **See your data and take it with you:** "Export my data" in the settings menu gives you a file with everything we and your device keep about you, in a format other services can read, plus a page you can open in any browser.
- **Correct it:** change your profile, username, contacts and posts in the app, or write to us.
- **Delete it:** "Delete account" in the settings menu. With an account you confirm it is you first (passkey, authenticator app or an emailed code). We delete everything we hold about you, sign out all your devices and send you a confirmation. Messages you already sent stay on the devices of the people who received them; we cannot delete them there. Your contacts see that the account was deleted.
- **Limit or object:** write to [contact@openmates.org](mailto:contact@openmates.org). We answer within one month.
- **Take back permissions:** turn off location, camera, photos or NFC in your device or browser settings at any time.
- **Complain:** to a data protection authority, for example where you live. Ours is the Berlin Commissioner for Data Protection and Freedom of Information. [Confirm.]

What we keep after a deletion, and why: records about reports concerning you and moderation decisions, for the periods above (to handle complaints and prevent abuse); if your account was suspended, a scrambled form of your email address until the suspension ends, so a suspension can't be avoided by signing up again; and anything the law requires us to keep or report.

## Requests from authorities

We share data with the police or other authorities only when a court order or another binding legal order requires it, and we check that it is valid first. We hand over only what we actually have; messages and private posts are end-to-end encrypted, so we can't read them. Where the law allows, we tell you about the request. If an order asks us to keep the data of a named account, we keep what we already have for that account until the order ends, even if a normal deletion period passes or the account is deleted; we don't start collecting anything new. We publish the number of requests and orders once a year in a transparency report.

## Spotlight, Siri and contact suggestions (iPhone, iPad and Mac)

While signed in, SocialHub can make your contacts, profiles, events, communities and posts available in system search. The index is a Core Spotlight index that stays on the device (on iPhone and iPad it is protected until the device is unlocked). For a contact it holds their name, the nickname you see for them, their handle and a small thumbnail of their profile picture. It also contains limited profile information, event and community titles, and text from posts the app can currently show, including private posts. The index excludes contact details, addresses, attachments and chats.

Spotlight, Siri and Shortcuts can then offer "Message" and "Call" for a contact; these open SocialHub, and a call starts only after you choose the action. On iPhone and iPad, SocialHub also tells the system when you message or call a contact (their name, thumbnail and an internal chat reference, never message text), so iOS can suggest SocialHub for that person. SocialHub does not send this index or these suggestions to Apple or to SocialHub's servers.

Turn off Show SocialHub in Spotlight under Privacy to remove the index and the suggestions. SocialHub also clears them on sign-out and while app lock is enabled.

## Cross-posting through Buffer (optional)

You can connect your own accounts at **Buffer** (Buffer Inc., USA), a service that publishes posts on other social networks, so that a public post you make on SocialHub is also posted to the channels you connected there (for example Instagram, Mastodon, Bluesky, LinkedIn, X, Threads or Facebook). Nothing is sent to Buffer unless you connect it and choose channels for a post.

- **What you give us:** a personal API key that you create for each Buffer account. Your app stores each key end-to-end encrypted with your other settings, so we can't read it at rest. Buffer doesn't accept requests straight from browsers or apps, so each time you check the key, refresh your channels or cross-post, your app sends the key to our server for that one request and our server passes it on to Buffer. We don't store the key, write it to logs, or keep it after the request.
- **What we send to Buffer:** only for **public** posts you choose to cross-post: the post's text and its photos or videos in full quality, without hidden metadata such as the location where they were taken, plus the channels you chose and whether to publish now or add the post to your Buffer queue. Met and close-friends posts are never sent. Buffer and the networks you chose then publish the post under their own terms and privacy policies, and it stays there until you delete it there.
- **What we keep:** for each cross-posted post, which channels you chose (their Buffer id, network and display name), whether sending worked, Buffer's error message if it didn't, and a link to the published post. Only you see this, next to your post. It is deleted with the post or your account.
- **How to stop:** disconnect Buffer in Settings → Connected accounts. This removes that account’s key from all your devices. Posts already published on other networks stay there; delete them there if you want. You can also revoke the key in your Buffer account at any time.
- **Why we may do this:** to carry out what you asked for (Art. 6(1)(b) GDPR). Buffer receives the data as the service you chose, under your own agreement with Buffer, not as our processor. [For legal review: confirm this role split and the transfer basis to the USA.]

### Managed Discord and Telegram channels

You can also connect an incoming Discord webhook or a Telegram bot with posting rights in a channel you manage. We store the credential end-to-end encrypted with your settings. When you check a connection or send a chosen public post, our server passes the credential only to the corresponding service and does not keep it. The selected service receives the post and its attachments under its own terms. Disconnect the destination in Settings → Connected accounts to remove the credential from your devices. Previously published posts remain with the destination.

## Who helps us

We don't sell your data and don't share it with advertisers. These companies help us run SocialHub and may only use your data for that:

- **Vercel** (USA) delivers the web app to your browser and sees your IP address while doing so.
- **Our server host** stores the server data. [Provider and location to be decided; planned: in the EU.]
- **Brevo** (France) sends our emails.
- **TypeSafe AI** (USA) runs the moderation model (Jev) that checks public posts, events, projects, group names, tags and reports; never profile pictures or backgrounds. [Data processing agreement to be confirmed.]
- **Sightengine** (France) checks the pictures of public posts, events and projects for nudity and AI-generated images; never any profile picture or background (public or private) or group photo. [Processing region and agreement to be confirmed.]
- **Apple** runs the App Store and TestFlight, provides maps in the Apple app, and delivers notifications to Apple devices (Apple Push Notification service), which carry only random numbers and previews sealed to your device.
- **Browser push services** (Google, Mozilla, Apple or Microsoft, depending on your browser) deliver notifications to browsers where you allowed them, with the same content. [Draft — for lawyer review: processor role and transfer basis.]
- **Hugging Face** (USA) hosts the on-device speech model that the Apple app downloads after you agree (see "Voice message transcripts"). It sees your IP address and the files requested. [Draft — for lawyer review: transfer basis.]
- **Desert Ant Labs** (the Netherlands) makes the on-device speech model and receives its monthly licence check, without any content (see above). It acts as an independent controller of that check under its own terms, not as our processor. [Draft — for lawyer review (GDPR): confirm this role and the privacy label "Device ID, not linked, app functionality".]
- **Telegram** (Dubai): when you import a Telegram sticker pack, our server asks Telegram for that pack and its files through Telegram's official interface for bots, and passes them to your device. Telegram sees the pack's name and our server, not you. We don't keep the pack or its name.

Maps and place search on the web come straight from OpenStreetMap services (OpenStreetMap, Photon by komoot, Overpass). They see your IP address, the map area you look at, what you type into a place search and, if you ask for places near you, your approximate position. We look up places only when you ask. [Decide whether to route these through our server.]

When a helper is outside the EU, we rely on the EU's approved safeguards for such transfers. [To be confirmed per provider.]

## Why we may use your data

- To provide the service you asked for: your account, connections, messages, sync and publishing.
- To keep SocialHub safe and working: security limits, checks of public content, reports.
- Because the law requires it: reporting serious crimes, keeping records of moderation decisions.
- With your permission: your location, camera, photos and NFC, only when you use them.

Storing things on your device is limited to what the app needs to work, so we don't ask for cookie consent: there are no cookies and no tracking.

## Children

You must be 16 or older to use SocialHub. When you accept the terms, you confirm that you are 16 or older. We don't ask for your birth date and don't store it. If we learn that someone younger uses SocialHub, we delete the account. Parents can contact us at [contact@openmates.org](mailto:contact@openmates.org).

## If something goes wrong

If a data breach could affect your rights, we report it to the data protection authority within 72 hours, and we tell you directly if the risk to you is high.

## Changes

When this page changes in a meaningful way, its version changes and the app asks you to read and accept it again.

## Open source

SocialHub's source code is planned to be published under the GNU Affero General Public License v3.0, so anyone can check how it handles data.
