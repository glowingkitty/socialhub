# Original SocialHub notes

Captured on 2026-09-27. The notes below preserve the user's initial product draft, including tentative choices, questions, and conflicting proposals. They are source material, not an approved implementation contract. Confirmed decisions and subsequent clarifications live in the other specification files.

Additional initial direction: CLI, web, and Apple clients; FastAPI suggested for the backend, Dragonfly for memory, and PostgreSQL raised as a database candidate. UI is at wireframe stage. Clarify architecture, then build and test the backend and CLI before implementing the same capabilities in the web app.

Question 1 follow-up: inspect `/home/superdev/projects/OpenMates` for architecture inspiration, especially its client-side encryption. Do not assume that design supplies SocialHub's required end-to-end encryption for chats and private social posts.

## Architecture clarification, 2026-10-24

The user replaced the web framework selection with React/TypeScript/Vite, served as static assets without SSR or Next.js. The web app remains a UI dummy with local fixtures; this does not implement encryption/decryption, sync or WASM integration. The shared Rust core target owns reusable headless/domain operations, authentication/storage policy, encryption/decryption, sync, reconnect and recovery, reused by browser WASM, native CLI/TUI and SwiftUI/native Apple clients. React owns view state, accessibility, animation, navigation and thin browser APIs. See the [current architecture](architecture.md#confirmed-stack-and-rendering-decisions--2026-10-24).

## Architecture clarification, 2026-10-20 (historical)

The user selected a Rust backend and shared Rust client core, Svelte 5/SvelteKit for web and SwiftUI for Apple apps, explicitly including Apple Watch and removing Python from the target stack. The user rejected server-side rendering: serve static frontend assets and render in the browser, with Rust application services and no production Node application server. The user requested that architecture notes be updated and asked for a recommendation on rewriting now versus continuing frontend work. This does not itself mark a Rust migration implemented. Independent Watch operation versus a paired-iPhone companion remains unanswered.

The 2026-10-24 clarification supersedes the Svelte web selection here; the remaining decisions supersede the earlier stack proposals below. Original notes and interview statements remain historical source material; the [architecture](architecture.md) governs the current target and the [migration plan](../reports/rust-stack-evaluation.md) preserves historical sequencing.

## Updated mindmap, 2026-10-11

The user supplied a revised version of the original mindmap. The original draft remains below; this section records the additions and changed emphasis. These are product ideas, not automatic additions to the confirmed v1 scope. Later explicit decisions in the [decision log](README.md#confirmed-direction) still take precedence where notes conflict (for example free chat, 30-day message recovery, 7-day chat-attachment recovery, and communities outside v1).

- **Feed and federation:** Add a possible outermost Fediverse public-post circle, where SocialHub users could comment on remote posts. Consider an ActivityPub/Mastodon-like role later. Regional waterfall: close friends and met connections by city, country, continent, global; then SocialHub public posts, then Fediverse public posts. Region could mean posting location (default) or a chosen home location. Public discovery could progress through Berlin, Germany and EU, with nearby trending-topic shortcuts. The public feed could offer topic preferences rather than viewpoint preferences, a per-post Hide action with topic breaks from today through forever (one month default), English translations of all public posts plus quota-limited on-demand translation, a prompt after 20 posts to switch to people/events or choose a topic/trending posts, and an optional five-minute pause after 60 posts. These ideas leave the existing chronological default intact until ordering is decided.
- **Contacts and People:** Offline contact entry can store a SocialHub username and attempt matching on the next online app session; matching must not silently establish a mutual relationship. Highlight a newly added contact who has not yet been messaged. Add an audience-controlled “Let's meet up today” activity (preset walk, coffee/tea, lake, saved event, or custom text), with opt-in nearby-connection notifications. Show mutual, consent-based co-presence at community spaces and arrival at shared events only when both parties opt in. Provide grid and swipe discovery views; a right swipe proposes a chat request and a left swipe marks “not interested.” The swipe card uses public about-me, projects, posts and public events.
- **Events:** Add OpenMates-assisted web search for external events and an easy import/link flow. Event arrival notifications require bilateral consent. Existing generic-link and Eventbrite/Luma/Meetup presentation ideas remain.
- **Chat:** Separate message requests from established chats. Let the recipient choose immediate, daily or weekly request notifications and configure an age-range request gate shown to the sender before sending. Add owner-only E2EE notes per contact/conversation (“how we met,” things to do), a remind-later action, optional video/text/motion human-verification challenge for request senders, mutual opt-in read indicators offered after the first message (either participant turning off disables both), stickers including user uploads and possible Telegram import, and contextual formatting controls. Enter-versus-Shift+Enter behavior and supported sticker formats are open.
- **Moderation and discovery:** The revised notes propose Jev processing for every public post, including anger/provocation, misinformation, illegal/hateful content and promotion signals; ideas include rejecting obvious ads while permitting personal projects, labeling possible promotion, and researching disputed claims. They explicitly reopen the tension between E2EE private posts and automatic private-content moderation. The existing explicit no-automatic-chat-scan boundary is unchanged; automatic punitive actions remain unapproved. A video challenge is proposed as a trust signal, not proof of human identity.
- **Platform and stack:** The user asks to evaluate implementing backend, TUI/CLI, web and Apple apps (excluding Watch) entirely in Rust. This is a technology proposal, not a migration decision. Apple Watch features in the original notes are now explicitly excluded from this evaluation; no decision has been made to remove them from all future product plans.

---

# Social Media app

## Public profiles

### Use whatever none sexual profile picture - be creative, be furry, be whatever. Shown to everyone.

### Allows for customizing how much the public can see
- Profile image + username
- Posts to public

## Friends only Profile

### Profile picture must show a users human face
- AI Images Auto rejected and account auto deleted & blocked
	- Use sightengine for detection

## Pricing

### Free to explore and see all features

### 2€ per month to join & send friend requests (but friends can pay for you for first month, via invite link)

### 5€ per month to auto mirror social posts from other accounts (?)

### Costs for processing ai detection for videos and images to clearly label ai generated content + storage costs for videos/images / cdn could quickly sum up.

### Would need different plans either different amount of inclusive images and videos uploaded per month and inclusive text posts
- Free plan
	- Chat Limits
		- 50 messages a day
		- 1gb a day file uploads (30gb a month)
		- Max file retention time on server: 7 days
	- Posts limits
		- Posts not allowed, requires basic plan
	- Events limits
		- Events not allowed to create or join, requires basic plan
- Basic plan (2€ per month)
	- Chat limits
		- 500 messages a day
		- 4gb a day file uploads (120gb a month)
		- Max file retention time on server: 30 days
	- Posts limits
	- Events limits
- Creator plan (5€ per month)
	- Chat limits
		- 1500 messages a day
		- 10gb a day file uploads (300gb a month)
		- Max file retention time on server: 30 days
- Extra Media pack (5€ per pack)

## Connection request

### People can send connection requests to everyone or limit (for example to people within x km radius, or limit to connection link only via QR code)

### When people connect, they can store end to end encrypted (only visible for the two): how they met & optional photo (never scanned, always remains e2e encrypted)

### Can add optional additional social media links & phone number.

### If user sends a friend request to someone, a minimal version of the friends profile is shown (face pic, first name / chosen name, short description.)

## Posts

### Friends only
- E2E encrypted and only can be decrypted after friendship acceptance and key exchange

### Public
- Cleartext or server side encrypted
- “Show in Search Engines” off by default but can be turned on.

## Promises

### Connections you can remember

### Privacy & encryption by design

### Humans only, no AI

### No ads

### Ai crawling protection

## Make friends nearby

### Show profiles nearby, while preserving user privacy by randomizing location by default before sending to server.

### Show it someone is visiting or local

## App UI

### Posts Feed / reels
- Chronological by default, or optimized optional (once per day)
- Always to always find posts again one has seen before
- Only of accounts one is friends with or follows their public profile / posts (no companies, no ai, only humans)
- Post types
	- Text only
	- Text + image or video
	- Project Update
- Images & videos are ai scanned and show clear AI label
	- Would also apply to thumbnails of linked YouTube videos
- Users can choose to completely hide all ai images and videos that are uploaded
- Who can see the post?
	- Public
	- People I met
		- Examples: “looking for an apartment... anyone has some suggestions?”
	- Close friends
		- Also Auto suggest people who one has been chatting with for a while -> “Want to add to close friends circle?”
		- Examples: “uff work has been very though recently... can’t stand this anymore...”
		- To prevent conflicts because of asymmetrical relationships, other users can’t see if someone marked them as “we’ve met” only or also as “close friends”. They only see that they have met in real life (and if setup also a reminder about where and when)
	- Waterfall model: Once we scrolled to the end of one category of posts (example “recent posts by close friends”), we continue with showing posts from the next group (example “recent posts by people I’ve met”, then “recent posts by people I am interested in” (always larger circles that include the previous sub group).
	- One can address specific communities (make a post exclusively visible to them) by mentioning “@(community)”, for example “@furries” “@radicalfairies” or “@chaos” or “@xhainhackmakespace” and users can mention which sub communities they are part of in their profile and easily create new sub communities from there
		- Question: how to differentiate communities and chat groups?
		- Before people start a sub community, we auto search based on the Name and suggest if that’s the community they meant, before starting a new one.
		- How should we allow for finding communities?

### People
- Highlights people at the same event
- Anonymizes locations while still being useful indicators who is nearby
- Also can show all people one has met before and how far away they are (if they share anonymized location / distance).
- Add contact
	- Scan qr code or SocialHub app or also scan code of signal or instagram or telegram to create new contact that way and send them invite to socialhub
- One can filter for gender, age range (incl. look like age range?), orientation, interests (what person should be interested in or should not be interested in), and natural language filter via jev.

### Events
- Events added or linked by people
- Linked can be any web page. If Eventbrite, Luma, meetup -> auto get data from event to render them nicely

### Chat
- Group chats
- One to one chats
	- For message requests from users one hasn’t met yet: Users can turn on “Require showing private profile for messages.” (Default off), which once activated shows the private profile of the message sender to the message receiver, if message receiver has turned the feature on. Message sender will see an info informing them about that. They can still otherwise follow an account without exposing their private profile

### My profile
- Posts
	- Social posts
	- Life changes
- Reels
- Events
	- Events I go to (created on the app or external website like luma or meetup or Eventbrite), including social posts related to events
- Projects
	- Descriptions, photos, videos, social posts related to project updates
- Contact details
	- Phone number
	- Chat via SocialHub
	- Communication idea: users can share their profile whenever they meet someone they want to stay in contact with. For chat, for phone calls, meeting up.
	- For people I’ve met we can show the area in which a person lives in (district)
	- For closed friends we can show full address
- Private profile real photo requirement
	- Users must be required to have a picture where their face is visible, in their private profile, encrypted only visible to those who user has met (and who has therefore most likely already seen their face anyway).
	- User can also choose in their private profile a different picture as their primary profile image, but their face pic remains easily accessible for friends.
	- Users can also change their settings between “Show primary picture of people I met” or “Always show face pictures of people I met” (default). But we would still show the primary picture in smaller in profile.

## Trust Levels

### New user vs Verified? Or level based trust system?

### Level 1: new profile, has paid to access platform

### Level increase: 3 connections who are trusted who confirmed they met in real life

### Level increase: 4 face pics uploaded of same person

### Level increase: confirm photo is accurate via face / video detection

### Inspiration from barq or other platforms?

## Private Face pic

### Ai detection scan. If ai detected -> account auto deleted, email blocked & money refunded.

### Reverse image search is made to detect images from the internet -> if found, image is rejected. If second upload is also found again despite clear warning -> account auto deleted, email blocked, money refunded

## Spammer prevention

### Max x Posts per day?

### Report spam post option (if multiple people do it, action is taken automatically by AI)

## Privacy & safety

### Moderation
- How to protect against missuse? (Nazis, hate speech, crime, violent images/clips)
	- Public posts
		- All posts are AI safety scanned before being published to others. If harm is detected, post is auto flagged and blocked and user is notified and gets a strike. If 3 Strickes -> account gets auto blocked.
		- use Jev to auto check / moderate every text social post, in regards to how much its designed to provoke, make people angry, etc & use the same processing/moderation for image/video posts (using Gemini? or sightengine? or another model?)
	- People I met posts & close friends
		- End to end encrypted, but people can report a post as harmful, which then triggers ai safety scan and if post is confirmed to be harmful, then post is removed and person receives a strike (third strike means auto block). Strikes expire after 2 years.
		- User can disconnect from person and block future requests and hide their posts
	- Group chats
		- End to end encrypted. Group admins can delete messages and remove members. Admin can also report chat message / user, which triggers anonymized safety processing by AI, with auto strike user if safety scan decides that.
	- One to one chats
		- End to end encrypted. User can remove connection and block them.
	- AI processing pipeline
		- Pre process to check for first signs of hate, racisms, sexism, intolerance, etc.
		- If signs found, process further with a more intelligent model to prevent false positives and over censorship, without letting hate posts that smartly adapt pass (including image processing and processing of links og info)
- Protect against sexual harassment & ads
	- optional automatic AI powered moderation of message requests from unknown persons  - and auto filter/label messages but don’t auto delete
	- auto suggest AI response to educate person & explain why response is inappropriate- and allow for saving such templates as well for quick select
	- allow turning off message requests from others
- Allow for blocking message requests for people outside of age range

### Encryption architecture
- Requirements
	- posts
		- public posts
			- no encryption (or vault encryption?)
		- people i’ve met / close friends
			- end to end encrypted. Only people who are confirmed to have met can decrypt / load the public posts
			- similar encryption setup and key exchange like group chats?
			- ‘have met’ confirmation can either happen by scanning the QR code of another person, or by sending a ‘We have met’ request and the user accepts it.
				- qr code and request to other user could send the same information, but since information is sent over the server for ‘we have met’ requests, it can’t be the encryption key itself. Maybe something similar to SSH?
	- chats
		- one to one
			- chats between two users are end to end encrypted.
			  Server can store encrypted blobs of the chats in database and encrypted blobs of files in s3, but can’t decrypt them
		- group chats
			- group chats are end to end encrypted the same way

## Enshittification protection

### General rules
- No paid ad posts. Every post is shown in newsfeed independent of any advertiser influence
- No company accounts
- No company logos, no products in public profiles. Allowed: art, design, wallpaper, faces, photography, buildings, etc.
- private profile images: human face only

### users can report account as clearly promoting / ads
- will trigger an AI powered analysis. If confirmed…
	- account will be hidden from search and being shown as nearby
	- account will be informed they violate the usage policy and their account remains hidden until they comply with the terms again. If no response within a month -> auto delete account and auto refund money.

### public profile images and description are auto AI processed to check for violations. If terms violated -> profile picture and description will be refused. After 5th violation attempt the account will be auto deleted.

### What is allowed:
- Known persons/influencer profiles.
- Projects posts with text, images and videos that could be interpreted as advertisement

## Marketing

### The social network that doesn’t zuck

### The Zucker free social network

### Better 30 friends you know,
  than 3000 followers you don’t.

### Software is only ever optimized for those who pay the bills. SocialHub - you pay the bills.

## Platforms

### iOS, iPadOS, MacOS, WatchOS
- MacOS menubar support for quickly creating a post or adding an event
- WatchOS
	- Add people
	- Share my contact
	- Chats
	- Events I joined

### Web

### RestAPI
- Add/update event
- Add/update/manage projects
- Send/schedule post (add small text’ Send via SocialHub API’ below post)

## Userflows

### Signup flow
- Email
	- Enter email address & confirm one time code (therefore confirming its one owns email and not someone elses)
	- Passkey or password
	- also send ‘Improve account security with 2FA setup’ notification after signup completion,
- or Sign up with Apple ID
- Enter name that’s only visible to people you confirmed you met
- minmal signup completed (profile picture upload etc. can come later and requires subscription)
- ‘People’ section then shows ‘Complete your profile’, requiring the subscription setup and creating a completed private and public profile.
- user can see public profiles, but cant sent message requests or share their profile with others until private and public profile completed
- user can also save posts, but posting, liking and comment is also blocked until profile complete
- user can also see events, but joining is also blocked until user completed profile
- the idea: user can very quickly signup, can explore the functionalities, and gather more reasons why they would complete their profile
- However: if someone signed up by opening a QR code from another SocialHub user, they can chat regardless of their profile completion state with the person who’s code they scanned, as long as they have at least a name entered for their private profile

### Two users connect
- If users have started a chat but then havent chatted for a few weeks, we send a notification to each to remind them to reach out - incl. a deterministic summary of new posts the user might have missed in recent times

## Account

### Users can create and switch between multiple accounts

## ADD supportive

### Show notifications like “It’s pretty common that we don’t find the capacity to respond and then feel guilty about it. But always remember: this happens to most of us and people are understanding. Maybe now or later today is a good time to say hello and ask how X has been and what they have been up to? “ with easy option to remind in the evening or morning again

### Add reminder functionality to send them a followup in x days if they don’t respond, to remind myself that I wanted to meet up with a person : have a chat or whatever
