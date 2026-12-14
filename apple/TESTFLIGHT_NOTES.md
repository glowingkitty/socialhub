# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
- Plans (new): Settings > Billing: plan, usage, Plus/Pro/Max at App Store prices. On Free, Post or Create event opens Plus. Sandbox purchase, switch, Restore.
- Last active (new): "Active today" or "this week" under a met person's name in 1:1 chats and profiles. Off: Settings > Privacy.
- Widgets (new): Recent chats (tap, call, write), posts from people you've met, your next events; Home and Lock Screen, Mac desktop. Message text off by default (Settings > Privacy).
- Share into SocialHub (new): in Safari, Photos or Files tap Share > SocialHub. Send a link, photo, video, PDF or text to a chat (with a message), start a post, or make an event from a Luma, Meetup, RA or Eventbrite link (details read on your phone; check them). Recent chats also show in the share sheet's top row.
- Voice messages: long stretches where nobody speaks (even with background noise) are shortened before sending. Record with a long pause, tap Send: the preview says "Shortened from … to …"; try Send original. Transcripts now say "Transcribed on device:".
- Calls that can't connect (fixed): if the other phone answers but no connection comes through, the call says why in plain words and stays until you close it.
- Drafts (new): + → Drafts in the post composer; encrypted, synced to your devices and the web.
- Private background and group photos: checked for nudity on your device only, uploaded encrypted, no AI label. Saving them or a private picture should work.
- Swipe back (new): swipe from the left edge on a chat, profile, post, event, community or project; past halfway goes back.
- Hold Send or Post to schedule. Open Scheduled messages or Scheduled posts to edit or cancel.
- Chat history stays on your devices. Settings > Backups: save an encrypted backup file or turn on cloud backup (photos and files optional, up to 1 GB). On a new device, choose Bring your chat history and approve on your other device if the codes match. Watch reads history from iPhone.
- Chat media: Settings > Storage & data sets auto-download and a 10 GB starting cap. Oldest files leave first. Open downloaded files offline or request older files from another device. Unknown senders' media waits for Tap to download.
- Group calls (new): call a group (hold: video), others Join; 3 with video, 6 per call; same emoji for all.
- Meeting by QR (update both phones): the scan shows the name and photo while connecting, then the private profile and met posts, including for guests. Either side can edit Where we met. Reopening the app repairs older "Someone" connections.
- Ways to reach me stays at the top of About me. Add Signal by link, username or number, or choose another messenger, phone, email or link. Invalid values say why.
- Profile links: Share > Share profile link (reset in Settings > Privacy) opens your public profile, no sign-up wall; Message asks only a name. In the chat, We've met in person unlocks private profiles once confirmed.
- Notifications (two devices, update both): messages show sender and text, decrypted on-device. Calls show who's ringing. Likes group by post. Tap to open the chat or post. Settings > Notifications and reminders controls types and sends a test. Muting a chat applies across devices.
- Camera in chats: a camera button between the emoji button and the microphone (hidden while you type). iPhone and iPad: the system camera (photo or video, front/back, flash), then caption and send. Mac: an in-app camera (click for a photo, hold or choose Video). Denied access says where to turn it on.
- Mention spaces and events in chats: type @ and pick one (yours first: saved, going, been there); typing filters. The message shows a card; tap it to open the page. A private event you can't see says "not available". Watch: tap the chip.
- Disappearing messages: chat info or the line at the top of a chat, Off to 4 weeks. New messages show a timer and vanish everywhere on time. Groups: admins only.
- Read aloud: press play on a text message and approve the 401 MB download (tap the ring for details); it starts when ready.
<!-- what-to-test:end -->
