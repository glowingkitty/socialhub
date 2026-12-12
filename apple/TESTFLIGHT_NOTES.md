# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
- People (new order): "In town now" first (people you've met visiting your city, or everyone you've met in the city you're visiting), then new people nearby, then people you've met who live here. At the top, "Shown around <city>": tap it or pull the list down to see the area on a map, use your location, pick another city or go back home. Only people you've met see the city or area name, end-to-end encrypted.
- Calls on iPhone/iPad (new): system call screen, also locked or closed. AirPods, CarPlay and Watch answer, end and mute. A phone call meanwhile: Hold & Accept, then Swap. Leaving a video call shows a floating window; your camera keeps going. Settings > Privacy: "Show calls in iPhone Recents" (off).
- Calls (new): ringing tone while your call rings, a chime when it connects, tones for busy or declined. Nobody answers after 5 s (or declined/busy)? "Leave a voice message" or "Record a video message" (front camera, up to 60 s) sends it into the chat.
- Hold Send or Post to schedule. Open Scheduled messages or Scheduled posts to edit or cancel.
- Chat history stays on your devices. Settings > Backups: save an encrypted backup file or turn on cloud backup (photos and files optional, up to 1 GB). On a new device, choose Bring your chat history and approve on your other device if the codes match. Watch reads history from iPhone.
- Chat media: Settings > Storage & data sets auto-download and a 10 GB starting cap. Oldest files leave first. Open downloaded files offline or request older files from another device. Unknown senders' media waits for Tap to download.
- Private picture (fixed): changes reach your other devices without briefly showing your public picture.
- Group calls (new): call a group (hold: video), others Join; 3 with video, 6 per call; same emoji for all.
- Meeting by QR (update both phones): the scan shows the name and photo while connecting, then the private profile and met posts, including for guests. Either side can edit Where we met. Reopening the app repairs older "Someone" connections.
- Ways to reach me stays at the top of About me. Add Signal by link, username or number, or choose another messenger, phone, email or link. Invalid values say why.
- Posts: a person's picture or name on a post (or yours in "Your latest post") opens their profile on Posts; the photo opens the post. Also on Watch.
- Profile links: Share > Share profile link (reset in Settings > Privacy). Opens your public profile (public data only), no sign-up wall; Message asks only a name and the terms. Your chat "via your profile link" has We've met in person: once they confirm, you see private profiles. Message requests are quiet.
- Notifications (two devices, update both): messages show sender and text, decrypted on-device. Calls show who's ringing. Likes group by post. Tap to open the chat or post. Settings > Notifications and reminders controls types and sends a test. Muting a chat applies across devices.
- The notification prompt appears in a chat with a received message, after posting or after creating an event. Not now leaves a dismissible banner in Chats.
- Your profile, About me: no Edit profile button. One switch at the top, "People you've met" / "Everyone"; everything below shows and edits only that version. Tap a field to edit it in place; leaving it saves ("Saved").
- Camera in chats: a camera button between the emoji button and the microphone (hidden while you type). iPhone and iPad: the system camera (photo or video, front/back, flash), then caption and send. Mac: an in-app camera (click for a photo, hold or choose Video). Denied access says where to turn it on.
- Mention spaces and events in chats: type @ and pick one (yours first: saved, going, been there); typing filters. The message shows a card; tap it to open the page. A private event you can't see says "not available". Watch: tap the chip.
- Disappearing messages: chat info or the line at the top of a chat, Off to 4 weeks. New messages show a timer and vanish everywhere on time. Groups: admins only.
- Sketch editor: draw several shapes in one sketch. Try a triangle, tilted rectangle, oval, straight line and an arrow.
- Read aloud: press play on a text message. Approve the 401 MB download, then tap the progress ring for details. The selected message starts when the model is ready.
- The place catalog tab is called Spaces.
<!-- what-to-test:end -->
