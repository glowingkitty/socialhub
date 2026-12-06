# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
- Ways to reach me (fixed; always at the top of About me, + even when empty): with your account add Signal as your username link (signal.me/#eu/...), username (name.01) or number; also WhatsApp, Telegram, Instagram, Bluesky, Mastodon, phone, email, a link. Each saves; a wrong value says what is wrong.
- Posts: a person's picture or name on a post (or yours in "Your latest post") opens their profile on Posts; the photo opens the post. Also on Watch.
- Profile links: Share > Share profile link (reset in Settings > Privacy). Opens your public profile (public data only), no sign-up wall; Message asks only a name and the terms. Your chat "via your profile link" has We've met in person: once they confirm, you see private profiles. Message requests are quiet.
- Message, call, like and comment notifications (needs an account on two devices; update both): a message shows who wrote and the text (groups: group name, "Anna: ..."), opened only on your device. Likes on one post group ("Anna and 3 others liked your post"). Calls ring with the caller's name; a missed one says so; tap opens the chat or post. Settings > Notifications and reminders: switch types off; muting a chat stops its notifications on all your devices.
- Notifications (iPhone, iPad, Mac): after signing in, allow notifications. Settings > Notifications and reminders > Send test notification: a test arrives on every device of your account and the list says what reached each one. Someone asking to join a group you admin now sends a notification; tap it to open the group.
- Profile verification (needs a private photo): verify, then replace your photo with another of yourself: the check mark stays. Someone else or a landscape: it goes, with Verify again and Restore previous picture. AI-made private photos are refused.
- Post-quantum: chats, posts, contacts, QR pairing and calls still work, also with web. Chats where all use this version, and calls, say "Post-quantum end-to-end encrypted".
- Events and Spaces: upcoming community events, signed in or out; about 1,300 hackerspaces, makerspaces, fab labs and queer centres in Europe, nearest first, each with its source and data credit. Faster map, scrolling and search; report freezes.
- Your profile, About me (iPhone, iPad, Mac): no Edit profile button. One switch at the top, "People you've met" / "Everyone", with one short explanation under it; everything below shows and edits only that version. Tap a field to edit it in place (A little about me, Home city, your name, interests). Leaving a field or the check mark saves; "Saved" shows. Other people see only their version, no switch.
- Story: add prompt cards ("I'm happiest when..."), a project card and a few of your photo posts; reorder by dragging, edit, delete. A new card gets the version you have selected; "Everyone" shows only public cards.
- Chats opens at once from an encrypted copy on this device, then updates; grey rows, never "No chats", while loading. Sign out removes it. Watch too.
- Voice messages: hold the mic to record, slide left to cancel, up to lock. Playing one: the played part of the waveform lights up smoothly; tap or drag it to jump. Two in a row play one after the other. Under each, the first line of the transcript with Show more.
- Group profiles: in a group, tap someone's name or photo to open their profile, with Block and Report. A guest shows "Guest" and a short card; Message starts a one-to-one chat with them.
- Camera in chats: a camera button sits between the emoji button and the microphone (it steps aside while you type). On iPhone and iPad it opens the system camera: take a photo or a video, switch front/back, use the flash, then add a caption and send. On the Mac it opens an in-app camera: click for a photo, hold the button or choose Video to record, switch cameras if you have more than one. Deny camera access once: a message says where to turn it on. Deny the microphone: the video is recorded without sound. Without a camera the button is hidden.
<!-- what-to-test:end -->
