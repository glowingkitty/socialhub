# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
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
- Message, call, like and comment notifications (needs an account on two devices; update both): a message shows who wrote and the text (groups: group name, "Anna: ..."), opened only on your device. Likes on one post group ("Anna and 3 others liked your post"). Calls ring with the caller's name; a missed one says so; tap opens the chat or post. Settings > Notifications and reminders: switch types off; muting a chat stops its notifications on all your devices.
- Notifications are asked for in context, never at sign-in: open a chat with a message from someone, publish a post or create an event, and a card explains why (Turn on notifications / Not now). After Not now, Chats shows "Notifications are off" with Turn on and x. Settings > Notifications and reminders > Send test notification still checks every device.
- Your profile, About me: no Edit profile button. One switch at the top, "People you've met" / "Everyone"; everything below shows and edits only that version. Tap a field to edit it in place; leaving it saves ("Saved").
- Camera in chats: a camera button between the emoji button and the microphone (hidden while you type). iPhone and iPad: the system camera (photo or video, front/back, flash), then caption and send. Mac: an in-app camera (click for a photo, hold or choose Video). Denied access says where to turn it on.
- Mention spaces and events in chats: type @ and pick one (yours first: saved, going, been there); typing filters. The message shows a card; tap it to open the page. A private event you can't see says "not available". Watch: tap the chip.
- Disappearing messages: chat info or the line at the top of a chat, Off to 4 weeks. New messages show a timer and vanish everywhere on time. Groups: admins only.
<!-- what-to-test:end -->
