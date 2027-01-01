<p align="center"><picture><source media="(max-width: 543px)" srcset="docs/pictures/header-phone.webp"><img src="docs/pictures/header.webp" width="100%" alt="SocialHub. Stay in touch with the people you meet. Private. No ads, no bots. Three screens of the app: an event, a person and a chat."></picture></p>

<p align="center">
<a href="https://socialhub.glowingkitty.com"><img src="docs/pictures/button-web.webp" height="50" alt="Open the web app"></a>
<a href="https://testflight.apple.com/join/fhNxjpA7"><img src="docs/pictures/button-iphone.webp" height="50" alt="Try the iPhone beta"></a>
<a href="docs/architecture/README.md"><img src="docs/pictures/button-built.webp" height="50" alt="How it’s built"></a>
</p>

SocialHub helps you stay in touch with people you’ve met in person, and find places and events to meet again. It’s an early beta, and the name is temporary.

## What you can do

<p align="center">
<picture><source media="(max-width: 543px)" srcset="docs/pictures/topic-connect-phone.webp 2x"><source srcset="docs/pictures/topic-connect.webp 2x"><img src="docs/pictures/topic-connect.webp" alt="Meet and connect. Show your code, they scan it. That’s it."></picture>
<picture><source media="(max-width: 543px)" srcset="docs/pictures/topic-met-phone.webp 2x"><source srcset="docs/pictures/topic-met.webp 2x"><img src="docs/pictures/topic-met.webp" alt="Remember where you met. Optional: add the place, or skip it."></picture>
<picture><source media="(max-width: 543px)" srcset="docs/pictures/topic-chat-phone.webp 2x"><source srcset="docs/pictures/topic-chat.webp 2x"><img src="docs/pictures/topic-chat.webp" alt="Chat and call. With the people you’ve met. Post-quantum end-to-end encrypted."></picture>
<picture><source media="(max-width: 543px)" srcset="docs/pictures/topic-events-phone.webp 2x"><source srcset="docs/pictures/topic-events.webp 2x"><img src="docs/pictures/topic-events.webp" alt="Find events. See what’s on nearby and who’s going."></picture>
<picture><source media="(max-width: 543px)" srcset="docs/pictures/topic-spaces-phone.webp 2x"><source srcset="docs/pictures/topic-spaces.webp 2x"><img src="docs/pictures/topic-spaces.webp" alt="Discover community spaces. Makerspaces and more near you, to see friends and meet new people."></picture>
<picture><source media="(max-width: 543px)" srcset="docs/pictures/topic-posts-phone.webp 2x"><source srcset="docs/pictures/topic-posts.webp 2x"><img src="docs/pictures/topic-posts.webp" alt="Share posts. With people you’ve met, or with everyone."></picture>
<picture><source media="(max-width: 543px)" srcset="docs/pictures/topic-projects-phone.webp 2x"><source srcset="docs/pictures/topic-projects.webp 2x"><img src="docs/pictures/topic-projects.webp" alt="Start projects. Show what you make and find people to join."></picture>
</p>

## What stays private

| What | Who can read it | What our server sees |
| --- | --- | --- |
| **Chats and calls** | Only the people in them | Who writes or calls, and when |
| **Private posts** | People you’ve met | Who posted or liked, and when |
| **Where you met** | You and that person | Nothing about the place |
| **Public posts** | Everyone | Everything in them |

[Privacy and encryption](docs/privacy/README.md) explains how this works, and what we can’t hide from our server yet.

### Sending a message

Only the people in a chat can open a message, and our server deletes it after 30 days. [How messages are encrypted](docs/privacy/README.md#how-its-encrypted)

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/message-dark.webp"><img src="docs/pictures/message-light.webp" width="600" alt="Your device encrypts a message. Our server passes it on and can’t read it. Their device opens it. Our server deletes it after 30 days, delivered or not."></picture></p>

### Scanning a code

The device that scans checks that it really got your key. [What happens when two people scan a code](docs/architecture/README.md#when-two-people-scan-a-code)

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/scan-dark.webp"><img src="docs/pictures/scan-light.webp" width="600" alt="Your code carries a fingerprint of your key. Our server hands over your key. Their device checks whether the two match. They match: you’re connected, right away. They don’t: the app stops, so our server can’t swap your key."></picture></p>

### Using several devices

A new device only gets in with something you have or know. [How a new device gets access](docs/privacy/README.md#several-devices)

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/devices-dark.webp"><img src="docs/pictures/devices-light.webp" width="600" alt="A new device gets in with one of these: a device you use, where you approve it; a passkey, if you made one; or your password plus a code, usually by email. Our server only has your key locked and never gets your password. You get an alert when a new device signs in."></picture></p>

### Your private picture

Your picture is checked on your own device, and our server only gets it encrypted. [What happens to your private picture](docs/privacy/README.md#your-private-picture)

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/picture-dark.webp"><img src="docs/pictures/picture-light.webp" width="600" alt="Your device checks your private picture: a face, no nudity. Our server gets it encrypted, and that the check passed. The devices of people you’ve met open it. The picture goes to no outside service. Your code opens a small version, so whoever scans it sees who you are."></picture></p>

### Private posts and events

Only the people you choose get the key. [What is encrypted, and one exception on iPhone](docs/privacy/README.md#private-posts-and-events)

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/posts-dark.webp"><img src="docs/pictures/posts-light.webp" width="600" alt="Your device locks the post and makes a key for it. Our server keeps both locked and can’t read them. The devices of the people you chose unlock it. The key is locked once for each person who may see it. Our server sees who posted, liked or answered, and when."></picture></p>

### What our server can see

Our server knows who is connected with whom, so messages arrive and private posts reach the right people. [What we can’t hide yet](docs/privacy/README.md#what-we-cant-hide-yet)

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/server-dark.webp"><img src="docs/pictures/server-light.webp" width="600" alt="Our server can see: who is connected with whom; who writes to or calls whom, and when; who is in which group; who posted, liked or answered, and when; your email address, if you sign up; everything public. It can’t read: what you write in chats; what you say in calls; your notes about people; where you met; your private posts; your private picture."></picture></p>

### Public pictures

What you share with everyone is checked before others see it. [Which check gets what](docs/privacy/README.md#public-pictures)

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/public-dark.webp"><img src="docs/pictures/public-light.webp" width="600" alt="Hidden details, like the place, are removed on your device from a picture in a public post or event. Before others see it, our server sends a fingerprint to Arachnid Shield (known abuse pictures?), a copy to Sightengine (made by AI, or nudity?), and a copy and the text to Jev (against our rules?). Of a public profile picture, only the fingerprint is sent, never a copy."></picture></p>

## How it’s built

Every app uses the same core, written in Rust. It encrypts your messages, files and private posts on your device, before they are sent. The server passes on what it can’t read.

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/pictures/overview-dark.webp"><img src="docs/pictures/overview-light.webp" width="600" alt="The apps for iPhone, iPad, Mac and Watch (SwiftUI), the web app (React, in the browser) and the terminal app for developers all use one shared core on your device, written in Rust: keys, encryption, sign-in and syncing. Private things are encrypted on your device. The server (Rust) handles accounts and public content and passes on encrypted data. The worker (Rust) sends reminders and deletes what has expired. PostgreSQL holds records, Dragonfly limits and short-term data, and file storage the encrypted and public files."></picture></p>

## Read more

| Page | What’s in it |
| --- | --- |
| [Architecture](docs/architecture/README.md) | The parts, how they talk to each other, and the path of a message |
| [Privacy and encryption](docs/privacy/README.md) | Who can read what, and what our server still sees |
| [Privacy policy](https://socialhub.glowingkitty.com/legal/privacy) | The full text, with how long we keep things. Still a draft |
| [Run it yourself](docs/development.md) | Web app, server and Apple apps on your computer |
| [Report a security problem](SECURITY.md) | Privately, before you write about it |

## Licence

[AGPL-3.0](LICENSE). If you run a changed version for others, you have to share its source code with them too.

The licence doesn’t cover the name “SocialHub”, the app icon and other branding, people’s photos and other user content, or software, fonts, icons and models from others, which [keep their own terms](THIRD_PARTY_NOTICES.md).
