# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
- Share into SocialHub (new): in Safari, Photos or Files tap Share > SocialHub. Send a link, photo, video, PDF or text to a chat (with a message), start a post, or make an event from a Luma, Meetup, RA or Eventbrite link (details read on your phone; check them). Recent chats also show in the share sheet's top row.
- Voice messages shorten long pauses during playback. Tap Pauses skipped to hear the full recording. Try an old message at 1.5× or with the screen locked.
- Contacts in Spotlight (new): find a contact by name; Siri and Spotlight offer Message and Call.
- Calls that can't connect (fixed): if the other phone answers but no connection comes through, the call now says why in plain words and stays until you close it.
- Drafts (new): + → Drafts in the post composer; encrypted, synced to your devices and the web.
- Private background and group photos: checked for nudity on your device only, uploaded encrypted, no AI label. Saving them or a private picture should work.
- Swipe back (new): swipe from the left edge on a chat, profile, post, event, community or project; the page follows your finger. Past halfway goes back.
- Hold Send or Post to schedule. Open Scheduled messages or Scheduled posts to edit or cancel.
- Chat history stays on your devices. Settings > Backups: save an encrypted backup file or turn on cloud backup (photos and files optional, up to 1 GB). On a new device, choose Bring your chat history and approve on your other device if the codes match. Watch reads history from iPhone.
- Chat media: Settings > Storage & data sets auto-download and a 10 GB starting cap. Oldest files leave first. Open downloaded files offline or request older files from another device. Unknown senders' media waits for Tap to download.
- Private picture (fixed): changes reach your other devices without flashing your public one.
- Group calls (new): call a group (hold: video), others Join; 3 with video, 6 per call; same emoji for all.
- Meeting by QR (update both phones): the scan shows the name and photo while connecting, then the private profile and met posts, including for guests. Either side can edit Where we met. Reopening the app repairs older "Someone" connections.
- Ways to reach me stays at the top of About me. Add Signal by link, username or number, or choose another messenger, phone, email or link. Invalid values say why.
- Posts: a person's picture or name on a post (or yours in "Your latest post") opens their profile on Posts; the photo opens the post. Also on Watch.
- Profile links: Share > Share profile link (reset in Settings > Privacy) opens your public profile, no sign-up wall; Message asks only a name. In the chat, We've met in person unlocks private profiles once confirmed.
- Notifications (two devices, update both): messages show sender and text, decrypted on-device. Calls show who's ringing. Likes group by post. Tap to open the chat or post. Settings > Notifications and reminders controls types and sends a test. Muting a chat applies across devices.
- The notification prompt appears in a chat with a received message, after posting or after creating an event. Not now leaves a dismissible banner in Chats.
- About me: one switch at the top, "People you've met" / "Everyone"; tap a field to edit that version in place, leaving it saves.
- Camera in chats: a camera button between the emoji button and the microphone (hidden while you type). iPhone and iPad: the system camera (photo or video, front/back, flash), then caption and send. Mac: an in-app camera (click for a photo, hold or choose Video). Denied access says where to turn it on.
- Mention spaces and events in chats: type @ and pick one (yours first: saved, going, been there); typing filters. The message shows a card; tap it to open the page. A private event you can't see says "not available". Watch: tap the chip.
- Disappearing messages: chat info or the line at the top of a chat, Off to 4 weeks. New messages show a timer and vanish everywhere on time. Groups: admins only.
- Sketch editor: draw several shapes in one sketch. Try a triangle, tilted rectangle, oval, straight line and an arrow.
- Read aloud: press play on a text message. Approve the 401 MB download, then tap the progress ring for details. The selected message starts when the model is ready.
<!-- what-to-test:end -->
