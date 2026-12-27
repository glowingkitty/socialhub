# Privacy and encryption

What only you and your people can read, and what our server still sees. We name both.

This page describes what the code does today. The [privacy policy](https://socialhub.glowingkitty.com/legal/privacy) is the full text, and still a draft.

## Who can read what

| What | Who can read it | What our server sees |
| --- | --- | --- |
| **Chats and calls** | Only the people in them | Who writes or calls, and when |
| **Your private picture** | People you’ve met. A small version: whoever scans your code | That a check passed, not the picture |
| **Private posts** | People you’ve met, or only close friends | Who posted or liked, and when |
| **Private events and projects** | People you’ve met, close friends, or the people you invite | Who made it, who is invited, who answered. On iPhone also [the title while you type it](#private-posts-and-events) |
| **Where you met** | You and that person | Nothing about the place |
| **Your notes about people** | Only you | That there are encrypted entries |
| **Public posts, events and profiles** | Everyone | Everything in them |

## What we can’t hide yet

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="../pictures/server-dark.webp"><img src="../pictures/server-light.webp" width="600" alt="Our server can see: who is connected with whom; who writes to or calls whom, and when; who is in which group; who posted, liked or answered, and when; your email address, if you sign up; everything public. It can’t read: what you write in chats; what you say in calls; your notes about people; where you met; your private posts; your private picture."></picture></p>

- **Who is connected with whom.** Our server needs this so messages arrive and private posts reach the right people.
- **Who writes to or calls whom, when, and how much.** Also who is in which group and who its admins are.
- **The name of a group, once.** When you name a group, the name is checked against our rules and then encrypted. We don’t keep the readable name.
- **Whom you follow** is stored in a scrambled form. Our server has the key to that, so it could work it out.
- **Your IP address** reaches our server while you’re connected, like with any website. We don’t keep it in logs.

This page changes when that changes.

## How it’s encrypted

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="../pictures/message-dark.webp"><img src="../pictures/message-light.webp" width="600" alt="Your device encrypts a message. Our server passes it on and can’t read it. Their device opens it. Our server deletes it after 30 days, delivered or not."></picture></p>

Chats use MLS, an open standard for encrypted groups. Every device has its own keys. Between current versions of the app, new chats are also protected against future quantum computers (X-Wing: X25519 and ML-KEM-768). A chat with an older version uses the usual method, and so can a chat that began that way. The app shows which one a chat uses.

One-to-one calls need such a quantum-safe chat. Group calls use whatever the group uses.

Not covered: emails are ordinary emails. The preview in a notification is encrypted for your device, but with the usual method.

Messages leave our server after 30 days, delivered or not. A binding legal order can make us keep what we already have for longer. We still can’t read it.

## Scanning a code

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="../pictures/scan-dark.webp"><img src="../pictures/scan-light.webp" width="600" alt="Your code carries a fingerprint of your key. Our server hands over your key. Their device checks whether the two match. They match: you’re connected, right away. They don’t: the app stops, so our server can’t swap your key."></picture></p>

The code also opens your private profile: what you chose to share with people you meet, with a small picture. So only show it to people who may see that. [Step by step](../architecture/README.md#when-two-people-scan-a-code)

## Several devices

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="../pictures/devices-dark.webp"><img src="../pictures/devices-light.webp" width="600" alt="A new device gets in with one of these: a device you use, where you approve it; a passkey, if you made one; or your password plus a code, usually by email. Our server only has your key locked and never gets your password. You get an alert when a new device signs in."></picture></p>

- Your account’s key is on our server only in locked form. Your password, a passkey, a recovery key or a device you already use unlocks it, on your device.
- We never get your password. A strong one still matters: it’s what protects the locked key.
- The second step after the password is a code by email, or an authenticator app. You can turn it off.
- Older chats can move to a new device from one you already use, encrypted on the way.
- You see all signed-in devices in the settings and can sign them out.

## Your private picture

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="../pictures/picture-dark.webp"><img src="../pictures/picture-light.webp" width="600" alt="Your device checks your private picture: a face, no nudity. Our server gets it encrypted, and that the check passed. The devices of people you’ve met open it. The picture goes to no outside service. Your code opens a small version, so whoever scans it sees who you are."></picture></p>

- Your device checks that a face is visible and that there is no nudity. The check runs on your device.
- Our server gets the encrypted picture, fingerprints of it and the result. On Apple devices that support it, Apple confirms that the check ran in the real app. A browser can’t prove that, so its check counts as unverified.
- People you’ve met get the key. Your code opens a small version, before you’re connected.
- If you make a private picture public, it’s treated like any public picture.
- If someone reports your profile, they can add pictures of it. A person looks at them.

## Private posts and events

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="../pictures/posts-dark.webp"><img src="../pictures/posts-light.webp" width="600" alt="Your device locks the post and makes a key for it. Our server keeps both locked and can’t read them. The devices of the people you chose unlock it. The key is locked once for each person who may see it. Our server sees who posted, liked or answered, and when."></picture></p>

- Your device encrypts text, pictures and comments. For events and projects that includes the title, time and address.
- Our server sees whether a post is for people you’ve met or for close friends, but not who your close friends are.
- Our server sees likes, who is invited to an event, and who answered.
- **On iPhone, iPad and Mac:** while you type the title of a new event, the app asks our server for similar public events. It sends the title and, if set, the time and place, for private events too. The web app does this only for public events.
- If you share a private post by link, the key is in the link. Anyone with the link can read the post until you stop sharing.
- If someone who can read your post reports it, their device gives us the key to that one post.

## Public pictures

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="../pictures/public-dark.webp"><img src="../pictures/public-light.webp" width="600" alt="Hidden details, like the place, are removed on your device from a picture in a public post or event. Before others see it, our server sends a fingerprint to Arachnid Shield (known abuse pictures?), a copy to Sightengine (made by AI, or nudity?), and a copy and the text to Jev (against our rules?). Of a public profile picture, only the fingerprint is sent, never a copy."></picture></p>

- Your device makes a smaller copy and removes hidden details, such as place, camera and date. The original isn’t uploaded.
- **Arachnid Shield** gets fingerprints only, never the picture. Our server makes them.
- **Sightengine** gets a copy of pictures in public posts, events and projects, and still frames of videos.
- **Jev**, the model that checks our rules, gets smaller copies and the text.
- Sound in public posts is turned into text on our server, and the text is checked.
- Public profile pictures and backgrounds only go through the fingerprint check.
- If the fingerprint check or Jev can’t run, the post waits, or a person looks at it.

We don’t check chats or private posts on our server. Your own device can check photos from people you haven’t met, and warn you.

## Outside services

These get something from our server or your app. Not every one is used on every device.

| Service | What it gets |
| --- | --- |
| **Vercel** | Requests for the web app, with your IP address. Requests for sign-in emails pass through it on the web |
| **Hetzner** | Runs our server and file storage, with the encrypted and public data on them |
| **Brevo** | Your email address and the email, such as your sign-in code |
| **Arachnid Shield** | Fingerprints of public pictures, never the picture |
| **Sightengine** | Pictures in public posts, events and projects |
| **TypeSafe AI (Jev)** | Public text and pictures, group names, tags, and text that was reported |
| **Apple and browser makers** | What’s needed to deliver a notification. The preview is encrypted for your device |
| **Apple** | On Apple devices also map searches, purchases, and proof that the app is real |
| **Stripe** | Your payment, if you buy a plan on the web. From us only a random number and the plan |
| **OpenStreetMap, Photon, Overpass** | On the web: the map area you look at, and what you search for on the map |
| **Desert Ant Labs** | A licence check: a random number for your installation, app and model versions. No pictures or audio |
| **Hugging Face** | On Apple devices: which model files you download |
| **Telegram** | The name of a sticker pack, if you import one |
| **Buffer, Discord, Telegram** | Public posts you choose to send there |

Calls use our own relay. It sees IP addresses and passes on encrypted sound and video.

Finding contacts by phone number or email isn’t live yet, so nothing is sent for it.

## Read more

[Privacy policy](https://socialhub.glowingkitty.com/legal/privacy) · [Report a security problem](../../SECURITY.md) · [Architecture](../architecture/README.md) · [Data we store, in detail](../legal/data-inventory.md) · [About post-quantum encryption](../reports/post-quantum.md)
