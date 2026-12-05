# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
- Short freezes after opening the app (fixed): open the app on iPhone, wait a minute, scroll Posts, Chats and Events. It should not stutter or freeze. Dates and times read as before.
- Post-quantum encryption (no visible change): sign in with an existing account and check that your chats, posts and contacts still open. Add a new device with the pairing QR code (both screens show the same code), start a new chat and keep chatting in an older one. If anything fails to open, send a screenshot.
- Events and Spaces: Events lists upcoming community events (from the spaces' own public calendars, with a link to the source and no creator), signed in and signed out. Spaces has about 1,300 hackerspaces, makerspaces, fab labs and queer centres across Europe, nearest first; a listing's page shows "Community listing", its website, its source and the data credit (e.g. "© OpenStreetMap contributors (ODbL)"). The map never shows "No matching places"; the list says "No events match your search" only while you search or filter, otherwise "There are no events yet".
- Your profile, About me (iPhone, iPad, Mac): no Edit profile button. One switch at the top, "People you've met" / "Everyone", with one short explanation under it; everything below shows and edits only that version. Tap a field to edit it in place (A little about me, Home city, your name, interests). Leaving a field or the check mark saves; "Saved" shows. Other people see only their version, no switch.
- Ways to reach me (always at the top of About me, with + even when empty): + adds Signal, Telegram, WhatsApp, Instagram, phone, email or a link; tap a circle to open it. On "Everyone", + adds a public one or shows one you already have; Edit then x hides it from everyone (people you've met still see it).
- Story: add prompt cards ("I'm happiest when..."), a project card and a few of your photo posts; reorder by dragging, edit, delete. A new card gets the version you have selected; "Everyone" shows only public cards.
- Pictures: small camera badges on your own picture and header. Choosing or replacing one opens a crop editor (square with circle for the picture, wide header shape for the background); only the cropped part is uploaded. Full screen shows the same crop, sharp. There is no "upload again" hint any more: older pictures get their new sizes by themselves (the first time you open your own profile this can take a moment).
- Events and Projects tabs: "You haven't added any … yet", + creates one. Typing an event title suggests matching public events ("Is it one of these?"). A project with photos and a video saves and opens.
- Landscape: rotate iPhone and iPad on every screen (People, Posts, Events, Spaces, Chats, profiles, viewers); nothing should be cut off or hidden by the notch.
- Connections: accept a connection request and check the person appears with their shared details.
- Voice messages: hold the mic to record, slide left to cancel, up to lock. Playing one: the played part of the waveform lights up smoothly; tap or drag it to jump. Send two voice messages in a row and play the first: the second starts by itself. Under each, the first line of the transcript with Show more.
- "Not sent · Retry" on a device you signed in to recently: the chat now says "This device is being added to this chat" until the other person or another of your devices opens SocialHub, then what failed is sent by itself.
- Group invite links: in a group you admin, open Group info > Invite via link. Share or copy the link (or show the QR code), set how long it works and how many may join, then Reset or Turn off. Open the link on another device or in a browser: the group shows behind a sheet; without an account give a name, accept the terms and tap Join group. Members see "… joined via invite link".
- Cross-posting through Buffer (needs an account): Settings > Connected accounts > Buffer, paste a Buffer API key (Buffer > Settings > API, permissions posts, assets, account). Choose default channels. In the composer with Everyone, "Also post to…" shows the channels and warns about each platform's limits; after posting, your post shows sent, queued or failed with Retry. Met posts can't be cross-posted.
- Voice transcripts (on device): the model downloads by itself after install. A sent voice message shows its transcript below; received ones without one get it with no tap.
<!-- what-to-test:end -->
